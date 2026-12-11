import Lake

open Lake DSL

package «etag-spec» where

@[default_target]
lean_lib «ETagSpec» where
  roots := #[`ETagSpec.EntityTag, `ETagSpec.GoModel, `ETagSpec.Differential]

lean_exe «corpus» where
  root := `ETagSpec.Corpus
