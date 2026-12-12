# entitytag — the RFC 7232 entity-tag domain type (package `entitytag`)

The shared domain type at the heart of [go-etag](../README.md): an opaque
validator string plus an explicit `Strength` (`Strong`/`Weak`), with the ABNF
parser and both §2.3.2 comparison functions. Extracted from `server/` on
2026-09-18 so the [server middleware](../server/README.md) and the
[client cache](../client/README.md) share one typed validator — dependency
direction `server → entitytag ← client`, with no `client → server` edge.

```go
import "github.com/larsartmann/go-etag/entitytag"

tag, ok := entitytag.ParseETag(`W/"abc123"`)
tags := entitytag.ParseETagList(`"a", W/"b", "c"`)

strong := entitytag.NewETag("abc123", entitytag.Strong)
strong.WeakEqual(tag)  // true  — weak comparison ignores strength
strong.StrongEqual(tag) // false — strong requires both to be strong
```

Surface:

- `ETag` with `String()` (wire format), `OpaqueTag()`, `IsWeak()`,
  `IsValid()`.
- `ParseETag` / `ParseETagList` — parsing with documented deviations from RFC
  7232 §2.3: the opaque-tag interior is not checked against `etagc`, the
  empty tag `""` is rejected, and a malformed list is read element by
  element. [docs/rfc7232-conformance.md](../docs/rfc7232-conformance.md)
  lists them next to the machine-checked reference.
- `MatchesIfNoneMatch` (weak comparison, §3.2) and `MatchesIfMatch` (strong
  comparison, §3.1) helpers for applications evaluating conditional requests
  by hand.
- `Strength.IsValid`.

`MatchesIfMatch` fails closed: a value that is neither `*` nor a list of
entity-tags never matches (RFC 9110 §13.1.1), so a malformed If-Match cannot
authorize an unsafe method. `MatchesIfNoneMatch` reads such a value leniently
and may report a match; at worst that costs one unnecessary `304`.

The grammar has a machine-checked reference: `spec/lean` holds an executable
RFC model, a transcription of this package's parser and theorems relating the
two, plus a conformance corpus that the `conformance*_test.go` files replay
against the real Go code. `scripts/check-lean-oracle.sh` runs the whole check.

The `server` package re-exports this entire surface (`etag.ETag`,
`etag.ParseETag`, …), so existing `go-etag/server` consumers need no import
change. Full API:
[pkg.go.dev/github.com/larsartmann/go-etag/entitytag](https://pkg.go.dev/github.com/larsartmann/go-etag/entitytag).
