open Syntax

let fail_if label condition =
  if condition then failwith label

let () =
  let recursive_family = TLam ("A", Star, TVar "A") in
  let recursive_index = Arrow (TVar "X", TVar "X") in
  let recursive_payload = Var "recursive-payload" in
  let guarded_unfold = Unfold (recursive_family, recursive_index,
      Fold (recursive_family, recursive_index, recursive_payload)) in
  let normalization_visits = ref 0 in
  let runtime_meter = {
    Calculus.charge_checker = (fun () -> ());
    charge_normalization = (fun () -> incr normalization_visits);
  } in
  let unfolded = Calculus.eval_weak_head ~meter:runtime_meter guarded_unfold in
  if unfolded <> recursive_payload || !normalization_visits = 0 then
    failwith "runtime unfold did not account for recursive type equality work";
  let exception Runtime_normalization_limit in
  let rejecting_meter = {
    Calculus.charge_checker = (fun () -> ());
    charge_normalization = (fun () -> raise Runtime_normalization_limit);
  } in
  (match Calculus.eval_weak_head_with_fuel ~meter:rejecting_meter 100 guarded_unfold with
   | _ -> failwith "runtime unfold ignored the shared normalization limit"
   | exception Runtime_normalization_limit -> ());

  let shadowed_outer =
    Forall ("A", Star,
      Forall ("B", Star, Arrow (TVar "A", TVar "B")))
  in
  let shadowed_inner =
    Forall ("X", Star,
      Forall ("X", Star, Arrow (TVar "X", TVar "X")))
  in
  fail_if "alpha-equivalence confused outer and inner type binders"
    (Calculus.type_equal shadowed_outer shadowed_inner);
  let renamed_a = Forall ("A", Star,
      Forall ("B", Star, Arrow (TVar "A", TVar "B"))) in
  let renamed_b = Forall ("X", Star,
      Forall ("Y", Star, Arrow (TVar "X", TVar "Y"))) in
  let renamed_c = Forall ("P", Star,
      Forall ("Q", Star, Arrow (TVar "P", TVar "Q"))) in
  if not (Calculus.type_equal renamed_a renamed_b
      && Calculus.type_equal renamed_b renamed_a
      && Calculus.type_equal renamed_b renamed_c
      && Calculus.type_equal renamed_a renamed_c) then
    failwith "alpha-equivalence failed symmetry/transitivity under binders";
  let higher_kind = KArrow (Star, Star) in
  let higher_a = Forall ("F", higher_kind,
      Forall ("A", Star, TApp (TVar "F", TVar "A"))) in
  let higher_b = Forall ("G", higher_kind,
      Forall ("X", Star, TApp (TVar "G", TVar "X"))) in
  if not (Calculus.type_equal higher_a higher_b) then
    failwith "alpha-equivalence failed for higher-kinded binders";
  let type_substitution = Calculus.subst_ty "X" (TVar "Y")
      (Forall ("Y", Star, TVar "X")) in
  if not (Calculus.type_equal type_substitution
      (Forall ("Fresh", Star, TVar "Y"))) then
    failwith "type substitution captured a free type variable";

  let repeated_type_binder =
    TyLam ("A", Star,
      Lam ("x", TVar "A", TyLam ("A", Star, Var "x")))
  in
  let expected_type =
    Forall ("A", Star,
      Arrow (TVar "A", Forall ("B", Star, TVar "A")))
  in
  let inferred = Calculus.type_of [] [] repeated_type_binder in
  if not (Calculus.type_equal inferred expected_type) then
    failwith ("type abstraction captured a surrounding type variable: " ^
      string_of_ty (Calculus.normalize inferred));
  Calculus.check [] [] repeated_type_binder expected_type;
  let wrong_shadowing_type =
    Forall ("A", Star, Arrow (TVar "A", Forall ("B", Star, TVar "B")))
  in
  (match Calculus.check [] [] repeated_type_binder wrong_shadowing_type with
   | () -> failwith "checking accepted a captured type abstraction"
   | exception Calculus.Error _ -> ());

  let replacement = Lam ("z", TVar "A", Var "z") in
  let substituted = Calculus.subst_term "x" replacement
      (TyLam ("A", Star, Var "x")) in
  fail_if "term substitution captured a free type variable"
    (not (List.mem "A" (Calculus.free_term_ty_vars substituted)));
  let substitution_type = Calculus.type_of ["A", Star] [] substituted in
  let expected_substitution_type =
    Forall ("A_0", Star, Arrow (TVar "A", TVar "A"))
  in
  if not (Calculus.type_equal substitution_type expected_substitution_type) then
    failwith ("capture-avoiding term substitution changed type: " ^
      string_of_ty (Calculus.normalize substitution_type));
  let cross_sort_collision = Calculus.subst_term "A" replacement
      (TyLam ("A", Star, Var "A")) in
  fail_if "term substitution confused term/type binder namespaces"
    (not (List.mem "A" (Calculus.free_term_ty_vars cross_sort_collision)));
  let term_capture = Calculus.subst_term "x" (Var "y")
      (Lam ("y", TVar "A", Var "x")) in
  fail_if "term substitution captured a free term variable"
    (not (List.mem "y" (Calculus.free_term_vars term_capture)));
  let term_capture_type = Calculus.type_of ["A", Star] ["y", TVar "A"] term_capture in
  if not (Calculus.type_equal term_capture_type
      (Arrow (TVar "A", TVar "A"))) then
    failwith "term capture avoidance changed the replacement's type";
  let term_type_capture = Calculus.subst_term_ty "X" (TVar "Y")
      (TyLam ("Y", Star, Lam ("z", TVar "X", Var "z"))) in
  fail_if "type substitution captured under a term abstraction"
    (not (List.mem "Y" (Calculus.free_term_ty_vars term_type_capture)));
  let term_type_capture_type = Calculus.type_of ["Y", Star] [] term_type_capture in
  if not (Calculus.type_equal term_type_capture_type
      (Forall ("Fresh", Star, Arrow (TVar "Y", TVar "Y")))) then
    failwith "type substitution changed a term's type under a binder";

  (match Calculus.type_of [] ["bad", TVar "Unbound"] (Var "bad") with
   | _ -> failwith "type_of accepted an ill-kinded public context"
   | exception Calculus.Error _ -> ());
  (match Calculus.check [] [] (Var "x") (TVar "Unbound") with
   | () -> failwith "check accepted an ill-kinded expected type"
   | exception Calculus.Error _ -> ());
  let open_identity = Lam ("y", TVar "A", Var "y") in
  let open_type = Calculus.type_of ["A", Star] ["x", TVar "A"]
      (Lam ("z", TVar "A", Var "x")) in
  if not (Calculus.type_equal open_type
      (Arrow (TVar "A", TVar "A"))) then
    failwith "open-context typing changed a free type variable";
  let alpha_identity = Lam ("renamed", TVar "A", Var "renamed") in
  if not (Calculus.type_equal (Calculus.type_of ["A", Star] [] open_identity)
      (Calculus.type_of ["A", Star] [] alpha_identity)) then
    failwith "term alpha-renaming changed an inferred type";
  let identity_ty = Forall ("C", Star, Arrow (TVar "C", TVar "C")) in
  let identity = TyLam ("C", Star, Lam ("x", TVar "C", Var "x")) in
  let redex = App (Lam ("arg", identity_ty, Var "arg"), identity) in
  let redex_type = Calculus.type_of [] [] redex in
  let reduct = Calculus.eval_weak_head redex in
  if not (Calculus.type_equal redex_type
      (Calculus.type_of [] [] reduct)) then
    failwith "one-step beta reduction did not preserve type";
  print_endline "Binding regression tests passed."
