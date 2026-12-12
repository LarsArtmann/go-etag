import ETagSpec.EntityTag
import ETagSpec.GoModel
import ETagSpec.Differential

/-!
# Conformance corpus generator

Writes the conformance corpus that `entitytag/conformance_replay_test.go` replays: one tab-separated row
per input, carrying the RFC model's verdicts and the transcribed Go parser's verdicts for that same
input. The Go test must reproduce the Go-model columns exactly, which shows the transcription is
faithful to the real Go code on these inputs; where the two models disagree, the RFC columns
classify the deviation.

Run it through the interpreter (`scripts/check-lean-oracle.sh` does):

    CORPUS_OUT=spec/lean/corpus/entitytag.tsv lake env lean --run ETagSpec/Corpus.lean

| Column  | Meaning                                                                              |
| ------- | ------------------------------------------------------------------------------------ |
| kind    | `E` exhaustive, `L` structured list, `T` targeted (informational)                    |
| input   | the input, hex-encoded (one byte per two digits)                                     |
| spec1   | RFC verdict on a single tag: `-`, `s:<hex>` or `w:<hex>`                             |
| go1     | the transcribed `ParseETag`                                                          |
| specF   | RFC verdict on a precondition field value: `*`, `!` (malformed), `0`, or joined tags |
| goF     | the transcribed `ParseETagList`                                                      |
| specSem | four RFC match verdicts (`encodeSem`)                                                |
| goSem   | four verdicts of the transcribed `MatchesIfNoneMatch` (lenient) and `MatchesIfMatch`  |

Environment: `CORPUS_OUT` (required) is the output path; `CORPUS_MAX_LEN` (default 4) bounds the
exhaustive universe.
-/

namespace ETagSpec.Corpus

/-- The symbols that guard a grammar decision, plus HTAB for OWS. -/
def alphabet : List Char := Differential.alphabet ++ ['\t']

/-- Lowercase hex, one byte per two digits. -/
def hex : List Char → String
  | [] => ""
  | c :: cs =>
      (Nat.digitChar (c.toNat / 16)).toString ++ (Nat.digitChar (c.toNat % 16)).toString ++ hex cs

/-- `s:<hex>` for a strong tag, `w:<hex>` for a weak one. -/
def encodeTag (t : ETag) : String :=
  (match t.strength with | .strong => "s" | .weak => "w") ++ ":" ++ hex t.value

/-- `-` when the parser rejects. -/
def encodeSingle : Option ETag → String
  | none => "-"
  | some t => encodeTag t

/-- `0` for an empty list, else the comma-joined tags. -/
def encodeTags (ts : List ETag) : String :=
  if ts.isEmpty then "0" else String.intercalate "," (ts.map encodeTag)

def encodeField : Precondition → String
  | .any => "*"
  | .malformed => "!"
  | .tags ts => encodeTags ts

/-- RFC 9110 §5.5: a field value is evaluated without leading and trailing OWS. -/
def specSingle (cs : List Char) : Option ETag := ETag.parse (trimOws cs)

def specField (cs : List Char) : Precondition := Precondition.parse (trimOws cs)

def goSingle (cs : List Char) : Option ETag := (Go.parseETag cs).map (fun (s, v) => ETag.mk s v)

def goList (cs : List Char) : List ETag := (Go.parseETagList cs).map (fun (s, v) => ETag.mk s v)

/-- The current entity-tags the matchers are evaluated against. -/
def currentStrong : ETag := ⟨.strong, ['a']⟩

def currentWeak : ETag := ⟨.weak, ['a']⟩

/-- Four verdicts: If-None-Match with the strong then the weak current, then If-Match with both. -/
def encodeSem (noneMatch : ETag → Bool) (matchIf : ETag → Bool) : String :=
  let bit (b : Bool) := if b then "1" else "0"
  bit (noneMatch currentStrong) ++ bit (noneMatch currentWeak) ++
    bit (matchIf currentStrong) ++ bit (matchIf currentWeak)

