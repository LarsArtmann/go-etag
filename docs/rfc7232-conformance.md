# RFC 7232 Conformance — `entitytag` package

Requirement-by-requirement account of how the entity-tag grammar and the three parser entry points
of the `entitytag` package (`ParseETag`, `ParseETagList`, `MatchesIfNoneMatch`, and
`MatchesIfMatch`) meet RFC 7232 (Conditional Requests) and RFC 9110 §13.1. The `server` package
re-exports all four unchanged, so this covers `etag.ParseETagList` and friends too.

The claims here rest on two things that are worthless alone: theorems about a Lean transcription of
the parser, and a corpus that shows the real Go code equals that transcription on its inputs. The
last two sections say exactly what they are and what a passing run proves.

Status legend:

| Mark      | Meaning                                             |
| --------- | --------------------------------------------------- |
| Done      | Implemented, and checked against the RFC model      |
| Deviation | Deliberately different; documented contract, pinned |

## §2.3 Entity-tag grammar

| RFC      | §            | Requirement (abridged)                                                                                  | Status    | Evidence                                                                                                                                                      |
| -------- | ------------ | ------------------------------------------------------------------------------------------------------- | --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| RFC 7232 | §2.3         | `entity-tag = [ weak ] opaque-tag`, `weak = "W/"` (case-sensitive), `opaque-tag = DQUOTE *etagc DQUOTE` | Deviation | `ParseETag` differs by D2, D3 and D5, and by nothing else: `TestConformance_ParseETagDeviatesOnlyAsDocumented`, `TestDeviationD2…D5`, theorem `parseETag_iff` |
| RFC 9110 | §5.5, §5.6.3 | A field value has no leading or trailing whitespace; `OWS = *( SP / HTAB )`                             | Done      | `MatchesIfMatch` strips OWS and nothing else (`trimOWS`); `TestMatchesIfMatch_FailsClosedOnMalformedValue`                                                    |
| RFC 9110 | §5.6.1.2     | A recipient MUST parse and ignore empty list elements                                                   | Done      | `MatchesIfMatch` accepts `"b",,"a",`; `TestMatchesIfMatch_FailsClosedOnMalformedValue`                                                                        |
| RFC 9110 | §13.1.1      | `If-Match = "*" / #entity-tag`: `*`, or a list of entity-tags                                           | Done      | `matchesIfMatch_eq_ifMatchHolds`: `MatchesIfMatch` is the RFC evaluation, exact for every current tag Go can represent                                        |
| RFC 7232 | §2.3         | A list of entity-tags is read element by element, in order                                              | Done      | On a well-formed list, `ParseETagList` returns the RFC's tags: `parseETagList_of_parseETagList`, `extractRawETags_of_parseETagList`                           |

The last row is where the deviations D3 and D4 attach; see below.

## §2.3.2 Comparison and §13.1 Evaluation

| RFC                | §               | Requirement (abridged)                                                 | Status    | Evidence                                                                                                           |
| ------------------ | --------------- | ---------------------------------------------------------------------- | --------- | ------------------------------------------------------------------------------------------------------------------ |
| RFC 7232, RFC 9110 | §2.3.2, §13.1.1 | If-Match uses strong comparison; "Otherwise, the condition is false"   | Done      | `TestConformance_MatchesIfMatchAgreesWithTheRFC`: 0 of 10,489 corpus rows differ; `matchesIfMatch_eq_ifMatchHolds` |
| RFC 7232, RFC 9110 | §2.3.2, §13.1.2 | If-None-Match uses weak comparison; "Otherwise, the condition is true" | Deviation | Exact on every well-formed value (`matchesIfNoneMatch_eq`); D4 on malformed values                                 |

## Documented deviations

