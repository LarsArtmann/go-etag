import ETagSpec.EntityTag
import ETagSpec.GoModel

/-!
# Differential check: go-etag's parser against the RFC model

Every theorem here is closed and checked by `decide`: a concrete, machine-checked fact about one
input. `ETagSpec.Conformance` holds the theorems that are true for every input.

The documented deviations of the transcribed Go parser (`docs/rfc7232-conformance.md`):

| Class | Deviation                                                                                         |
| ----- | ------------------------------------------------------------------------------------------------- |
| D2    | `ParseETag` does not check the opaque-tag interior against `etagc`.                                |
| D3    | The RFC-valid empty entity-tag `""` is rejected, because the zero `ETag` means "no tag".           |
| D4    | `ParseETagList` and `MatchesIfNoneMatch` keep the entity-tag-shaped elements of a malformed value. |
| D5    | `strings.TrimSpace` strips more than OWS.                                                          |

`MatchesIfMatch` has no deviation: it is the RFC evaluation with the empty tags removed
(`ETagSpec.Conformance.matchesIfMatch_eq_ifMatchHolds`).
-/

namespace ETagSpec.Differential

/-- The bounded universe: strings over the symbols that guard a grammar decision. -/
def alphabet : List Char := ['"', 'W', '/', 'a', '\\', ',', ' ', '*']

/-- All strings over `alphabet` of length at most `n`. -/
def stringsUpTo (alphabet : List Char) : Nat → List (List Char)
  | 0 => [[]]
  | n + 1 =>
      let shorter := stringsUpTo alphabet n
      shorter ++ (shorter.filter (fun s => s.length == n)).flatMap (fun s => alphabet.map (s ++ [·]))

/-- The RFC model's list of tags, in the Go parser's plain shape. -/
def modelPairs (ts : List ETag) : List (Strength × List Char) := ts.map (fun t => (t.strength, t.value))

/-- The RFC model's verdict on a single tag, in the Go parser's plain shape. -/
def modelSingle (cs : List Char) : Option (Strength × List Char) :=
  (ETag.parse cs).map (fun t => (t.strength, t.value))

/-- `ParseETag` disagrees with the RFC model. -/
def singleDisagrees (cs : List Char) : Bool := Go.parseETag cs != modelSingle cs

/-- A well-formed list value on which `ParseETagList` returns different tags. -/
def listDisagrees (cs : List Char) : Bool :=
  match Precondition.parse cs with
  | .tags ts => Go.parseETagList cs != modelPairs ts
  | _ => false

/-- Every input over `alphabet` up to length `n` where `ParseETag` disagrees with the RFC model. -/
def singleCounterexamples (n : Nat) : List (List Char) :=
  (stringsUpTo alphabet n).filter singleDisagrees

/-- Every well-formed list over `alphabet` up to length `n` where `ParseETagList` returns other tags
than the RFC model. -/
def listCounterexamples (n : Nat) : List (List Char) :=
  (stringsUpTo alphabet n).filter listDisagrees

/-! ## The RFC's own examples -/

/-- `ETag: "xyzzy"`, `ETag: W/"xyzzy"` and `ETag: ""` (RFC 7232 §2.3, RFC 9110 §8.8.3). -/
theorem rfc_etag_examples :
    ETag.parse "\"xyzzy\"".toList = some (ETag.mk .strong "xyzzy".toList) ∧
    ETag.parse "W/\"xyzzy\"".toList = some (ETag.mk .weak "xyzzy".toList) ∧
    ETag.parse "\"\"".toList = some (ETag.mk .strong []) := by decide

private def strongTag (value : String) : ETag := ETag.mk .strong value.toList

private def strongTags (values : List String) : List ETag := values.map strongTag

/-- `If-Match: "xyzzy"`, `If-Match: "xyzzy", "r2d2xxxx", "c3piozzzz"` and `If-Match: *`
(RFC 7232 §3.1, RFC 9110 §13.1.1): each is a well-formed value, and the condition holds for a
current entity-tag the value names. -/
theorem rfc_if_match_examples :
    Precondition.parse "\"xyzzy\"".toList = .tags (strongTags ["xyzzy"]) ∧
    Precondition.parse "\"xyzzy\", \"r2d2xxxx\", \"c3piozzzz\"".toList
      = .tags (strongTags ["xyzzy", "r2d2xxxx", "c3piozzzz"]) ∧
    Precondition.parse "*".toList = .any ∧
    ifMatchHolds (Precondition.parse "\"xyzzy\", \"r2d2xxxx\", \"c3piozzzz\"".toList)
        (some (strongTag "r2d2xxxx")) = true ∧
    ifMatchHolds .any (some (strongTag "r2d2xxxx")) = true := by decide

