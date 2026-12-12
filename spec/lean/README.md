# spec/lean: the machine-checked reference for the entity-tag parser

A Lean 4 package. No Go code imports it, it has no dependencies, and it uses
no Mathlib. It exists to establish, with proof, what the `entitytag` parser
does relative to RFC 7232 and RFC 9110 §13.1. The human account, including the
four documented deviations, is [`docs/rfc7232-conformance.md`](../docs/rfc7232-conformance.md).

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
