package etag

import (
	"net/http"
	"sync"
	"testing"
)

const (
	concurrentRequests  = 100
	conditionalCaseSpan = 3
)

// TestSpec_MiddlewareUnderConcurrentRequests sends concurrent requests
// through one middleware with three kinds of If-None-Match: the exact tag, a
// foreign tag and the weak form of the same tag. Every request shares one
// resolved configuration, so a race or a cross-request leak would show here
// as a wrong status (and to the race detector).
func TestSpec_MiddlewareUnderConcurrentRequests(t *testing.T) {
	t.Parallel()

	body := []byte("representation shared by every concurrent request")
	tag := NewETag(defaultHashFunc(body), Strong)
	weakTag := NewETag(tag.OpaqueTag(), Weak)
	handler := New(DefaultETagConfig())(newWriteBodyHandler(body))

	waitGroup := sync.WaitGroup{}

	for i := range concurrentRequests {
		waitGroup.Go(func() {
			req := newTestRequest(http.MethodGet)

			switch i % conditionalCaseSpan {
			case 0:
				req.Header.Set(headerIfNoneMatch, tag.String())
			case 1:
				req.Header.Set(headerIfNoneMatch, `"no-such-representation"`)
			case 2:
				req.Header.Set(headerIfNoneMatch, weakTag.String())
			}

			rec := newRecorder()
			handler.ServeHTTP(rec, req)

			want := http.StatusNotModified
			if i%conditionalCaseSpan == 1 {
				want = http.StatusOK
			}

			if rec.Code != want {
				t.Errorf(
					"request %d (conditional case %d): status = %d, want %d",
					i,
					i%conditionalCaseSpan,
					rec.Code,
					want,
				)
			}
		})
	}

	waitGroup.Wait()
}
