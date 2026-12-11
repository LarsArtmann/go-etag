import ETagSpec.EntityTag
import ETagSpec.GoModel

/-!
# Differential check: go-etag's parser against the RFC model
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

def singleCounterexamples (n : Nat) : List (List Char) :=
  (stringsUpTo alphabet n).filter singleDisagrees

def listCounterexamples (n : Nat) : List (List Char) :=
  (stringsUpTo alphabet n).filter listDisagrees

/-! ## Counterexamples, machine-checked -/

/-- go-etag accepts a DQUOTE inside the opaque-tag; `etagc` excludes it. -/
theorem go_accepts_inner_dquote :
    Go.parseETag ['"', 'a', '"', 'b', '"'] = some (.strong, ['a', '"', 'b']) := by decide

theorem spec_rejects_inner_dquote : ETag.parse ['"', 'a', '"', 'b', '"'] = none := by decide

/-- go-etag accepts a SP inside the opaque-tag; `etagc` excludes it. -/
theorem go_accepts_space :
    Go.parseETag ['"', 'a', ' ', 'b', '"'] = some (.strong, ['a', ' ', 'b']) := by decide

theorem spec_rejects_space : ETag.parse ['"', 'a', ' ', 'b', '"'] = none := by decide

/-- `""` is an entity-tag (RFC 7232 §2.3 lists `ETag: ""`); go-etag rejects it. -/
theorem spec_accepts_empty : ETag.parse ['"', '"'] = some (ETag.mk .strong []) := by decide

theorem go_rejects_empty : Go.parseETag ['"', '"'] = none := by decide

/-- A well-formed two-element list whose first tag contains a backslash, a legal `etagc`: go-etag's
splitter honours the backslash as an escape and collapses the list into one bogus tag. -/
theorem go_collapses_backslash_list :
    Go.parseETagList ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"']
      = [(.strong, ['a', '\\', '"', ',', ' ', '"', 'b'])] := by decide

theorem spec_parses_backslash_list :
    parseETagList ['"', 'a', '\\', '"', ',', ' ', '"', 'b', '"']
      = some [ETag.mk .strong ['a', '\\'], ETag.mk .strong ['b']] := by decide

#eval (singleCounterexamples 1).map String.ofList
#eval (singleCounterexamples 2).map String.ofList
#eval (singleCounterexamples 3).map String.ofList
#eval ((singleCounterexamples 4).length, (singleCounterexamples 5).length)
#eval (listCounterexamples 4).map String.ofList
#eval (listCounterexamples 5).map String.ofList

end ETagSpec.Differential
