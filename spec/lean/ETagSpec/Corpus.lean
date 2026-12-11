/-!
# Conformance corpus generator

Emits one TSV row per universe string: the hex-encoded input, the RFC model's single-tag verdict,
and its precondition-field verdict. The Go conformance test replays every row against the shipped
parser.
-/

import ETagSpec.EntityTag
import ETagSpec.Differential

namespace ETagSpec.Corpus

def hex : List Char → String
  | [] => ""
  | c :: cs =>
      (Nat.digitChar (c.toNat / 16)).toString ++ (Nat.digitChar (c.toNat % 16)).toString ++ hex cs

def encodeTag (t : ETag) : String :=
  (match t.strength with | .strong => "s" | .weak => "w") ++ ":" ++ hex t.value

def encodeSingle : Option ETag → String
  | none => "-"
  | some t => encodeTag t

def encodeField : Precondition → String
  | .any => "*"
  | .malformed => "!"
  | .tags [] => "0"
  | .tags (t :: ts) => String.intercalate "," (encodeTag t :: ts.map encodeTag)

def row (cs : List Char) : String :=
  hex cs ++ "\t" ++ encodeSingle (ETag.parse cs) ++ "\t" ++ encodeField (Precondition.parse cs) ++ "\n"

def main : IO UInt32 := do
  let bound := (← IO.Process.getEnv "CORPUS_MAX_LEN").getD "4" |>.toNat!
  let rows := Differential.stringsUpTo Differential.alphabet bound
  let out := rows.foldl (fun acc cs => acc ++ row cs) ""
  IO.FS.withFile "corpus.tsv" .write (fun h => h.putStr out)
  IO.println s!"rows={rows.length} bound={bound}"
  return 0

end ETagSpec.Corpus
