import ETagSpec.EntityTag

/-!
# Transcription of go-etag's parser (v0.6.2, `entitytag/entity_tag.go`)

Not a specification: a line-by-line port of the shipped Go logic into Lean, so that its agreement
with the RFC model can be checked. ASCII only, as the bounded universe is.
-/

namespace ETagSpec.Go

/-- `strings.TrimSpace`, restricted to ASCII whitespace. -/
def asciiTrim (cs : List Char) : List Char :=
  let isSpace (c : Char) : Bool :=
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 0x0b || c.toNat == 0x0c
  ((cs.dropWhile isSpace).reverse.dropWhile isSpace).reverse

/-- `ParseETag`: `TrimSpace`, optional `W/` prefix, first and last byte DQUOTE, non-empty interior.
No `etagc` check on the interior. -/
def parseETag (input : List Char) : Option (ETagSpec.Strength × List Char) :=
  let cs := asciiTrim input
  if cs.take 2 == ['W', '/'] then
    let rest := cs.drop 2
    if quoted rest then some (ETagSpec.Strength.weak, interior rest) else none
  else if quoted cs then some (ETagSpec.Strength.strong, interior cs) else none
where
  /-- `len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' && s[1:len(s)-1] != ""`. -/
  quoted (cs : List Char) : Bool :=
    match cs with
    | [] => false
    | '"' :: _ => cs.getLast? == some '"' && !(interior cs).isEmpty
    | _ => false
  /-- `s[1 : len(s)-1]`. -/
  interior (cs : List Char) : List Char := (cs.drop 1).dropLast

/-- `splitRawETags`: comma split with a DQUOTE toggle that honours backslash escapes. -/
def splitRawETags (input : List Char) : List (List Char) := go input [] [] false false
where
  go : List Char → List Char → List (List Char) → Bool → Bool → List (List Char)
    | [], current, acc, _, _ =>
        let tag := asciiTrim current.reverse
        if tag.isEmpty then acc.reverse else (tag :: acc).reverse
    | c :: rest, current, acc, inQuotes, escaped =>
        if escaped then
          go rest (c :: current) acc inQuotes false
        else if c == '\\' && inQuotes then
          go rest (c :: current) acc inQuotes true
        else
          let inQuotes' := if c == '"' then !inQuotes else inQuotes
          if c == ',' && !inQuotes' then
            let tag := asciiTrim current.reverse
            go rest [] (if tag.isEmpty then acc else tag :: acc) inQuotes' false
          else
            go rest (c :: current) acc inQuotes' false

/-- `ParseETagList`: split, then keep every element that `ParseETag` accepts. -/
def parseETagList (input : List Char) : List (ETagSpec.Strength × List Char) :=
  (splitRawETags input).filterMap parseETag

end ETagSpec.Go
