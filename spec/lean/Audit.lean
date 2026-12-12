import Lean

/-!
# Axiom audit

`scripts/check-lean-oracle.sh` runs this file from `spec/lean` (`lake env lean --run Audit.lean`)
after `lake build` and fails unless it exits `0`. A `sorry` in any declaration of the spec library
leaves `sorryAx` behind, and `lake build` only warns about it. This program asks the kernel
environment which axioms every constant of the library rests on, so no list of declarations or
modules has to be kept in step with the sources: it imports every module `lake build` compiled into
the library's output directory and audits every constant whose module sits in the `ETagSpec`
namespace.

The only accepted axioms are Lean's own three: `propext`, `Classical.choice` and `Quot.sound`.
Anything else, `sorryAx` or an `axiom` command, fails the audit. Nothing here needs Mathlib.
-/

open Lean

/-- The Lean namespace every module of the spec library lives in, which is also the name of its
source directory. -/
def specNamespace : Name := `ETagSpec

/-- The axioms every Lean proof may rest on. -/
def acceptedAxioms : List Name := [`propext, `Classical.choice, `Quot.sound]

/-- The modules `lake build` compiled into Lake's output directory for `specNamespace`. -/
def builtModules : IO (Array Name) := do
  let directory := (← IO.currentDir) / ".lake" / "build" / "lib" / "lean" / specNamespace.toString
  if !(← directory.pathExists) then
    throw <| IO.userError
      (s!"{directory} does not exist. Run this from the package directory " ++
        "(`cd spec/lean && lake env lean --run Audit.lean`) after `lake build`.")
  let entries ← System.FilePath.readDir directory
  let modules := entries.filterMap fun entry =>
    match entry.fileName.splitOn "." with
    | [name, "olean"] => some (specNamespace ++ Name.mkSimple name)
    | _ => none
  if modules.isEmpty then
    throw <| IO.userError s!"no compiled module under {directory}; run `lake build` first"
  return modules

/-- How many constants of the spec library were audited, and which of them rest on an axiom other
than the accepted ones (with those axioms). A constant of unknown origin counts as audited: the
audit only skips what it knows to come from another library. -/
def audit (env : Environment) : CoreM (Nat × Array (Name × Array Name)) := do
  let mut checked := 0
  let mut offenders : Array (Name × Array Name) := #[]
  for (name, _) in env.constants.toList do
    if let some index := env.getModuleIdxFor? name then
      if !specNamespace.isPrefixOf env.header.moduleNames[index]! then
        continue
    let axioms ← collectAxioms name
    checked := checked + 1
    let foreign := axioms.filter fun used => !acceptedAxioms.contains used
    if !foreign.isEmpty then
      offenders := offenders.push (name, foreign)
  return (checked, offenders)

def main : IO UInt32 := do
  initSearchPath (← findSysroot)
  let modules ← builtModules
  let imports : Array Import := modules.map fun module => { module }
  let env ← importModules imports {}
  let (checked, offenders) ←
    Lean.Core.CoreM.toIO' (audit env) { fileName := "<axiom audit>", fileMap := FileMap.ofString "" }
      { env := env }
  for (name, foreign) in offenders do
    IO.eprintln s!"{name} rests on {foreign}"
  if offenders.isEmpty then
    IO.println s!"axiom audit: {checked} constants of {modules.size} modules, none beyond {acceptedAxioms}"
    return 0
  IO.eprintln s!"axiom audit failed: {offenders.size} of {checked} constants rest on other axioms"
  return 1
