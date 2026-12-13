// Package metrics turns the server package's observability hooks into
// ready-made atomic counters for cache hit-ratio and streaming monitoring.
//
// [etag.ETagConfig] exposes single-valued hooks (OnETagGenerated, On304,
// OnBufferOverflow, OnFlush, OnHijack). This package attaches counting implementations that
// preserve any hooks the consumer already installed, so a Prometheus
// exporter or a slog logger and these counters can coexist on one config:
//
//	cfg, counters := metrics.Attach(etag.DefaultETagConfig())
//	handler := etag.New(cfg)(mux)
//
//	// elsewhere:
//	slog.Info("etag cache", "hit_ratio", counters.HitRatio())
//
// The package is intentionally metric-agnostic: it exposes plain atomic
// counters and leaves exposition format (Prometheus, OpenTelemetry, slog)
// to the consumer, keeping go-etag free of a telemetry dependency. It is
// the ready-made companion to the hooks documented in the server package.
package metrics
