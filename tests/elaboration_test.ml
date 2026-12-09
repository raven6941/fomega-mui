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
  print_endline "Expected-type checking for term/type abstractions and folds passed."
