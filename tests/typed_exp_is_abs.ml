open Syntax

let arrow a b = Arrow (a, b)
let apps f xs = List.fold_left (fun fn x -> App (fn, x)) f xs
let tyapps f xs = List.fold_left (fun fn x -> TyApp (fn, x)) f xs

let bool_ty = Forall ("C", Star, arrow (TVar "C") (arrow (TVar "C") (TVar "C")))
let kstarfun = KArrow (Star, Star)
let eq_ty left right =
  Forall ("F", kstarfun,
    arrow (TApp (TVar "F", left)) (TApp (TVar "F", right)))

(* PExpF V P A is the variables/abstraction/application fragment of the
   artifact's PExpF. The abstraction branch carries Eq((A1 -> A2), A). *)
let pexp_f v =
  let p = TVar "P" and a = TVar "A" and r = TVar "R" in
  let p_at ty = TApp (p, ty) in
  let v_at_a = TApp (v, a) in
  let abs_case =
    Forall ("A1", Star,
      Forall ("A2", Star,
        arrow (eq_ty (arrow (TVar "A1") (TVar "A2")) a)
          (arrow (arrow (p_at (TVar "A1")) (p_at (TVar "A2"))) r)))
  in
  let app_case =
    Forall ("B", Star,
      arrow (p_at (arrow (TVar "B") a))
        (arrow (p_at (TVar "B")) r))
  in
  TLam ("P", kstarfun,
    TLam ("A", Star,
      Forall ("R", Star,
        arrow (arrow v_at_a r)
          (arrow abs_case (arrow app_case r)))))

let pexp_ty v a = TMu (pexp_f v, a)
let exp_ty a = Forall ("V", kstarfun, pexp_ty (TVar "V") a)

let bool_term b =
  TyLam ("C", Star,
    Lam ("yes", TVar "C",
      Lam ("no", TVar "C", Var (if b then "yes" else "no"))))

let refl ty =
  TyLam ("F", kstarfun,
    Lam ("value", TApp (TVar "F", ty), Var "value"))

let build_layer v a choose =
  let r = TVar "R" in
  let variable_case = arrow (TApp (v, a)) r in
  let abstraction_case =
    Forall ("A1", Star,
      Forall ("A2", Star,
        arrow (eq_ty (arrow (TVar "A1") (TVar "A2")) a)
          (arrow (arrow (pexp_ty v (TVar "A1")) (pexp_ty v (TVar "A2"))) r)))
  in
  let application_case =
    Forall ("Arg", Star,
      arrow (pexp_ty v (arrow (TVar "Arg") a))
        (arrow (pexp_ty v (TVar "Arg")) r))
  in
  TyLam ("R", Star,
    Lam ("onVar", variable_case,
      Lam ("onAbs", abstraction_case,
        Lam ("onApp", application_case, choose))))

let var_constructor =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      Lam ("value", TApp (TVar "V", TVar "A"),
        let chosen = App (Var "onVar", Var "value") in
        Fold (pexp_f (TVar "V"), TVar "A",
          build_layer (TVar "V") (TVar "A") chosen))))

let abs_constructor =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("B", Star,
        Lam ("body", arrow (pexp_ty (TVar "V") (TVar "A"))
            (pexp_ty (TVar "V") (TVar "B")),
          let target = arrow (TVar "A") (TVar "B") in
          let chosen = apps (tyapps (Var "onAbs") [TVar "A"; TVar "B"])
              [refl target; Var "body"] in
          Fold (pexp_f (TVar "V"), target,
            build_layer (TVar "V") target chosen)))))

let app_constructor =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("B", Star,
        Lam ("fn", pexp_ty (TVar "V") (arrow (TVar "A") (TVar "B")),
          Lam ("arg", pexp_ty (TVar "V") (TVar "A"),
            let chosen = apps (TyApp (Var "onApp", TVar "A")) [Var "fn"; Var "arg"] in
            Fold (pexp_f (TVar "V"), TVar "B",
              build_layer (TVar "V") (TVar "B") chosen))))))

let make_var v a value = apps (tyapps var_constructor [v; a]) [value]
let make_abs v a b body = apps (tyapps abs_constructor [v; a; b]) [body]
let make_app v a b fn arg = apps (tyapps app_constructor [v; a; b]) [fn; arg]

let identity_repr v a =
  make_abs v a a (Lam ("x", pexp_ty v a, Var "x"))

let closed_identity_repr a = TyLam ("V", kstarfun, identity_repr (TVar "V") a)

let is_abs =
  let v = TLam ("X", Star, bool_ty) in
  let a = TVar "A" in
  let abs_handler =
    TyLam ("A1", Star,
      TyLam ("A2", Star,
        Lam ("equality", eq_ty (arrow (TVar "A1") (TVar "A2")) a,
          Lam ("body", arrow (pexp_ty v (TVar "A1")) (pexp_ty v (TVar "A2")),
            bool_term true))))
  in
  let var_handler = Lam ("value", bool_ty, bool_term false) in
  let app_handler =
    TyLam ("B", Star,
      Lam ("fn", pexp_ty v (arrow (TVar "B") a),
        Lam ("arg", pexp_ty v (TVar "B"), bool_term false)))
  in
  TyLam ("A", Star,
    Lam ("expression", exp_ty a,
      let representation = TyApp (Var "expression", v) in
      let cases = TyApp (Unfold (pexp_f v, a, representation), bool_ty) in
      apps cases [var_handler; abs_handler; app_handler]))

let () =
  let check label term =
    try Calculus.type_of [] [] term with
    | Calculus.Error message -> prerr_endline (label ^ ": " ^ message); exit 1
  in
  let base = bool_ty in
  let fn_type = arrow base base in
  let v_bool = TLam ("X", Star, bool_ty) in
  if Calculus.type_equal
       (Forall ("X", Star, TVar "B")) (Forall ("B", Star, TVar "B")) then
    failwith "alpha-equivalence confused a free variable with a bound variable";
  if not (Calculus.type_equal
       (Forall ("X", Star, Forall ("X", Star, TVar "X")))
       (Forall ("A", Star, Forall ("B", Star, TVar "B")))) then
    failwith "alpha-equivalence failed under nested shadowing";
  if Calculus.kind_of [] (TApp (TMuOp, pexp_f v_bool)) <> kstarfun then
    failwith "mu type-family operator has an unexpected kind";
  ignore (check "variable constructor" (make_var v_bool base (bool_term true)));
  ignore (check "abstraction constructor"
    (make_abs v_bool base base
      (Lam ("x", pexp_ty v_bool base, Var "x"))));
  let abstraction = closed_identity_repr base in
  let nested_identity = closed_identity_repr fn_type in
  let application =
    TyLam ("V", kstarfun,
      make_app (TVar "V") fn_type fn_type
        (identity_repr (TVar "V") fn_type)
        (identity_repr (TVar "V") base))
  in
  let expected_type = Forall ("A", Star, arrow (exp_ty (TVar "A")) bool_ty) in
  if not (Calculus.type_equal expected_type (check "isAbs" is_abs)) then
    failwith "typed object-language isAbs has an unexpected type";
  List.iter (fun (label, represented_type, repr, expected) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term expected then begin
      prerr_endline (label ^ " result: " ^ string_of_term result);
      failwith ("typed object-language isAbs failed on " ^ label)
    end
  ) ["abstraction", fn_type, abstraction, true;
     "application", fn_type, application, false;
     "nested abstraction", arrow fn_type fn_type, nested_identity, true];
  print_endline "Type-indexed object-language Exp fragment and isAbs checks passed."
