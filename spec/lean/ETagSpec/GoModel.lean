import ETagSpec.EntityTag

/-!
# Transcription of go-etag's parser (`entitytag/entity_tag.go`, `entitytag/precondition.go`)

Not a specification: a line-by-line port of the shipped Go logic into Lean, so that its agreement
with the RFC model can be checked (`ETagSpec.Conformance`) and replayed against the real Go code
(`ETagSpec.Corpus`). ASCII only, as the bounded universe is. Every definition names the Go function
it transcribes in its doc comment.

Three Go entry points are modelled:

* `ParseETag`: a lenient single-tag parse (the interior is not checked against `etagc`).
* `ParseETagList` and `MatchesIfNoneMatch`: a lenient list read. Every element shaped like an
  entity-tag is collected; junk is skipped.
* `MatchesIfMatch`: a strict field parse. Anything that is not `*` or a list of entity-tags fails.
-/

namespace ETagSpec.Go

/-! ## Single tag -/

/-- `isASCIISpace`: the ASCII whitespace `strings.TrimSpace` strips. -/
def isWs (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 0x0b || c.toNat == 0x0c

/-- `strings.TrimSpace`, restricted to ASCII whitespace. -/
def asciiTrim (cs : List Char) : List Char :=
  ((cs.dropWhile isWs).reverse.dropWhile isWs).reverse

/-- `s[1 : len(s)-1]`. -/
def interior (cs : List Char) : List Char := (cs.drop 1).dropLast

/-- `len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' && s[1:len(s)-1] != ""`. -/
def quoted (cs : List Char) : Bool :=
  match cs with
  | [] => false
  | first :: _ =>
      if first = '"' then cs.getLast? == some '"' && !(interior cs).isEmpty else false

/-- `ParseETag`: `TrimSpace`, optional `W/` prefix, first and last byte DQUOTE, non-empty interior.
No `etagc` check on the interior. -/
def parseETag (input : List Char) : Option (ETagSpec.Strength × List Char) :=
  if (asciiTrim input).take 2 == ['W', '/'] then
    if quoted ((asciiTrim input).drop 2) then
      some (ETagSpec.Strength.weak, interior ((asciiTrim input).drop 2))
    else none
  else if quoted (asciiTrim input) then some (ETagSpec.Strength.strong, interior (asciiTrim input)) else none

/-! ## Lenient list: the element scanner -/

/-- `scannerState` of `extractRawETags`. -/
inductive Scan where
  /-- `scannerExpectingElement`: at the start of the value, after whitespace, after a comma. -/
  | expecting
  /-- `scannerAfterWeakIndicator`: saw the `W` of a weakness indicator. -/
  | afterWeakIndicator
  /-- `scannerAfterWeakPrefix`: saw `W/`, waiting for the opening DQUOTE. -/
  | afterWeakPrefix
  /-- `scannerInsideTag`: collecting the element's text since its opening DQUOTE. -/
  | inside
  /-- `scannerOutsideTag`: junk until the next comma. -/
  | outside

/--
`extractRawETags`, one step per character: a structural recursion on the input. `cur` is the text
of the current element so far, reversed (Go's `list[start:i]`); `acc` holds the emitted elements,
reversed. The Go loop advances `i` by one per step and never rewrites it, so the two agree.
-/
def scan : Scan → List Char → List Char → List (List Char) → List (List Char)
  | _, [], _, acc => acc.reverse
  | .expecting, c :: rest, _, acc =>
      if isWs c || c == ',' then scan .expecting rest [] acc
      else if c == '"' then scan .inside rest [c] acc
      else if c == 'W' then scan .afterWeakIndicator rest [c] acc
      else scan .outside rest [] acc
  | .afterWeakIndicator, c :: rest, cur, acc =>
      if c == '/' then scan .afterWeakPrefix rest (c :: cur) acc
      else if c == ',' then scan .expecting rest [] acc
      else scan .outside rest [] acc
  | .afterWeakPrefix, c :: rest, cur, acc =>
      if c == '"' then scan .inside rest (c :: cur) acc
      else if c == ',' then scan .expecting rest [] acc
      else scan .outside rest [] acc
  | .inside, c :: rest, cur, acc =>
      if c == '"' then scan .outside rest [] ((c :: cur).reverse :: acc)
      else scan .inside rest (c :: cur) acc
  | .outside, c :: rest, _, acc =>
      if c == ',' then scan .expecting rest [] acc else scan .outside rest [] acc

/-- `extractRawETags`: the raw text of every element shaped like an entity-tag, in order. -/
def extractRawETags (input : List Char) : List (List Char) := scan .expecting input [] []

/-- `ParseETagList`: scan, then keep every element that `ParseETag` accepts. -/
def parseETagList (input : List Char) : List (ETagSpec.Strength × List Char) :=
  (extractRawETags input).filterMap parseETag

/-- `MatchesIfNoneMatch`: the wildcard, else any listed tag under weak comparison. -/
def matchesIfNoneMatch (input : List Char) (current : ETag) : Bool :=
  asciiTrim input == ['*'] || (parseETagList input).any (fun tag => current.weakEq ⟨tag.1, tag.2⟩)

/-! ## Strict field: `MatchesIfMatch` -/

/-- The entity-tags Go can represent: the RFC also allows the empty opaque-tag `""`, but the zero
`ETag` means "no tag" there. -/
def nonEmpty (ts : List ETag) : List ETag := ts.filter fun t => !t.value.isEmpty

/-- `appendNonEmpty`. -/
def keepNonEmpty (t : ETag) (ts : List ETag) : List ETag := if t.value.isEmpty then ts else t :: ts

@[simp] theorem nonEmpty_cons (t : ETag) (ts : List ETag) :
    nonEmpty (t :: ts) = keepNonEmpty t (nonEmpty ts) := by
  unfold nonEmpty keepNonEmpty
  cases h : t.value.isEmpty <;> simp [h]

/--
The loop of `parsePrecondition` after the first element: `*( OWS "," OWS [ entity-tag ] )`. It has
the shape of the RFC model's `parseETagListTail`, but drops empty tags.
-/
def fieldTail : Nat → List Char → Option (List ETag)
  | _, [] => some []
  | 0, _ => none
  | fuel + 1, rest =>
      match rest.dropWhile isOws with
      | [] => some []
      | separator :: after =>
          if separator = ',' then
            match ETag.parsePrefix (after.dropWhile isOws) with
            | some (t, rest') => (fieldTail fuel rest').map (keepNonEmpty t)
            | none => fieldTail fuel after
          else none

/-- The step of `fieldTail` on any remainder. Lean's own equations for the function split the
remainder into `[]` and `a :: as`; this form is the one proofs outside this file can use. -/
theorem fieldTail_succ (fuel : Nat) (rest : List Char) :
    fieldTail (fuel + 1) rest =
      match rest.dropWhile isOws with
      | [] => some []
      | separator :: after =>
          if separator = ',' then
            match ETag.parsePrefix (after.dropWhile isOws) with
            | some (t, rest') => (fieldTail fuel rest').map (keepNonEmpty t)
            | none => fieldTail fuel after
          else none := by
  cases rest <;> simp [fieldTail]

/-- The list branch of `parsePrecondition`: the first element, then the tail. -/
def goList (input : List Char) : Option (List ETag) :=
  match ETag.parsePrefix (input.dropWhile isOws) with
  | some (t, rest) => (fieldTail rest.length rest).map (keepNonEmpty t)
  | none => fieldTail input.length (input.dropWhile isOws)

/-- `parsePrecondition`: `*`, or a list of entity-tags; `none` for every other value. `true` is the
wildcard. -/
def parseField (input : List Char) : Option (Bool × List ETag) :=
  if trimOws input == ['*'] then some (true, [])
  else (goList input).map (fun ts => (false, ts))

/-- `MatchesIfMatch`: the wildcard, else a listed tag under strong comparison; a malformed value
never matches. -/
def matchesIfMatch (input : List Char) (current : ETag) : Bool :=
  match parseField input with
  | some (true, _) => true
  | some (false, ts) => ts.any current.strongEq
  | none => false

end ETagSpec.Go