| Class | What the RFC says                                                                 | What the Go code does                                                                            | Why it stays                                                                                                                                                | Pinned by                                                                                                                                                |
| ----- | --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- |
| D2    | Every byte inside the quotes must be an `etagc`: `%x21`, `%x23-7E`, or `obs-text` | `ParseETag` accepts any interior: `"a b"` and `"a"b"` parse                                      | Rejecting interiors would break callers that parse what they stored; scheduled as a v1.0.0 decision (`TODO_LIST.md`)                                        | `TestDeviationD2_OpaqueInteriorIsNotChecked`, corpus class `interiorOutside` (2,287 rows)                                                                |
| D3    | `ETag: ""` is one of the RFC's own examples                                       | `""` and `W/""` are rejected by `ParseETag` and dropped from lists                               | The zero `ETag{}` means "no tag"; an empty opaque value cannot be represented                                                                               | `TestDeviationD3_EmptyEntityTagIsRejected`, corpus classes `emptyTagRejected` (21) and `emptyTagDropped` (582)                                           |
| D4    | A value that is neither `*` nor a list of entity-tags is no list at all           | `ParseETagList` and `MatchesIfNoneMatch` keep the entity-tag-shaped elements of such a value     | For If-None-Match the worst outcome is one unnecessary `304`. `MatchesIfMatch` does not do it: it fails closed                                              | `TestDeviationD4_MalformedListIsSalvaged`, `TestMatchesIfMatch_FailsClosedOnMalformedValue`, theorems `extractRawETags_junk`, `extractRawETags_tag_junk` |
| D5    | Only SP and HTAB are whitespace around a field value                              | `strings.TrimSpace` strips `\n`, `\v`, `\f`, `\r` too, and the scanner treats them as separators | By the §5.5 grammar a field value holds no other whitespace than SP and HTAB, so the difference shows only for strings that did not come from an HTTP field | `TestDeviationD5_TrimsMoreThanOWS`, corpus class `trimmedBeyondOWS` (3)                                                                                  |

D2 has one firm edge: a list never yields a tag with a DQUOTE inside. The scanner closes an element
at its first DQUOTE, and DQUOTE is not an `etagc`, so that is exactly the RFC's rule for where an
opaque-tag ends. `ParseETag` alone can still return an opaque value that contains a DQUOTE
(`"a"b"` gives `a"b`), which violates the contract `NewETag` states. That is the first item on the
v1.0.0 list in `TODO_LIST.md`.

## The bug fixed on 2026-12-12

RFC 7232 Appendix A: "The ETag header field ABNF has been changed to not use quoted-string, thus
avoiding escaping issues." Until this fix `ParseETagList` split on commas the way it would for a
quoted-string: a backslash before a DQUOTE was honoured as an escape, so that DQUOTE did not close
the element. A backslash is an `etagc`, ordinary data. The list `"a\", "b"` therefore collapsed
into one bogus tag, and neither of its two real tags matched:

