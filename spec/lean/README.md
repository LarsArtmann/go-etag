# spec/lean: the machine-checked reference for the entity-tag parser

A Lean 4 package. No Go code imports it, it has no dependencies, and it uses
no Mathlib. It exists to establish, with proof, what the `entitytag` parser
does relative to RFC 7232 and RFC 9110 §13.1. The human account, including the
four documented deviations, is [`docs/rfc7232-conformance.md`](../../docs/rfc7232-conformance.md).

## Layout

| File                         | Holds                                                                                                    |
| ---------------------------- | -------------------------------------------------------------------------------------------------------- |
| `ETagSpec/EntityTag.lean`    | The RFC model: the §2.3 grammar, the §5.6.1.2 list rule, the §13.1.1 and §13.1.2 evaluation. Executable. |
| `ETagSpec/GoModel.lean`      | A line-by-line transcription of `entitytag/entity_tag.go` and `entitytag/precondition.go`.               |
| `ETagSpec/Conformance.lean`  | Theorems relating the two.                                                                               |
| `ETagSpec/Differential.lean` | Closed facts checked by `decide`: the RFC's examples and one witness per deviation.                      |
| `ETagSpec/Corpus.lean`       | The corpus generator.                                                                                    |
| `Audit.lean`                 | The axiom audit.                                                                                         |
| `corpus/entitytag.tsv`       | 10,489 inputs with both models' verdicts. Replay it with the Go tests in `entitytag/`.                   |
| `lean-toolchain`             | The exact Lean version the proofs were checked with.                                                     |

## Commands

Run from the repository root:

```bash
scripts/check-lean-oracle.sh
```

It builds the spec, runs the axiom audit, regenerates the corpus and demands
it be identical to the committed one, then replays the corpus against the real
Go parser. It needs the toolchain from `lean-toolchain`; with no `lake` on
`PATH` it provides one with `nix shell nixpkgs#lean4`. The single steps, run
from this directory:

```bash
lake build
lake env lean --run Audit.lean
CORPUS_OUT=corpus/entitytag.tsv lake env lean --run ETagSpec/Corpus.lean
```

A passing run proves little unless the check can also fail. After editing
`check-lean-oracle.sh`, run

```bash
scripts/test-check-lean-oracle.sh
```

It clones the committed HEAD into a throwaway directory, plants eight faults
one at a time (a `sorry`, a stale corpus, a lenient `MatchesIfMatch`, a
renamed and a skipping conformance test, an empty corpus, a wrong toolchain
pin, a `PATH` without `lake` and `nix`) and demands the gate's own failure
for each. The untouched clone has to pass first, and a fault that changes
nothing fails the run. At the end the clone must equal HEAD again, and the
gate must have left no temporary file behind.

## Rules

- Change the Go parser and `ETagSpec/GoModel.lean` together, then regenerate
  the corpus and update the pinned counts in
  `entitytag/conformance_profile_test.go`. The check stays red until all three
  agree.
- No `sorry`, and no `axiom` command. `lake build` only warns about a `sorry`;
  `Audit.lean` is what fails on one.
- Programs run through the interpreter (`lake env lean --run`). Executables
  that import `Lean` do not link with nixpkgs `lean4` 4.35.0.
- The toolchain pin is deliberate. A newer Lean fails the check until the pin
  is moved on purpose and everything passes again under the new version.

## Lessons for the next proof

Each of these cost a debugging cycle:

- `import` comes before a module doc `/-! … -/`.
- `axiom` is a keyword: never use it as a binder name.
- `++` is left-associative and `::` binds tighter:
  `'"' :: v ++ ['"']` is `('" :: v) ++ ['"']`, and
  `a ++ b ++ c :: rest` is `(a ++ b) ++ (c :: rest)`. Parenthesize to match a
  lemma's left-hand side before `rw`.
- `rw [h]` rewrites only the occurrences that match the first instantiation.
- `simp only [ih]` loops when the lemma's right-hand side contains its own
  left-hand side pattern. State the step through a helper that `simp` does not
  unfold (`emitted` in `ETagSpec/Conformance.lean`).
- `simp only` does not reduce `if`. `split` splits one `if`; nested ones need
  `(try split)`. A `simp` that makes no progress is an error, so write
  `(try simp only […])`.
- `cases h : e` generalizes the goal only, not the other hypotheses.
- `List.singleton_reverse` does not exist.
- Keep proofs out of program types. A `Subtype` accumulator or a proof-carrying
  result type made `rw` and `simp` refuse to unfold; plain data plus separate
  theorems compiled in two cycles.
- For a meta program, as in `Audit.lean`: `System.FilePath.readDir` returns an
  `Array IO.FS.DirEntry`; there is no `Environment.getModuleNameFor?`, so use
  `getModuleIdxFor?` and `env.header.moduleNames`; the runner is
  `Lean.Core.CoreM.toIO'`; `collectAxioms` has no prime.
- Audit axioms by asking the environment, as `Audit.lean` does. A hand-kept
  list of theorem names cannot see a theorem added after it.
