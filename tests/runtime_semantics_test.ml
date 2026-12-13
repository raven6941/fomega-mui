open Syntax

let arrow a b = Arrow (a, b)
let bool_ty = Forall ("C", Star,
  arrow (TVar "C") (arrow (TVar "C") (TVar "C")))
let church_bool value =
  TyLam ("C", Star,
    Lam ("yes", TVar "C",
      Lam ("no", TVar "C", Var (if value then "yes" else "no"))))
let recursive_operator =
  TLam ("R", KArrow (Star, Star),
    TLam ("A", Star, arrow (TApp (TVar "R", TVar "A")) (TVar "A")))
let bottom_type = Forall ("A", Star, TVar "A")
let diverge = Parser.parse
  "(fix (forall (A *) A) (lam (x (forall (A *) A)) x))"
  |> Parser.term

let expect_fuel label fuel term =
  match Runtime_evaluator.eval_with_fuel fuel term with
  | _ -> failwith (label ^ " did not exhaust runtime fuel")
  | exception Runtime_evaluator.Fuel_exhausted { allowed; consumed } ->
      if allowed <> fuel || consumed <> fuel then
        failwith (label ^ " reported inconsistent runtime fuel")

let expect_term label actual expected =
  if actual <> expected then
    failwith (label ^ " produced " ^ Syntax.string_of_term actual ^
      ", expected " ^ Syntax.string_of_term expected)

let () =
  let identity_application = App (
    Lam ("x", bool_ty, Var "x"), church_bool true) in
  Calculus.check [] [] identity_application bool_ty;
  expect_term "call-by-value identity"
    (Runtime_evaluator.eval_with_fuel 100 identity_application)
    (church_bool true);

  let poly_identity_application = TyApp (
    TyLam ("A", Star, Lam ("x", TVar "A", Var "x")), bool_ty) in
  expect_term "type beta then runtime lambda"
    (Runtime_evaluator.eval_with_fuel 100 poly_identity_application)
    (Lam ("x", bool_ty, Var "x"));

  let recursive_value = Fold (recursive_operator, bool_ty, church_bool false) in
  expect_term "fold/unfold runtime erasure law"
    (Runtime_evaluator.eval_with_fuel 100
      (Unfold (recursive_operator, bool_ty, recursive_value)))
    (church_bool false);

  (* A lambda body is delayed, but its call-by-value argument is evaluated
     before beta reduction, even when the parameter is unused. *)
  let unused_argument = App (
    Lam ("ignored", bottom_type, church_bool true), diverge) in
  Calculus.check [] [] unused_argument bool_ty;
  expect_fuel "unused divergent argument" 200 unused_argument;
  expect_term "weak-head reference leaves unused argument alone"
    (Calculus.eval_weak_head_with_fuel 200 unused_argument)
    (church_bool true);
  expect_term "runtime leaves a lambda body unevaluated"
    (Runtime_evaluator.eval_with_fuel 10 (Lam ("x", bottom_type, diverge)))
    (Lam ("x", bottom_type, diverge));

  expect_fuel "recursive runtime call" 200 diverge;
  print_endline "Explicit call-by-value runtime semantics checks passed."