/-- RFC 9110 §13.1.2: a listed tag that weakly matches the current one falsifies the condition. -/
def specNoneMatch (field : Precondition) (current : ETag) : Bool := !ifNoneMatchHolds field (some current)

def specMatch (field : Precondition) (current : ETag) : Bool := ifMatchHolds field (some current)

/-- The transcribed `MatchesIfNoneMatch`: lenient, so it may deviate from the RFC on a malformed
value (D4). -/
def goNoneMatch (cs : List Char) (current : ETag) : Bool := Go.matchesIfNoneMatch cs current

/-- The transcribed `MatchesIfMatch`: strict, so it must agree with the RFC on every row. -/
def goMatch (cs : List Char) (current : ETag) : Bool := Go.matchesIfMatch cs current

def row (kind : Char) (cs : List Char) : String :=
  let field := specField cs
  kind.toString ++ "\t" ++ hex cs ++ "\t" ++ encodeSingle (specSingle cs) ++ "\t" ++
    encodeSingle (goSingle cs) ++ "\t" ++ encodeField field ++ "\t" ++ encodeTags (goList cs) ++
    "\t" ++ encodeSem (specNoneMatch field) (specMatch field) ++
    "\t" ++ encodeSem (goNoneMatch cs) (goMatch cs)

/-- Element shapes for the structured list universe: RFC-valid, lenient-only, and junk. -/
def listElements : List (List Char) :=
  [ ['"', '"'], ['"', 'a', '"'], ['"', 'a', '\\', '"'], ['W', '/', '"', 'a', '"'],
    ['"', 'a', ' ', 'b', '"'], ['"', 'a', '"', 'b', '"'], ['a'], ['W', '/', 'a'] ]

/-- Three-element lists draw from this smaller element set. -/
def coreElements : List (List Char) :=
  [ ['"', '"'], ['"', 'a', '"'], ['"', 'a', '\\', '"'], ['W', '/', '"', 'a', '"'], ['"', 'a', ' ', 'b', '"'] ]

/-- Separators: a comma with OWS and empty elements around it. -/
def listSeparators : List (List Char) :=
  [ [','], [',', ' '], [' ', ','], [' ', ',', ' '], [',', ','], [',', '\t', ',', ' '] ]

/-- Three-element lists draw from this smaller separator set. -/
def coreSeparators : List (List Char) := [[','], [',', ' '], [',', ',']]

/-- Every sequence of length `n` over `xs`, with repetition. -/
def sequences (xs : List α) : Nat → List (List α)
  | 0 => [[]]
  | n + 1 => (sequences xs n).flatMap (fun s => xs.map (fun x => s ++ [x]))

/-- `e₀ s₀ e₁ s₁ … eₙ`; a missing separator ends the value. -/
def interleave (es ss : List (List Char)) : List Char :=
  match es, ss with
  | [], _ => []
  | [e], _ => e
  | e :: es', s :: ss' => e ++ s ++ interleave es' ss'
  | _ :: _, [] => []

/-- Every list of `n` elements over `elements`, joined by every separator sequence over `seps`. -/
def structured (elements : List (List Char)) (seps : List (List Char)) (n : Nat) : List (List Char) :=
  (sequences elements n).flatMap (fun es => (sequences seps (n - 1)).map (fun ss => interleave es ss))

/-- Leading and trailing OWS, as RFC 9110 §5.5 strips it before evaluation. -/
def wrappers : List (List Char → List Char) :=
  [ id, fun s => [' '] ++ s, fun s => s ++ ['\t'], fun s => [' ', '\t'] ++ s ++ [' ', ' '] ]

/-- One- to three-element lists, and two-element lists wrapped in OWS. -/
def structuredInputs : List (List Char) :=
  listElements ++ structured listElements listSeparators 2
    ++ (structured listElements listSeparators 2).flatMap (fun s => wrappers.map (fun w => w s))
    ++ structured coreElements coreSeparators 3

