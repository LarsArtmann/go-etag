# go-etag

> Two-sided RFC 7232 HTTP ETag library for Go — server middleware that generates entity-tags and answers `If-None-Match` with `304 Not Modified`, plus a client transport that caches conditional GETs for any `http.Client`.

[![CI](https://github.com/LarsArtmann/go-etag/actions/workflows/ci.yml/badge.svg)](https://github.com/LarsArtmann/go-etag/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/LarsArtmann/go-etag)](https://github.com/LarsArtmann/go-etag/releases)
[![Go Version](https://img.shields.io/badge/Go-1.27+-00ADD8?logo=go&logoColor=white)](https://go.dev)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Go Reference](https://pkg.go.dev/badge/github.com/larsartmann/go-etag/server.svg)](https://pkg.go.dev/github.com/larsartmann/go-etag/server)

| Package                                                                                                  | Purpose                                                                        |
| -------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| [`go-etag/server`](https://pkg.go.dev/github.com/larsartmann/go-etag/server) (package `etag`)            | Server middleware: generate ETags from bodies, answer `If-None-Match` with 304 |
| [`go-etag/client`](https://pkg.go.dev/github.com/larsartmann/go-etag/client) (package `etagclient`)      | Client `http.RoundTripper`: conditional GET cache, 304 rebuilt as 200          |
| [`go-etag/entitytag`](https://pkg.go.dev/github.com/larsartmann/go-etag/entitytag) (package `entitytag`) | Shared RFC 7232 §2.3 entity-tag domain type: parse, strength, comparisons      |
| [`go-etag/metrics`](https://pkg.go.dev/github.com/larsartmann/go-etag/metrics) (package `metrics`)       | Ready-made atomic counters for the server's observability hooks                |
| `go-etag` (root)                                                                                         | Deprecated alias shim for the server package; removed in v1.0.0                |

---

## Why?

Every HTTP API that serves reusable representations should send `ETag` headers and honor `If-None-Match`. Doing this by hand in every handler is repetitive, error-prone, and easy to get wrong (HEAD bodies, Content-Length on 304, weak vs strong comparison, malformed header parsing).

**go-etag** is a single-middleware solution that:

- **Buffers the response body**, computes an ETag, and sets the header automatically.
- **Handles `If-None-Match`** with RFC 7232 weak comparison, returning `304 Not Modified` when the client's cache is fresh.
- **Respects handler-set ETags** when `SkipIfPresent` is enabled, so database revision numbers and other strong validators pass through.
- **Streams gracefully** when the body exceeds `MaxBufferSize` or the handler calls `Hijack`/`Flush`.
- **Classifies errors** via [`go-error-family`](https://github.com/larsartmann/go-error-family) for retry-aware observability.

On the client side, **`go-etag/client`** wraps any `http.Client` transport:

- **Replays stored validators** as `If-None-Match`, turning unchanged re-fetches into free 304s.
- **Rebuilds 304s as 200s** with the cached body, so SDKs and callers see no difference.
- **Freshens rebuilt 200s per RFC 9111 §4.3.4** — every header field the 304 provides replaces the cached value (Date, Age, rate limits), so a stale edge cache cannot hide behind old metadata.
- **Surfaces `Age`** verbatim, the RFC 9111 §5.1 signal that a 200 came from an edge copy the origin has not freshly validated.
- **Invalidates after mutations** — a non-error response to an unsafe method (PUT/POST/…) drops the stored entry (RFC 9111 §4.4).
- **Freshens via HEAD** — a matching HEAD 200 updates stored metadata (or invalidates it) per RFC 9111 §4.3.5, without spending a GET.
- **Never stores `Cache-Control: no-store` responses** (RFC 9111 §3), honors a `no-store` **request** by bypassing the cache (§5.2.2.5), and never clobbers a caller-supplied `If-None-Match`.
- **Bounded memory** — FIFO eviction (`MaxEntries`) and a body-size cap (`MaxBodyBytes`).

Zero configuration required on either side — wrap and go.

## Server Quick Start

```go
package main

import (
    "net/http"

    etag "github.com/larsartmann/go-etag/server"
)

func main() {
    mux := http.NewServeMux()
    mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        _, _ = w.Write([]byte("hello world"))
    })

    // Wrap the entire mux — every GET/HEAD response gets an ETag.
    server := &http.Server{
        Addr:     ":8080",
        Handler:  etag.New(etag.DefaultETagConfig())(mux),
    }

    _ = server.ListenAndServe()
}
```

Verify with curl:

```bash
# First request — server computes and returns the ETag
curl -v http://localhost:8080/
# < ETag: "779a65e7023cd2e7"

# Second request — client sends If-None-Match, server returns 304
curl -v -H 'If-None-Match: "779a65e7023cd2e7"' http://localhost:8080/
# < HTTP/1.1 304 Not Modified
# (no body transferred)
```

## Client Quick Start

```go
package main

import (
    "net/http"

    etagclient "github.com/larsartmann/go-etag/client"
)

func main() {
    client := &http.Client{
        Transport: etagclient.NewTransport(http.DefaultTransport, etagclient.Options{}),
    }

    // First GET stores the response under its ETag; the second GET sends
    // If-None-Match and is rebuilt from cache when the server answers 304.
    resp, err := client.Get("https://api.example.com/users")
    _ = resp
    _ = err
}
```

### Client options

```go
transport := etagclient.NewTransport(next, etagclient.Options{
    KeyFunc:         nil,                        // nil = request URL; see warning below
    MaxEntries:      256,                        // FIFO cache bound (default 256)
    MaxBodyBytes:    1024 * 1024,                // largest cached body (default 1 MiB)
    FreshenOn304:    etagclient.FreshenPerRFC(), // default; FreshenFields(...) restricts; FreshenNone() disables
    FromCacheHeader: "",                         // marker header set on rebuilt responses
})
```

| Field             | Type                         | Default           | Description                                                                                                                                                                                                           |
| ----------------- | ---------------------------- | ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `KeyFunc`         | `func(*http.Request) string` | URL string        | Derives the cache key. Must scope by credential when responses vary by caller                                                                                                                                         |
| `MaxEntries`      | `int`                        | `256`             | Cache bound; oldest entry evicted (FIFO)                                                                                                                                                                              |
| `MaxBodyBytes`    | `int`                        | `1048576` (1 MiB) | Larger bodies pass through uncached, fully intact. Counts decoded bytes when gzip is transparently decompressed                                                                                                       |
| `FreshenOn304`    | `FreshenPolicy`              | `FreshenPerRFC()` | `FreshenPerRFC()` freshens every 304-provided field per RFC 9111 §4.3.4 (except hop-by-hop, Content-Length, Content-Range); `FreshenFields("X", …)` restricts freshening to those fields; `FreshenNone()` disables it |
| `FromCacheHeader` | `string`                     | `""`              | When set, rebuilt responses carry it with value `1` for diagnostics                                                                                                                                                   |

`transport.Stats()` reports `Stats{Hits, Stored, Entries}` for cache telemetry.

> **Credential warning:** the default key ignores credentials. If the same URL
> can return different responses for different callers (Authorization header,
> cookies), supply a `KeyFunc` that includes a credential fingerprint, or one
> principal's cached response may be served to another.

### Cache policy: who owns which headers

The transport keeps the validator story airtight; the rest of the cache policy stays yours:

- **The transport owns `ETag` and `If-None-Match`.** A 304 keeps the stored validator (adopting the 304's when the server renames it, rejecting it when it names a different representation), and rebuilt responses never lose or invent one.
- **You own `Cache-Control` and `Vary`.** The transport revalidates before every replay, so it never serves a stored body without asking — but it does not parse or negotiate `Vary`. When the same URL serves different representations by request header, encode those headers (and credentials) into `KeyFunc`, exactly as the credential warning above requires.
- **Mind the middleware order.** The ETag middleware must see the final representation: place it beneath (closer to the handler than) compression, so the tag describes the uncompressed bytes. Wrapped outside compression, the ETag describes compressed bytes and silently varies with `Content-Encoding`, defeating revalidation. The same rule applies on the client: the caching transport caches whatever bytes the inner transport chain hands it.

## Features

- **Dedicated `ETag` type** with RFC 7232 §2.3.2 strong and weak comparison methods
- **FNV-64a hashing** by default (fast, 64-bit, collision-resistant for practical body counts)
- **RFC 7232 weak comparison** for `If-None-Match` (treats `W/"abc"` and `"abc"` as equivalent)
- **RFC 7230 compliant HEAD** — sets `Content-Length` without sending a body
- **RFC 7232 §4.1 compliant 304** — strips `Content-Length`, includes `ETag`
- **`SkipIfPresent`** — respect handler-set ETags instead of overwriting them
- **`Skip` predicate** — exclude specific routes (SSE, large downloads, streaming)
- **`MatchesIfMatch`** — exported helper for RFC 7232 §3.1 strong comparison (lost-update prevention)
- **Buffer overflow handling** — responses exceeding `MaxBufferSize` stream without an ETag
- **Hijack/Flush aware** — switches to streaming mode when the handler hijacks or flushes, and reports it through the `OnHijack` and `OnFlush` hooks
- **Classified errors** via `go-error-family` for retry decisions
- **Zero-value safe** — `ETagConfig{}` clamps to defaults (no unbounded buffering)
- **High test coverage** with table-driven unit tests, fuzz tests, BDD-style RFC specs, and real-server integration tests

## The ETag Type

The `etag.ETag` type represents an RFC 7232 entity-tag with explicit strength:

```go
tag := etag.NewETag("abc123", etag.Strong)

tag.String()        // "abc123"         — wire format for HTTP headers
tag.OpaqueTag()     // abc123           — unquoted opaque content
tag.IsWeak()        // false
tag.IsValid()       // true             — zero-value ETag{} is not valid

weak := etag.NewETag("abc123", etag.Weak)
weak.String()       // W/"abc123"

// RFC 7232 §2.3.2 comparison functions:
tag.StrongEqual(weak)  // false — strong requires both to be strong
tag.WeakEqual(weak)    // true  — weak ignores strength

// Parsing from header values:
parsed, ok := etag.ParseETag(`W/"abc123"`)
tags := etag.ParseETagList(`"a", W/"b", "c"`)
```

## Configuration

```go
cfg := etag.ETagConfig{
    Strength:         etag.Strong,             // etag.Strong (default) or etag.Weak
    MaxBufferSize:    1024 * 1024,             // 1 MB buffer before streaming (default)
    HashFunc:         nil,                     // nil = FNV-64a; or func([]byte) string
    SkipIfPresent:    false,                   // true = respect handler-set ETags
    Skip:             nil,                     // func(*http.Request) bool — skip routes
    OnError:          nil,                     // func(*errorfamily.Error) — write-failure hook
    OnETagGenerated:  nil,                     // func(etag.ETag) — fires per computed tag
    On304:            nil,                     // func(etag.ETag) — fires per 304 Not Modified
    OnBufferOverflow: nil,                     // func(int) — fires when MaxBufferSize is exceeded
    OnFlush:          nil,                     // func(*http.Request) — fires when a Flush drops the ETag
    OnHijack:         nil,                     // func(*http.Request) — fires when the handler hijacks
}

// Validate checks for invalid field values. Call at startup.
if err := cfg.Validate(); err != nil {
    log.Fatal(err)
}

handler := etag.New(cfg)(myHandler)
```

| Field              | Type                       | Default          | Description                                                     |
| ------------------ | -------------------------- | ---------------- | --------------------------------------------------------------- |
| `Strength`         | `Strength`                 | `Strong`         | Strong or weak validator per RFC 7232 §2.1                      |
| `MaxBufferSize`    | `int`                      | `1048576` (1 MB) | Max bytes buffered before abandoning ETag and streaming         |
| `HashFunc`         | `func([]byte) string`      | FNV-64a          | Computes the opaque-tag value from the body. Nil = FNV-64a      |
| `SkipIfPresent`    | `bool`                     | `false`          | When true, handler-set ETags are respected and not overwritten  |
| `Skip`             | `func(*http.Request) bool` | `nil`            | When non-nil, requests returning true bypass ETag processing    |
| `OnError`          | `func(*errorfamily.Error)` | `nil`            | Called when a post-commit write fails (client disconnect, etc.) |
| `OnETagGenerated`  | `func(ETag)`               | `nil`            | Fires each time the middleware computes and sets a new tag      |
| `On304`            | `func(ETag)`               | `nil`            | Fires after a 304 is committed; the cache-hit signal            |
| `OnBufferOverflow` | `func(int)`                | `nil`            | Fires once when a response exceeds MaxBufferSize (arg = limit)  |
| `OnFlush`          | `func(*http.Request)`      | `nil`            | Fires once when a Flush leaves the response without an ETag     |
| `OnHijack`         | `func(*http.Request)`      | `nil`            | Fires once when the handler takes the connection over           |

## Observability Hooks

The library takes no telemetry dependency. Instead, five lifecycle hooks
give any backend (OpenTelemetry, Prometheus, slog) full visibility in a few
lines:

- `OnETagGenerated` — the denominator of your cache hit ratio. Fires only for
  tags **computed** by the middleware, not handler-provided ones under
  `SkipIfPresent`.
- `On304` — the cache hit. Fires after the 304 is committed, in addition to
  `OnETagGenerated` (which fires first).
- `OnBufferOverflow` — a response that exceeded `MaxBufferSize` and streamed
  without an ETag. Fires at most once per response; a handler-initiated
  `Flush()` does not fire it.
- `OnFlush` — the case nothing else reports: a handler or framework called
  `Flush()`, so the response streams without an ETag (templ pages, SSE,
  chunked writes). Fires at most once per response, with the request, so the
  hook can name the route that flushed.
- `OnHijack` — the handler took the connection over, which leaves the response
  without an ETag as well. Fires with the request, before the hijack reaches
  the underlying writer.

All hooks fire synchronously in the request goroutine; keep them fast and
panic-free (net/http isolates panics the same way as handler panics). The
pattern is the same for every backend — point the hooks at your handles:

```go
var cacheHits, etagWrites atomic.Int64 // or otel metric / prom counters

cfg := etag.DefaultETagConfig()
cfg.OnETagGenerated = func(etag.ETag) { etagWrites.Add(1) }
cfg.On304 = func(etag.ETag) { cacheHits.Add(1) }
```

See `ExampleNew_observabilityHooks` in the [server package GoDoc](https://pkg.go.dev/github.com/larsartmann/go-etag/server)
for a runnable version deriving a hit ratio from plain counters.

### Ready-made counters: the metrics package

If hand-wiring counters is more ceremony than you want,
[`github.com/larsartmann/go-etag/metrics`](https://pkg.go.dev/github.com/larsartmann/go-etag/metrics)
attaches them in one call — and preserves any hooks you already installed
(yours run after the counting):

```go
import "github.com/larsartmann/go-etag/metrics"

cfg, counters := metrics.Attach(etag.DefaultETagConfig())
handler := etag.New(cfg)(mux)

// elsewhere:
slog.Info("etag cache", "hit_ratio", counters.HitRatio())
```

`Counters` exposes plain `atomic.Int64` fields (`Generated`, `NotModified`,
`BufferOverflows`, `Flushed`, `Hijacked`), a `Snapshot()` copy, and
`HitRatio()` — the fraction of tag-computing responses answered 304
(`NotModified / Generated`; both hooks fire for a 304 on a computed tag, so
`Generated` alone is the exact denominator). A flushed, hijacked or overflowed
response is outside that ratio: count it in its own counter. Exposition format
stays yours: the package is metric-agnostic on purpose, so Prometheus,
OpenTelemetry, or slog read the same counters.

## Strong vs Weak Validators

RFC 7232 §2.1 defines two validator strengths:

| Strength | Wire format  | Guarantees                                       | Use for If-Match? |
| -------- | ------------ | ------------------------------------------------ | ----------------- |
| Strong   | `"abc123"`   | Changes whenever the representation data changes | Yes               |
| Weak     | `W/"abc123"` | May not change for every representation change   | No                |

The default FNV-64a hash produces **strong** validators. Use weak validators when your hash function may produce the same value for semantically equivalent but byte-different representations (e.g., JSON key reordering, whitespace normalization).

## Conditional Request Helpers

### If-None-Match (automatic)

The middleware handles `If-None-Match` automatically for GET and HEAD using **weak comparison** (RFC 7232 §3.2). You don't need to write any code.

### If-Match (manual, for unsafe methods)

For `PUT`, `POST`, and `DELETE`, evaluate `If-Match` in your handler using **strong comparison** (RFC 7232 §3.1) to prevent lost updates:

```go
func updateHandler(w http.ResponseWriter, r *http.Request) {
    currentTag := etag.NewETag(currentRevision, etag.Strong)

    if !etag.MatchesIfMatch(currentTag, r.Header.Get("If-Match")) {
        w.WriteHeader(http.StatusPreconditionFailed)
        return
    }

    // ... perform the update ...
}
```

## How It Works

```
Request (GET/HEAD)
    │
    ▼
┌──────────────────┐     Non-GET/HEAD or Skip → pass through (no ETag)
│  Buffer response │
│  body in memory  │
└────────┬─────────┘
         │
         ▼  handler returns
┌──────────────────┐
│  Compute ETag    │     FNV-64a of buffered body (or custom HashFunc)
│  from body       │
└────────┬─────────┘
         │
    ┌────┴────┐
    │ ETag    │
    │ valid?  │
    ├─────────┤
    │ No      │──→ stream body without ETag (overflow / hijack / flush)
    │ Yes     │
    └────┬────┘
         │
         ▼
┌──────────────────┐
│ If-None-Match    │     RFC 7232 weak comparison
│ matches?         │
├──────────────────┤
│ Yes (2xx status) │──→ 304 Not Modified (strip Content-Length, keep ETag)
│ No               │──→ 200 + body + ETag
└──────────────────┘
```

Only `GET` and `HEAD` requests with cacheable status codes (200-299) are eligible for `304`. The middleware never buffers `POST`, `PUT`, or other methods.

## RFC Compliance

| RFC      | Section | Requirement                                    | Status                                 |
| -------- | ------- | ---------------------------------------------- | -------------------------------------- |
| RFC 7232 | §2.1    | Strong and weak validator types                | Compliant                              |
| RFC 7232 | §2.3    | Entity-tag ABNF parsing                        | 3 documented leniencies                |
| RFC 7232 | §2.3.2  | Strong and weak comparison functions           | Compliant                              |
| RFC 7232 | §3.1    | `If-Match` strong comparison helper            | Compliant                              |
| RFC 7232 | §3.2    | `If-None-Match` weak comparison (304 handling) | Compliant, lenient on malformed values |
| RFC 7232 | §4.1    | 304 strips Content-Length, includes ETag       | Compliant                              |
| RFC 7230 | §3.3    | HEAD sets Content-Length without a body        | Compliant                              |

The client transport's requirement-by-requirement RFC 9111 conformance table — including the documented `Vary` deviation and what is deliberately not applicable — lives in [`docs/rfc9111-conformance.md`](docs/rfc9111-conformance.md).

The entity-tag side has the same kind of table, [`docs/rfc7232-conformance.md`](docs/rfc7232-conformance.md): where the parser deviates from the RFC and why, and what a backslash in a list means (data, not an escape: the list `"a\", "b"` has two tags). Both conformance tables rest on a machine-checked reference, [`spec/lean`](spec/lean): theorems about a Lean transcription of the parser, and a corpus of 10,489 inputs that the `entitytag` tests replay against the real Go code. `scripts/check-lean-oracle.sh` runs the whole check.

## Error Classification

Errors from the ETag writer are classified using [`go-error-family`](https://github.com/larsartmann/go-error-family):

| Code                          | Family         | Retryable | When                                             |
| ----------------------------- | -------------- | --------- | ------------------------------------------------ |
| `http.etag_write_failed`      | Transient      | Yes       | Write failure during streaming or overflow       |
| `http.hijack_unsupported`     | Infrastructure | No        | ResponseWriter doesn't implement `http.Hijacker` |
| `http.hijack_failed`          | Transient      | Yes       | Underlying `Hijack()` call fails                 |
| `http.etag_config_invalid`    | Rejection      | No        | `ETagConfig` validation failure                  |
| `http.etag_hash_write_failed` | Orchestration  | No        | Hash function contract violation (bug)           |

Call `etag.RegisterErrorClassifications()` once at startup to enable classification:

```go
func main() {
    etag.RegisterErrorClassifications()
    // ... start server ...
}
```

For retry-aware routing without string parsing, the typed surface (`etag.Code`
with six family constructors, `etag.DomainOf`/`etag.InDomain`) lets consumers
branch on failing component — see `ExampleCode`, `ExampleDomainOf`, and
`ExampleInDomain` in the [server package GoDoc](https://pkg.go.dev/github.com/larsartmann/go-etag/server).

## Benchmarks

Measured on AMD Ryzen AI MAX+ 395 on 2026-12-14 (Go 1.27.4, `-count=6`, on a quiet machine; a second pass agreed within 3 percent):

| Benchmark                         | ns/op | B/op | allocs/op |
| --------------------------------- | ----- | ---- | --------- |
| Full middleware (GET + body)      | 734   | 1160 | 13        |
| Full middleware (GET + 304 match) | 893   | 1200 | 15        |
| `MatchesIfNoneMatch` (single tag) | 77    | 40   | 2         |
| `MatchesIfNoneMatch` (3-tag list) | 214   | 232  | 4         |

Client transport (`go test -bench=. ./client/`):

| Benchmark                       | ns/op | B/op | allocs/op |
| ------------------------------- | ----- | ---- | --------- |
| `Transport` fresh 200 (store)   | 1846  | 2576 | 21        |
| `Transport` 304 rebuild (cache) | 1828  | 2576 | 21        |

The middleware adds sub-microsecond overhead per request. For a typical API returning small JSON payloads, the ETag computation and If-None-Match matching are negligible compared to network I/O; on the client side, one cache rebuild costs less than a single network round trip by three orders of magnitude.

## Installation

Each package is its own Go module (same repo, same release train) — you depend on exactly what you import:

```bash
go get github.com/larsartmann/go-etag/server      # server middleware (package etag) — pulls entitytag
go get github.com/larsartmann/go-etag/client      # client transport (package etagclient) — pulls entitytag, not the server
go get github.com/larsartmann/go-etag/entitytag   # entity-tag domain type (package entitytag) — zero dependencies
go get github.com/larsartmann/go-etag/metrics     # hook counters companion (package metrics) — pulls the server module
```

All modules release together under one version (for example `server@v0.6.3` and `client@v0.6.3`): each tag points at the commit where that module's `go.mod`/`go.sum` was finalized, and the module sources are identical across the staircase. Import paths are unchanged from the single-module era.

### Upgrading from v0.1.x

> The root package `github.com/larsartmann/go-etag` is now a deprecated alias
> shim for the server package. Existing code keeps compiling unchanged
> (deprecation warnings only); migration is a pure import-path swap:
>
> ```go
> // Before:
> import "github.com/larsartmann/go-etag"
>
> // After:
> import "github.com/larsartmann/go-etag/server"
> ```
>
> The package name stays `etag`, so no call-site changes are needed. The shim
> is removed in v1.0.0.

### Upgrading from v0.2.x

> `Options.PreserveOn304 []string` is replaced by `Options.FreshenOn304 FreshenPolicy`.
> The nil-vs-empty-slice overload is gone; each policy is now a named constructor:
>
> ```go
> // Before (v0.2.x):
> transport := etagclient.NewTransport(next, etagclient.Options{
>     PreserveOn304: []string{"Date", "X-RateLimit-Remaining"}, // nil = "Date" only; empty = merge nothing
> })
>
> // After (v0.3.x):
> transport := etagclient.NewTransport(next, etagclient.Options{
>     FreshenOn304: etagclient.FreshenFields("Date", "X-RateLimit-Remaining"),
> })
> ```
>
> | v0.2.x                         | v0.3.x                             |
> | ------------------------------ | ---------------------------------- |
> | omitted / `nil`                | `FreshenPerRFC()` (the zero value) |
> | `[]string{"Date", "X", …}`     | `FreshenFields("Date", "X", …)`    |
> | `[]string{}` (freshen nothing) | `FreshenNone()`                    |
>
> One behavior change rides along: under v0.2.0 a `nil` `PreserveOn304` merged
> only `Date`; the `FreshenPerRFC()` default is RFC 9111 §4.3.4 — every field
> the 304 provides replaces the stored value (except hop-by-hop fields,
> `Content-Length`/`Content-Range`, and a transparently decoded body's
> `Content-Encoding`). If you want the old narrow behavior, say it explicitly
> with `FreshenFields("Date")`.

### Upgrading from v0.3.x

> Two changes in v0.4.0 can touch existing code:
>
> - **Minimum Go is 1.27** — the modules pin the floor in minor form
>   (`go 1.27` in go.mod, deliberate MVS de-poisoning policy); bump your
>   toolchain and (if pinned) your `GOTOOLCHAIN`/CI `go-version` before
>   bumping the dependency.
> - **`ErrInvalidConfig` is declared as the `error` interface**, not
>   `*errorfamily.Error`. `errors.Is(err, ErrInvalidConfig)` is unchanged
>   (matching is by code and family, never identity); only variables declared
>   with the concrete sentinel type need widening:
>
> ```go
> // Before (v0.3.x):
> var sentinel *errorfamily.Error = etag.ErrInvalidConfig
>
> // After (v0.4.x):
> var sentinel error = etag.ErrInvalidConfig
> ```
>
> Everything else is additive: the new `entitytag` package is re-exported by
> the server package, so `etag.ETag` and existing imports compile unchanged.

## License

MIT