/-- The five `If-None-Match` examples of RFC 7232 §3.2 (RFC 9110 §13.1.2). Every one of them
falsifies the condition for a current `W/"xyzzy"`: weak comparison ignores the weakness indicator. -/
theorem rfc_if_none_match_examples :
    ifNoneMatchHolds (Precondition.parse "\"xyzzy\"".toList) (some (ETag.mk .weak "xyzzy".toList)) = false ∧
    ifNoneMatchHolds (Precondition.parse "W/\"xyzzy\"".toList) (some (ETag.mk .weak "xyzzy".toList)) = false ∧
    ifNoneMatchHolds (Precondition.parse "\"xyzzy\", \"r2d2xxxx\", \"c3piozzzz\"".toList)
        (some (ETag.mk .weak "xyzzy".toList)) = false ∧
    ifNoneMatchHolds (Precondition.parse "W/\"xyzzy\", W/\"r2d2xxxx\", W/\"c3piozzzz\"".toList)
        (some (ETag.mk .weak "xyzzy".toList)) = false ∧
    ifNoneMatchHolds .any (some (ETag.mk .weak "xyzzy".toList)) = false := by decide

/-- RFC 9110 §5.6.1.2 lists `"foo,bar"`, `"foo ,bar,"` and `"foo , ,bar,charlie"` as valid list
values. With entity-tags in place of the tokens they parse to the same tags, because a recipient
must parse and ignore empty list elements. -/
theorem rfc_recipient_list_examples :
    parseETagList "\"a\",\"b\"".toList = some (strongTags ["a", "b"]) ∧
    parseETagList "\"a\" ,\"b\",".toList = some (strongTags ["a", "b"]) ∧
    parseETagList "\"a\" , ,\"b\",\"c\"".toList = some (strongTags ["a", "b", "c"]) := by decide

/-! ## D2: the opaque-tag interior is not checked -/

/-- go-etag accepts a DQUOTE inside the opaque-tag; `etagc` excludes it. -/
theorem go_accepts_inner_dquote :
    Go.parseETag ['"', 'a', '"', 'b', '"'] = some (.strong, ['a', '"', 'b']) := by decide

theorem spec_rejects_inner_dquote : ETag.parse ['"', 'a', '"', 'b', '"'] = none := by decide

/-- go-etag accepts a SP inside the opaque-tag; `etagc` excludes it. -/
theorem go_accepts_space :
    Go.parseETag ['"', 'a', ' ', 'b', '"'] = some (.strong, ['a', ' ', 'b']) := by decide

theorem spec_rejects_space : ETag.parse ['"', 'a', ' ', 'b', '"'] = none := by decide

/-! ## D3: the empty entity-tag is rejected -/

/-- `""` is an entity-tag (RFC 7232 §2.3 lists `ETag: ""`); go-etag rejects it. -/
theorem spec_accepts_empty : ETag.parse ['"', '"'] = some (ETag.mk .strong []) := by decide

theorem go_rejects_empty : Go.parseETag ['"', '"'] = none := by decide

/-- In a list, the RFC model keeps the empty entity-tag and go-etag drops it. -/
theorem spec_keeps_empty_tag_in_list :
    parseETagList ['"', '"', ',', ' ', '"', 'a', '"'] = some [ETag.mk .strong [], ETag.mk .strong ['a']] := by
  decide

theorem go_drops_empty_tag_in_list :
    Go.parseETagList ['"', '"', ',', ' ', '"', 'a', '"'] = [(.strong, ['a'])] := by decide

/-! ## D4: a malformed list value is salvaged -/

/-- RFC 9110 §13.1.1 step 3: a value that is neither `*` nor a list of entity-tags never satisfies
If-Match. go-etag's `MatchesIfMatch` agrees. -/
theorem go_if_match_fails_closed : Go.matchesIfMatch ['"', 'a', '"', 'x'] (ETag.mk .strong ['a']) = false := by
  decide

theorem spec_if_match_fails_closed :
    ifMatchHolds (Precondition.parse ['"', 'a', '"', 'x']) (some (ETag.mk .strong ['a'])) = false := by decide