/-- obs-text is `etagc`: bytes beyond ASCII are legal inside an opaque-tag. -/
def obsText : List (List Char) :=
  [ ['"', Char.ofNat 0x80, Char.ofNat 0xff, '"'], ['W', '/', '"', 'a', Char.ofNat 0xc3, Char.ofNat 0xa9, '"'] ]

/-- RFC 7232 §2.3, §3.1 and §3.2 examples, the deviations' witnesses, and the salvage shapes a
bounded universe never reaches. -/
def targeted : List (List Char) :=
  ([ "\"xyzzy\"", "W/\"xyzzy\"", "\"xyzzy\", \"r2d2xxxx\", \"c3piozzzz\"", "*",
    "W/\"xyzzy\", W/\"r2d2xxxx\", W/\"c3piozzzz\"" ] : List String).map String.toList
    ++ ([ "\"a\"b\"", "\"a b\"", "\"a\tb\"", "\"x\" , \"y\"", "\"\"", "W/\"\"", "w/\"a\"", "W/\"a\"", "\"a\"",
    "\"\",,,", " ", ",", "  \t ", "* , \"a\"", "*\"a\"", "\"a\", *" ] : List String).map String.toList
    ++ ([ "\"a\\\", \"b\"", "\"a\\\"b\", \"c\"", "\"a\\\"", "\"a,b\", W/\"c\", \"d\"", "\"\\\"" ] : List String).map
      String.toList
    ++ ([ "\"a\"x, \"b\"", "\"a\" \"b\"", "\"a\", \"b\"x", "\"a\", \"b\"\"", "\"a\", x\"y\", \"b\"",
    "\"a\", \"b", "W/\"a\"x, \"b\"", "W/\"a\", W/\"b\", \"c\"", ",\"a\",", " \"a\" , \"b\" " ] : List String).map
      String.toList
    ++ ([ "\"a\"", "W/\"a\"", "W/\"a\", \"a\"", "\"a\", ", "\"a\" , ", "\"a\" , , \"b\"",
    "W/\"a\\\"", "W/\"a\\\"b\", \"c\"", "W /\"a\", \"b\"", "W\"a\", \"b\"", "x\"a\", \"b\"", "*\"a\", \"b\"",
    "\"a\"b\", \"c\"", "\"a\\\", \"b" ] : List String).map String.toList
    ++ [ [Char.ofNat 0x0b, '"', 'a', '"', Char.ofNat 0x0b], [Char.ofNat 0x0c, '"', 'a', '"'],
      ['\n', '"', 'a', '"'] ]
    ++ obsText

/-- One provenance line, then the column names. Lines starting with `#` are not data. -/
def header : String :=
  "# Conformance corpus for entitytag: RFC-model and Go-parser-model verdicts per input (spec/lean).\n" ++
    "# kind\tinput\tspec1\tgo1\tspecF\tgoF\tspecSem\tgoSem"

def main : IO UInt32 := do
  let out ← IO.getEnv "CORPUS_OUT"
  match out with
  | none =>
    IO.eprintln "usage: CORPUS_OUT=<path> [CORPUS_MAX_LEN=<n>] lake env lean --run ETagSpec/Corpus.lean"
    return 1
  | some out =>
    let bound := (← IO.getEnv "CORPUS_MAX_LEN").getD "4" |>.toNat!
    let exhaustive := Differential.stringsUpTo alphabet bound
    let rows :=
      exhaustive.map (row 'E') ++ structuredInputs.map (row 'L') ++ targeted.map (row 'T')
    IO.FS.withFile out .write (fun h => h.putStr (header ++ "\n" ++ String.intercalate "\n" rows ++ "\n"))
    IO.println
      (s!"rows={rows.length} exhaustive={exhaustive.length} structured={structuredInputs.length}" ++
        s!" targeted={targeted.length} bound={bound}")
    return 0

end ETagSpec.Corpus

/-- Entry point for `lake env lean --run ETagSpec/Corpus.lean`, which needs a root `main`. The
interpreter route is used because executables that import `Lean` do not link with nixpkgs lean4
4.35.0 (`-lLeanExport` lands after the archive groups). -/
def main : IO UInt32 := ETagSpec.Corpus.main
