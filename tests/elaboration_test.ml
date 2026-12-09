open Syntax

let arrow a b = Arrow (a, b)
let bool_ty = Forall ("C", Star,
  arrow (TVar "C") (arrow (TVar "C") (TVar "C")))
let bool_term value =
  TyLam ("C", Star,
    Lam ("yes", TVar "C",
      Lam ("no", TVar "C", Var (if value then "yes" else "no"))))

let expect_rejected label f =
  match f () with
  | () -> failwith (label ^ " was accepted")
  | exception Calculus.Error _ -> ()

let expect_type label actual expected =
  if not (Calculus.type_equal actual expected) then
    failwith (label ^ ": expected " ^ Syntax.string_of_ty expected
      ^ ", got " ^ Syntax.string_of_ty (Calculus.normalize actual))

let () =
  let identity = Lam ("x", bool_ty, Var "x") in
  Calculus.check [] [] identity (arrow bool_ty bool_ty);
  let polymorphic_identity =
    TyLam ("X", Star, Lam ("x", TVar "X", Var "x"))
  in
  Calculus.check [] [] polymorphic_identity
    (Forall ("A", Star, arrow (TVar "A") (TVar "A")));
  let recursive_operator =
    TLam ("R", KArrow (Star, Star),
      TLam ("X", Star, arrow (TVar "X") (TVar "X")))
  in
  let recursive_type = TMu (recursive_operator, bool_ty) in
  let folded_identity =
    Fold (recursive_operator, bool_ty,
      Lam ("id", bool_ty, Var "id"))
  in
  Calculus.check [] [] folded_identity recursive_type;
  expect_rejected "forged result type" (fun () ->
    Calculus.check [] [] (bool_term true) (arrow bool_ty bool_ty));
  expect_rejected "wrong lambda body" (fun () ->
    Calculus.check [] [] (Lam ("x", bool_ty, bool_term true))
      (arrow bool_ty (arrow bool_ty bool_ty)));
  expect_rejected "wrong type abstraction body" (fun () ->
    Calculus.check [] [] (TyLam ("X", Star, bool_term true))
      (Forall ("X", Star, TVar "X")));
  expect_rejected "wrong fold payload" (fun () ->
    Calculus.check [] [] (Fold (recursive_operator, bool_ty, bool_term true))
      recursive_type);
  let arr_handler = TLam ("A", Star, TLam ("B", Star, TVar "A")) in
  let identity_type = TLam ("A", Star, TVar "A") in
  let recursive_handler = TLam ("F", Calculus.mu_operator_kind,
      TLam ("A", Star, bool_ty)) in
  expect_type "Typecase arrow reduction"
    (Typecase (arr_handler, identity_type, identity_type, recursive_handler,
      arrow bool_ty bool_ty)) bool_ty;
  let capture_avoiding_typecase = Typecase (arr_handler, identity_type,
      TLam ("A", Star, TVar "Y"), recursive_handler,
      Forall ("Y", Star, TVar "X")) in
  expect_type "Typecase universal capture avoidance"
    capture_avoiding_typecase (Forall ("Fresh", Star, TVar "Y"));
  if Calculus.type_equal (Calculus.normalize capture_avoiding_typecase)
      (Forall ("Y", Star, TVar "Y")) then
    failwith "Typecase universal reduction captured a free variable";
  expect_type "Typecase recursive reduction"
    (Typecase (arr_handler, identity_type, identity_type, recursive_handler,
      TMu (recursive_operator, bool_ty))) bool_ty;
  let unmatched_typecase = Typecase (arr_handler, identity_type,
      identity_type, recursive_handler, TVar "Unmatched") in
  expect_type "Typecase nonmatching fallback" unmatched_typecase
    unmatched_typecase;
  let shared_budget = Calculus.make_evaluation_budget 2 in
  ignore (Calculus.eval_with_budget shared_budget (Var "first"));
  ignore (Calculus.eval_with_budget shared_budget (Var "second"));
  if shared_budget.Calculus.remaining <> 0 then
    failwith "shared evaluation budget did not retain consumption across calls";
  (match Calculus.eval_with_budget shared_budget (Var "third") with
   | _ -> failwith "shared evaluation budget allowed a later call to reset fuel"
   | exception Calculus.Evaluation_fuel_exhausted -> ());
  print_endline "Expected-type checking, Typecase reductions, and shared evaluation budgets passed."