/-- RFC 9110 §13.1.2 step 3 says the If-None-Match condition is true for such a value, so the
method is performed. go-etag's lenient `MatchesIfNoneMatch` still reports a match instead. -/
theorem go_if_none_match_salvages :
    Go.matchesIfNoneMatch ['"', 'a', '"', 'x'] (ETag.mk .strong ['a']) = true := by decide

theorem spec_if_none_match_malformed_is_served :
    ifNoneMatchHolds (Precondition.parse ['"', 'a', '"', 'x']) (some (ETag.mk .strong ['a'])) = true := by
  decide

theorem spec_rejects_junk_element : parseETagList ['"', 'a', '"', 'x', ',', ' ', '"', 'b', '"'] = none := by
  decide

/-- Junk costs only its own element: the tags around it are kept. -/
theorem go_keeps_tags_around_junk :
    Go.parseETagList ['"', 'a', '"', 'x', ',', ' ', '"', 'b', '"'] = [(.strong, ['a']), (.strong, ['b'])] := by
  decide

/-- Without the separating comma the RFC model sees one malformed value; go-etag keeps the first tag
and ignores the second. -/
theorem go_keeps_tag_before_missing_comma :
    Go.parseETagList ['"', 'a', '"', ' ', '"', 'b', '"'] = [(.strong, ['a'])] := by decide

/-- An element whose closing DQUOTE is missing yields nothing and costs nothing else. -/
theorem go_drops_unterminated_element :
    Go.parseETagList ['"', 'a', '"', ',', ' ', '"', 'b'] = [(.strong, ['a'])] := by decide

/-! ## D5: more than OWS is trimmed -/

/-- A vertical tab is not OWS (`OWS = *( SP / HTAB )`); `strings.TrimSpace` strips it anyway. -/
theorem go_trims_vtab : Go.parseETag ['\x0b', '"', 'a', '"', '\x0b'] = some (.strong, ['a']) := by decide

theorem spec_rejects_vtab : ETag.parse ['\x0b', '"', 'a', '"', '\x0b'] = none := by decide

/-! ## A backslash is data -/

/-- RFC 7232 Appendix A: "The ETag header field ABNF has been changed to not use quoted-string,
thus avoiding escaping issues." A backslash is an `etagc`, and the DQUOTE after it closes the tag.
Before 2026-12-12 the Go splitter honoured the backslash as an escape: this list collapsed into one
bogus tag, and `MatchesIfNoneMatch` answered "no match" for both of its real tags. -/
theorem backslash_list_agrees :
    Go.parseETagList ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"'] = [(.strong, ['a', '\\']), (.strong, ['b'])] ∧
    parseETagList ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"']
      = some [ETag.mk .strong ['a', '\\'], ETag.mk .strong ['b']] := by decide

/-- A backslash anywhere else in the opaque-tag is ordinary data too. -/
theorem backslash_inside_tag_agrees :
    Go.parseETagList ['"', 'a', '\\', '"', 'b', '"', ',', ' ', '"', 'c', '"'] =
        [(.strong, ['a', '\\']), (.strong, ['c'])] ∧
    Go.parseETagList ['W', '/', '"', 'a', '\\', 'b', '"'] = [(.weak, ['a', '\\', 'b'])] := by decide

/-- `MatchesIfNoneMatch` therefore reports both tags of such a list now. -/
theorem backslash_list_matches :
    Go.matchesIfNoneMatch ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"'] (ETag.mk .strong ['a', '\\']) = true ∧
    Go.matchesIfNoneMatch ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"'] (ETag.mk .strong ['b']) = true := by
  decide

/-! ## Bounded search

`singleCounterexamples` and `listCounterexamples` are how the deviations above were found before
they were proved. They are a search tool, not a proof, and they are not evaluated on a build: a
`#eval` of them prints pages of strings every time this module compiles. To look for a new
disagreement after a change to the Go model, evaluate on demand and delete the command again:

    #eval (singleCounterexamples 4).map String.ofList
    #eval (listCounterexamples 5).map String.ofList

A single tag disagrees only through D2, D3 and D5 (`ETagSpec.Conformance.parseETag_iff`), and a
well-formed list only through D3 (`ETagSpec.Conformance.parseETagList_of_parseETagList`). -/

end ETagSpec.Differential
