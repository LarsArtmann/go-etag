import Lake

open Lake DSL

package «etag-spec» where

/-!
The executable RFC model of the entity-tag grammar (`ETagSpec.EntityTag`), transcriptions of the
Go parser (`ETagSpec.GoModel`), the proofs about them (`ETagSpec.Conformance`,
`ETagSpec.Differential`) and the conformance corpus generator (`ETagSpec.Corpus`).

Nothing here links into the Go code. `scripts/check-lean-oracle.sh` builds this library, audits
its axioms, regenerates the corpus and replays it against the Go parser. The corpus generator runs
through the interpreter (`lake env lean --run ETagSpec/Corpus.lean`): a `lean_exe` does not link
with the nixpkgs Lean toolchain (`-lLeanExport` lands after the archive groups).
-/
@[default_target]
lean_lib «ETagSpec» where
  roots := #[`ETagSpec.EntityTag, `ETagSpec.GoModel, `ETagSpec.Differential, `ETagSpec.Conformance,
    `ETagSpec.Corpus]