| Header value  | Old `ParseETagList`        | Old If-None-Match for `"b"` | New `ParseETagList`     | New If-None-Match for `"b"`    |
| ------------- | -------------------------- | --------------------------- | ----------------------- | ------------------------------ |
| `"a\", "b"`   | one tag, opaque `a\", "b`  | no match                    | `"a\"`, `"b"`           | match                          |
| `"a\"b", "c"` | opaque `a\"b`, opaque `c`  | no match                    | opaque `a\`, opaque `c` | no match (`"b"` is not listed) |
| `"a"x, "b"`   | `"b"` only: `"a"` was lost | match                       | `"a"`, `"b"`            | match                          |
| `"""`         | one tag, opaque `"`        | no match                    | nothing                 | no match                       |

The first row is the damage: a client whose cached tag is `"b"` re-downloaded the body instead of
getting a `304`. The last row is a contract violation: the old list path could return a tag with a
DQUOTE inside. `MatchesIfMatch` had a second, independent problem: it read a malformed value
leniently, so `If-Match: "a", *` or `"a", "a b"` matched `"a"` where RFC 9110 §13.1.1 says the
condition is false. It now fails closed, which is a behavior change for unsafe requests.

```go
package example

import "github.com/larsartmann/go-etag/entitytag"

// A backslash is data: the list has two tags, and both match.
var cached = entitytag.NewETag("b", entitytag.Strong)

func revalidate() bool {
	return entitytag.MatchesIfNoneMatch(cached, `"a\", "b"`)
}

// A malformed If-Match never matches.
func overwrite() bool {
	return entitytag.MatchesIfMatch(entitytag.NewETag("a", entitytag.Strong), `"a", *`)
}
```

Run against the old parser with the new tests, the corpus showed the size of it: 2,199 of 10,489
rows where the Go code differed from its model, 519 rows where `MatchesIfMatch` contradicted the
RFC, 374 well-formed lists and 186 If-None-Match verdicts that deviated beyond D4. The same tests
pass now.

## The machine-checked reference

`spec/lean` is a Lean 4 package that nothing in Go imports. It has five modules:

| File                         | Holds                                                                                                           |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------- |
| `ETagSpec/EntityTag.lean`    | The RFC model: the §2.3 grammar, the §5.6.1.2 list rule, and the §13.1.1 and §13.1.2 evaluation, all executable |
| `ETagSpec/GoModel.lean`      | A line-by-line transcription of `entitytag/entity_tag.go` and `entitytag/precondition.go`                       |
| `ETagSpec/Conformance.lean`  | Theorems relating the two                                                                                       |
| `ETagSpec/Differential.lean` | Closed facts, each checked by `decide`: the RFC's own examples and one witness per deviation                    |
| `ETagSpec/Corpus.lean`       | The conformance corpus generator                                                                                |
| `Audit.lean`                 | The axiom audit: fails on `sorry` or on any axiom but Lean's own three                                          |

The theorems that carry the weight:

- `matchesIfMatch_eq_ifMatchHolds`: for every field value and every current tag, `MatchesIfMatch`
  gives the verdict of RFC 9110 §13.1.1.
- `parseETag_iff`: `ParseETag` returns what the RFC model returns, for every input and tag where
  D2, D3 and D5 do not apply.
- `extractRawETags_of_parseETagList`, `parseETagList_of_parseETagList` and `matchesIfNoneMatch_eq`:
  on a value that is a well-formed list of entity-tags, the lenient read is exact.
- `extractRawETags_junk`, `extractRawETags_tag_junk`: junk costs only its own element. Behind an
  entity-tag and its junk, the scanner continues as if the value began at the next comma.

The corpus, `spec/lean/corpus/entitytag.tsv`, holds one input per row with both models' verdicts:
every string of length 4 or less over the nine symbols that guard a grammar decision (7,381 rows),
3,053 structured lists, and 55 targeted inputs such as the RFC's examples and the obs-text bytes.
On it the Go code deviates from the RFC model through D2 in 2,287 rows, through D5 in 3, rejects
the empty tag in 21 rows and drops it from 582 well-formed lists (D3), and salvages tags from
1,864 malformed values (D4). `TestConformance_DeviationProfile` pins these counts.

`scripts/check-lean-oracle.sh` runs the whole check: it builds the spec, runs the axiom audit,
regenerates the corpus and demands it be identical to the committed one, and replays it against the
real Go parser. It needs Go and the Lean toolchain pinned in `spec/lean/lean-toolchain`; without a
`lake` on `PATH` it provides one with `nix shell nixpkgs#lean4`. `scripts/pre-release-check.sh`
calls it. `scripts/test-check-lean-oracle.sh` proves that the gate can fail: on a throwaway
clone of the committed HEAD it plants eight faults one at a time and demands the gate's own
failure for each, from a `sorry` in the spec to a conformance test that skips.

## What a passing run proves

1. The theorems are about the Lean transcription of the parser, not about Go.
2. The corpus shows the real Go parser equals that transcription on its 10,489 inputs.
3. Only both together say something about Go, and only near the corpus.

The corpus is bounded: exhaustive only up to length 4 over nine symbols, ASCII plus a few obs-text
bytes, and one pair of current tags (`"a"` and `W/"a"`). The theorems are not bounded, but they
exempt D2, D3, D4 and D5 by name.

Two fuzz targets in `entitytag/entity_tag_fuzz_test.go` reach past the corpus with random inputs:
`FuzzParseETag` checks `ParseETag` against the grammar on every input where D2 and D5 do not apply,
and `FuzzExtractRawETags` checks the element scanner against a reference reader that was written
independently of it. The CI fuzz job runs each for 30 seconds. That is evidence, not a proof: a
value that is malformed in a way neither the corpus nor the fuzzer shows still has no evidence
beyond the code itself.
