package etag

import (
	"bufio"
	"net"
	"net/http"
	"strconv"
	"strings"

	errorfamily "github.com/larsartmann/go-error-family"
)

type etagWriter struct {
	responseWrapper

	// config is shared by every request of one middleware and never written.
	config *resolvedConfig
	request *http.Request

	body    []byte
	flushed bool
}

func newETagWriter(resp http.ResponseWriter, cfg *resolvedConfig, req *http.Request) *etagWriter {
	return &etagWriter{
		responseWrapper: newResponseWrapper(resp),
		config:          cfg,
		request:         req,
		body:            nil,
		flushed:         false,
	}
}

// reportWriteErr wraps a post-commit write failure as a classified
// *errorfamily.Error and forwards it to the OnError callback if configured.
// The HTTP response is already in-flight, so the error cannot be surfaced
// to the client or returned from Write; this hook exists for observability
// (logging, metrics, tracing).
func (w *etagWriter) reportWriteErr(err error, message string) {
	classified := codeETagWriteFailed.WrapTransient(err, message)

	if w.config.onError != nil {
		w.config.onError(classified)
	}
}

func (w *etagWriter) Write(b []byte) (int, error) {
	w.writeDefaultOK()

	if w.flushed {
		n, err := w.ResponseWriter.Write(b)
		if err != nil {
			return n, codeETagWriteFailed.WrapTransient(
				err,
				"etag writer streaming write failed",
			)
		}

		return n, nil
	}

	maxBufferSize := w.config.maxBufferSize
	if maxBufferSize > 0 && len(w.body)+len(b) > maxBufferSize {
		if w.config.onBufferOverflow != nil {
			w.config.onBufferOverflow(maxBufferSize)
		}

		w.streamBuffered()

		n, err := w.ResponseWriter.Write(b)
		if err != nil {
			return n, codeETagWriteFailed.WrapTransient(
				err,
				"etag writer overflow write failed",
			)
		}

		return n, nil
	}

	w.body = append(w.body, b...)

	return len(b), nil
}

func (w *etagWriter) flush(req *http.Request) {
	if w.flushed {
		return
	}

	tag := w.resolveETag()

	if tag.IsValid() {
		if w.shouldReturnNotModified(req, tag) {
			// RFC 7232 §4.1: a 304 response carries no message body, so drop
			// any body-length metadata the handler may have attached.
			w.Header().Del(headerContentLength)
			w.ResponseWriter.WriteHeader(http.StatusNotModified)
			w.headerCommitted = true

			if w.config.on304 != nil {
				w.config.on304(tag)
			}

			return
		}
	}

	// RFC 7230 §3.3: HEAD responses MUST NOT include a message body. The
	// buffered bytes still let us advertise an accurate Content-Length so a
	// client can size the representation without transferring it.
	if req.Method == http.MethodHead {
		w.Header().Set(headerContentLength, strconv.Itoa(len(w.body)))
	}

	w.markFlushed()

	w.writeHeaderToUnderlying()

	if req.Method == http.MethodHead {
		return
	}

	// Post-header-commit body writes are fundamentally unreportable: the
	// handler has returned and the HTTP response is already in-flight.
	// The error is classified and forwarded to OnError for observability.
	if len(w.body) > 0 {
		_, err := w.ResponseWriter.Write(w.body)
		if err != nil {
			w.reportWriteErr(err, "etag flush body write failed")
		}
	}
}

// resolveETag determines which ETag to use for this response. If
// SkipIfPresent is configured and the handler already set a valid ETag
// header, that value is respected. Otherwise, a new ETag is computed from
// the buffered body and set on the response header.
func (w *etagWriter) resolveETag() ETag {
	if w.config.skipIfPresent {
		existing := w.Header().Get(headerETag)
		if existing != "" {
			if tag, ok := ParseETag(existing); ok {
				return tag
			}
		}
	}

	tag := w.computeETag()

	if tag.IsValid() {
		w.Header().Set(headerETag, tag.String())

		if w.config.onETagGenerated != nil {
			w.config.onETagGenerated(tag)
		}
	}

	return tag
}

func (w *etagWriter) shouldReturnNotModified(req *http.Request, tag ETag) bool {
	if !w.isCacheableStatus() {
		return false
	}

	inm := strings.Join(req.Header.Values(headerIfNoneMatch), ", ")
	if inm == "" {
		return false
	}

	return MatchesIfNoneMatch(tag, inm)
}

func (w *etagWriter) computeETag() ETag {
	if len(w.body) == 0 && !w.headerBuffered {
		return ETag{}
	}

	opaque := w.config.hashFunc(w.body)

	return NewETag(opaque, w.config.strength)
}

func (w *etagWriter) isCacheableStatus() bool {
	return w.status == 0 || (w.status >= http.StatusOK && w.status < http.StatusMultipleChoices)
}

func (w *etagWriter) Flush() {
	if w.flushed {
		w.responseWrapper.Flush()

		return
	}

	w.reportAbandoned(w.config.onFlush)

	w.streamBuffered()
}

func (w *etagWriter) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	w.reportAbandoned(w.config.onHijack)

	w.markFlushed()

	w.writeHeaderToUnderlying()

	return w.responseWrapper.Hijack()
}

// streamBuffered switches the writer into streaming mode: it commits the
// buffered status header, writes the buffered body to the underlying
// ResponseWriter and flushes. From here on no ETag is computed.
func (w *etagWriter) streamBuffered() {
	w.markFlushed()

	w.writeHeaderToUnderlying()

	// Once the status line is committed a failed body write can no longer
	// reach the caller in a useful form. The error is classified and
	// forwarded to OnError for observability.
	if len(w.body) > 0 {
		_, err := w.ResponseWriter.Write(w.body)
		if err != nil {
			w.reportWriteErr(err, "etag flush body write failed")
		}

		w.body = w.body[:0]
	}

	w.responseWrapper.Flush()
}

// reportAbandoned fires an OnFlush or OnHijack hook: a flush or hijack
// called on the response abandons ETag generation, because everything after
// it streams unbuffered. It fires at most once per response, and never for
// a buffer overflow, which has its own hook in OnBufferOverflow.
func (w *etagWriter) reportAbandoned(hook func(*http.Request)) {
	if w.flushed || hook == nil {
		return
	}

	hook(w.request)
}

// markFlushed transitions the writer into streaming mode by setting the
// flushed flag. The buffered status header is committed separately via
// writeHeaderToUnderlying.
func (w *etagWriter) markFlushed() {
	w.flushed = true
}
