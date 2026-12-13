package metrics_test

import (
	"bufio"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/larsartmann/go-etag/metrics"
	etag "github.com/larsartmann/go-etag/server"
)

// hijackRecorder is an httptest.ResponseRecorder that also implements http.Hijacker.
type hijackRecorder struct {
	*httptest.ResponseRecorder
}

func (*hijackRecorder) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	return nil, nil, nil
}

// attachTo wraps next in the ETag middleware and returns it with its counters.
func attachTo(next http.Handler) (http.Handler, *metrics.Counters) {
	cfg, counters := metrics.Attach(etag.DefaultETagConfig())

	return etag.New(cfg)(next), counters
}

func TestAttach_CountsFlush(t *testing.T) {
	t.Parallel()

	handler, counters := attachTo(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("streamed"))

		w.(http.Flusher).Flush()
	}))

	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/", nil))

	if rec.Header().Get("ETag") != "" {
		t.Fatal("a flushed response must carry no ETag")
	}

	got := counters.Snapshot()
	if got.Flushed != 1 || got.Generated != 0 || got.Hijacked != 0 {
		t.Fatalf("expected Flushed=1 Generated=0 Hijacked=0, got %+v", got)
	}
}

func TestAttach_CountsHijack(t *testing.T) {
	t.Parallel()

	handler, counters := attachTo(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _, _ = w.(http.Hijacker).Hijack()
	}))

	handler.ServeHTTP(
		&hijackRecorder{ResponseRecorder: httptest.NewRecorder()},
		httptest.NewRequest(http.MethodGet, "/", nil),
	)

	got := counters.Snapshot()
	if got.Hijacked != 1 || got.Flushed != 0 {
		t.Fatalf("expected Hijacked=1 Flushed=0, got %+v", got)
	}
}

func TestAttach_OverflowIsNotCountedAsFlushed(t *testing.T) {
	t.Parallel()

	cfg, counters := metrics.Attach(etag.DefaultETagConfig())
	cfg.MaxBufferSize = 4

	handler := etag.New(cfg)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("longer than four bytes"))
	}))

	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil))

	got := counters.Snapshot()
	if got.BufferOverflows != 1 || got.Flushed != 0 {
		t.Fatalf("expected BufferOverflows=1 Flushed=0, got %+v", got)
	}
}

func TestAttach_ChainsFlushAndHijackHooks(t *testing.T) {
	t.Parallel()

	paths := make(chan string, 2)

	cfg := etag.DefaultETagConfig()
	cfg.OnFlush = func(req *http.Request) { paths <- "flush " + req.URL.Path }
	cfg.OnHijack = func(req *http.Request) { paths <- "hijack " + req.URL.Path }

	cfg, counters := metrics.Attach(cfg)
	handler := etag.New(cfg)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _, _ = w.(http.Hijacker).Hijack()

		w.(http.Flusher).Flush()
	}))

	handler.ServeHTTP(
		&hijackRecorder{ResponseRecorder: httptest.NewRecorder()},
		httptest.NewRequest(http.MethodGet, "/events", nil),
	)

	if got := counters.Snapshot(); got.Hijacked != 1 || got.Flushed != 0 {
		t.Fatalf("expected Hijacked=1 Flushed=0, got %+v", got)
	}

	if got := <-paths; got != "hijack /events" {
		t.Errorf("consumer hook saw %q, want %q", got, "hijack /events")
	}

	select {
	case got := <-paths:
		t.Errorf("consumer OnFlush ran after a hijack with %q, want nothing", got)
	default:
	}
}

func TestHitRatio_IgnoresFlushedResponses(t *testing.T) {
	t.Parallel()

	handler, counters := attachTo(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/streamed" {
			w.(http.Flusher).Flush()

			return
		}

		_, _ = w.Write([]byte("hello metrics"))
	}))

	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/streamed", nil))

	first := httptest.NewRecorder()
	handler.ServeHTTP(first, httptest.NewRequest(http.MethodGet, "/", nil))

	second := httptest.NewRequest(http.MethodGet, "/", nil)
	second.Header.Set("If-None-Match", first.Header().Get("ETag"))
	handler.ServeHTTP(httptest.NewRecorder(), second)

	// OnETagGenerated fires for the 200 and again for the 304, because the
	// tag is computed to answer the conditional.
	if got := counters.Snapshot(); got.Flushed != 1 || got.Generated != 2 || got.NotModified != 1 {
		t.Fatalf("expected Flushed=1 Generated=2 NotModified=1, got %+v", got)
	}

	if ratio := counters.HitRatio(); ratio != 0.5 {
		t.Errorf("HitRatio() = %v, want 0.5: a flushed response is outside the ratio", ratio)
	}
}
