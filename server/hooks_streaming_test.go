package etag

import (
	"net/http"
	"testing"
)

// flushTwiceHandler flushes after each of its two writes.
func flushTwiceHandler() http.HandlerFunc {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("a"))

		w.(http.Flusher).Flush()

		_, _ = w.Write([]byte("b"))

		w.(http.Flusher).Flush()
	})
}

// hijackHandler takes the connection over as a WebSocket upgrade would.
func hijackHandler() http.HandlerFunc {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _, _ = w.(http.Hijacker).Hijack()
	})
}

func TestSpec_AbandonedETagHooks(t *testing.T) {
	t.Parallel()

	// Abandonment contract: a Flush or a Hijack on the response leaves it
	// streaming without an ETag. Each reports itself exactly once per
	// response, with the request it belongs to, so a consumer can name the
	// route that lost its ETag.

	t.Run("OnFlush fires once with the request when the handler flushes", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(newFlushHandler())

		req := newTestRequest(http.MethodGet)
		rec := newRecorder()

		handler.ServeHTTP(rec, req)

		if len(calls.flushes) != 1 {
			t.Fatalf("flush calls = %d, want 1", len(calls.flushes))
		}

		if calls.flushes[0] != req {
			t.Error("OnFlush must receive the request it belongs to")
		}

		if len(calls.hijacks) != 0 {
			t.Errorf("hijack calls = %d, want 0", len(calls.hijacks))
		}

		if len(calls.order) != 1 || calls.order[0] != hookCallFlush {
			t.Errorf("order = %v, want [%s]", calls.order, hookCallFlush)
		}

		assertETagEmpty(t, rec, "after flush")
		assertBody(t, rec, "partial more")
	})

	t.Run("a second Flush does not fire OnFlush again", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(flushTwiceHandler())

		rec := newRecorder()

		handler.ServeHTTP(rec, newTestRequest(http.MethodGet))

		if len(calls.flushes) != 1 {
			t.Errorf("flush calls = %d, want 1 for two Flush calls", len(calls.flushes))
		}

		assertBody(t, rec, "ab")
	})

	t.Run("OnHijack fires once with the request", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(hijackHandler())

		req := newTestRequest(http.MethodGet)
		rec := newHijackRecorder()

		handler.ServeHTTP(rec, req)

		if len(calls.hijacks) != 1 {
			t.Fatalf("hijack calls = %d, want 1", len(calls.hijacks))
		}

		if calls.hijacks[0] != req {
			t.Error("OnHijack must receive the request it belongs to")
		}

		if len(calls.flushes) != 0 {
			t.Errorf("flush calls = %d, want 0", len(calls.flushes))
		}

		if len(calls.order) != 1 || calls.order[0] != hookCallHijack {
			t.Errorf("order = %v, want [%s]", calls.order, hookCallHijack)
		}

		if !rec.hijacked {
			t.Error("the hijack must reach the underlying writer")
		}
	})

	t.Run("OnHijack fires when the underlying writer cannot be hijacked", func(t *testing.T) {
		t.Parallel()

		// The writer has switched to streaming mode either way, so the ETag
		// is abandoned either way.

		var hijackErr error

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			_, _, hijackErr = w.(http.Hijacker).Hijack()
		}))

		handler.ServeHTTP(newNonHijackableRecorder(), newTestRequest(http.MethodGet))

		if hijackErr == nil {
			t.Fatal("Hijack() error = nil, want the unsupported-writer error")
		}

		if len(calls.hijacks) != 1 {
			t.Errorf("hijack calls = %d, want 1", len(calls.hijacks))
		}
	})

	t.Run("a hijacked response does not also fire OnFlush", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			_, _, _ = w.(http.Hijacker).Hijack()

			w.(http.Flusher).Flush()
		}))

		handler.ServeHTTP(newHijackRecorder(), newTestRequest(http.MethodGet))

		if len(calls.order) != 1 || calls.order[0] != hookCallHijack {
			t.Errorf("order = %v, want [%s] alone", calls.order, hookCallHijack)
		}
	})
}

func TestSpec_AbandonedETagHookSuppression(t *testing.T) {
	t.Parallel()

	// Suppression contract: a buffer overflow reports itself through
	// OnBufferOverflow alone, and a response that gets an ETag reports no
	// abandonment at all.

	t.Run("a buffer overflow fires OnBufferOverflow and not OnFlush", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		cfg := calls.attachToDefault()
		cfg.MaxBufferSize = overflowSpecLimit

		handler := New(cfg)(newWriteBodyHandler([]byte("longer than the limit")))

		handler.ServeHTTP(newRecorder(), newTestRequest(http.MethodGet))

		if len(calls.overflows) != 1 {
			t.Fatalf("overflow calls = %d, want 1", len(calls.overflows))
		}

		if len(calls.flushes) != 0 || len(calls.hijacks) != 0 {
			t.Errorf("order = %v, want [%s] alone", calls.order, hookCallOverflow)
		}
	})

	t.Run("a tagged response fires neither abandonment hook", func(t *testing.T) {
		t.Parallel()

		calls := &hookRecorder{}
		handler := New(calls.attachToDefault())(newWriteBodyHandler([]byte("hello world")))

		rec := newRecorder()

		handler.ServeHTTP(rec, newTestRequest(http.MethodGet))

		if len(calls.order) != 1 || calls.order[0] != hookCallGenerated {
			t.Errorf("order = %v, want [%s] alone", calls.order, hookCallGenerated)
		}

		if rec.Header().Get(headerETag) == "" {
			t.Error("ETag must be set when the handler never flushes")
		}
	})
}
