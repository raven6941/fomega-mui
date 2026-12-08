open Syntax

(* Bootstrap experiment: inspect the tagged core AST after the trusted checker
   has accepted it. This is intentionally weaker than Brown's type-indexed
   Exp representation; the checker is what establishes validity here. *)
let is_abstraction = function
  | Lam _ | TyLam _ -> true
  | Var _ | App _ | TyApp _ | Fold _ | Unfold _ -> false
