open Syntax

let arrow a b = Arrow (a, b)
let apps f xs = List.fold_left (fun fn x -> App (fn, x)) f xs
let tyapps f xs = List.fold_left (fun fn x -> TyApp (fn, x)) f xs

let quotation_alpha_equal left right =
  let same_ty env left right = Calculus.alpha_equal env left right in
  let rec same_repr env left right = match left, right with
    | Quotation.RBound x, Quotation.RBound y -> x = y
    | Quotation.RFree x, Quotation.RFree y -> x = y
    | Quotation.RLam (a, body), Quotation.RLam (b, other) ->
        same_ty env a b && same_repr env body other
    | Quotation.RApp (f, a), Quotation.RApp (g, b) ->
        same_repr env f g && same_repr env a b
    | Quotation.RTyLam (x, k, body), Quotation.RTyLam (y, l, other) ->
        k = l && same_repr ((x, y) :: env) body other
    | Quotation.RTyApp (f, a), Quotation.RTyApp (g, b) ->
        same_repr env f g && same_ty env a b
    | Quotation.RFold (f, a, body), Quotation.RFold (g, b, other)
    | Quotation.RUnfold (f, a, body), Quotation.RUnfold (g, b, other) ->
        same_ty env f g && same_ty env a b && same_repr env body other
    | _ -> false
  in
  same_repr [] (Quotation.quote left) (Quotation.quote right)

let bool_ty = Forall ("C", Star, arrow (TVar "C") (arrow (TVar "C") (TVar "C")))
let kstarfun = KArrow (Star, Star)
let kmuop = KArrow (kstarfun, KArrow (Star, Star))
let bottom_ty = Forall ("Void", Star, TVar "Void")

(* A first library-defined data capability: Church pairs need no kernel form. *)
let pair_ty a b =
  Forall ("PairResult", Star,
    arrow (arrow a (arrow b (TVar "PairResult"))) (TVar "PairResult"))

let pair_constructor =
  TyLam ("PairA", Star,
    TyLam ("PairB", Star,
      Lam ("pair-first", TVar "PairA",
        Lam ("pair-second", TVar "PairB",
          TyLam ("PairResult", Star,
            Lam ("pair-handler",
              arrow (TVar "PairA")
                (arrow (TVar "PairB") (TVar "PairResult")),
              apps (Var "pair-handler") [Var "pair-first"; Var "pair-second"]))))))

let pair_project first =
  TyLam ("ProjectA", Star,
    TyLam ("ProjectB", Star,
      Lam ("pair-value", pair_ty (TVar "ProjectA") (TVar "ProjectB"),
        let handler =
          Lam ("project-first", TVar "ProjectA",
            Lam ("project-second", TVar "ProjectB",
              Var (if first then "project-first" else "project-second")))
        in App (TyApp (Var "pair-value", TVar (if first then "ProjectA" else "ProjectB")), handler))))

(* Iso-recursive Maybe encoded as a polymorphic sum at its unfolded layer. *)
let maybe_f =
  TLam ("MaybeRec", kstarfun,
    TLam ("MaybeA", Star,
      Forall ("MaybeResult", Star,
        arrow (arrow (TVar "MaybeA") (TVar "MaybeResult"))
          (arrow (TVar "MaybeResult") (TVar "MaybeResult")))))

let maybe_ty a = TMu (maybe_f, a)

let maybe_just =
  TyLam ("MaybeJustA", Star,
    Lam ("maybe-just-value", TVar "MaybeJustA",
      Fold (maybe_f, TVar "MaybeJustA",
        TyLam ("MaybeJustResult", Star,
          Lam ("on-just", arrow (TVar "MaybeJustA") (TVar "MaybeJustResult"),
            Lam ("on-nothing", TVar "MaybeJustResult",
              App (Var "on-just", Var "maybe-just-value")))))))

let maybe_nothing =
  TyLam ("MaybeNothingA", Star,
    Fold (maybe_f, TVar "MaybeNothingA",
      TyLam ("MaybeNothingResult", Star,
        Lam ("on-just", arrow (TVar "MaybeNothingA") (TVar "MaybeNothingResult"),
          Lam ("on-nothing", TVar "MaybeNothingResult", Var "on-nothing")))))

let maybe_case =
  TyLam ("MaybeCaseA", Star,
    TyLam ("MaybeCaseResult", Star,
      Lam ("maybe-value", maybe_ty (TVar "MaybeCaseA"),
        Lam ("on-just", arrow (TVar "MaybeCaseA") (TVar "MaybeCaseResult"),
          Lam ("on-nothing", TVar "MaybeCaseResult",
            apps (TyApp (Unfold (maybe_f, TVar "MaybeCaseA", Var "maybe-value"),
              TVar "MaybeCaseResult")) [Var "on-just"; Var "on-nothing"])))))

let list_f =
  TLam ("ListRec", kstarfun,
    TLam ("ListA", Star,
      Forall ("ListResult", Star,
        arrow
          (arrow (TVar "ListA")
            (arrow (TApp (TVar "ListRec", TVar "ListA"))
              (TVar "ListResult")))
          (arrow (TVar "ListResult") (TVar "ListResult")))))

let list_ty a = TMu (list_f, a)

let list_nil =
  TyLam ("ListNilA", Star,
    Fold (list_f, TVar "ListNilA",
      TyLam ("ListNilResult", Star,
        Lam ("on-cons",
          arrow (TVar "ListNilA") (arrow (list_ty (TVar "ListNilA"))
            (TVar "ListNilResult")),
          Lam ("on-nil", TVar "ListNilResult", Var "on-nil")))))

let list_cons =
  TyLam ("ListConsA", Star,
    Lam ("list-head", TVar "ListConsA",
      Lam ("list-tail", list_ty (TVar "ListConsA"),
        Fold (list_f, TVar "ListConsA",
          TyLam ("ListConsResult", Star,
            Lam ("on-cons",
              arrow (TVar "ListConsA")
                (arrow (list_ty (TVar "ListConsA")) (TVar "ListConsResult")),
              Lam ("on-nil", TVar "ListConsResult",
                apps (Var "on-cons") [Var "list-head"; Var "list-tail"])))))))

let list_case =
  TyLam ("ListCaseA", Star,
    TyLam ("ListCaseResult", Star,
      Lam ("list-value", list_ty (TVar "ListCaseA"),
        Lam ("on-cons",
          arrow (TVar "ListCaseA")
            (arrow (list_ty (TVar "ListCaseA")) (TVar "ListCaseResult")),
          Lam ("on-nil", TVar "ListCaseResult",
            apps
              (TyApp (Unfold (list_f, TVar "ListCaseA", Var "list-value"),
                TVar "ListCaseResult"))
              [Var "on-cons"; Var "on-nil"])))))
let id_op = TLam ("IdX", Star, TVar "IdX")
let constant_op value = TLam ("ConstX", Star, value)
let eq_ty left right =
  Forall ("F", kstarfun,
    arrow (TApp (TVar "F", left)) (TApp (TVar "F", right)))

let typecase_arr_left t =
  Typecase
    (TLam ("ArrProjL", Star, TLam ("ArrProjR", Star, TVar "ArrProjL")),
     TLam ("ArrProjOut", Star, bottom_ty),
     TLam ("ArrProjIn", Star, bottom_ty),
     TLam ("ArrProjF", kmuop, TLam ("ArrProjB", Star, bottom_ty)), t)

let typecase_arr_right t =
  Typecase
    (TLam ("ArrProjL", Star, TLam ("ArrProjR", Star, TVar "ArrProjR")),
     TLam ("ArrProjOut", Star, bottom_ty),
     TLam ("ArrProjIn", Star, bottom_ty),
     TLam ("ArrProjF", kmuop, TLam ("ArrProjB", Star, bottom_ty)), t)

let arr_left_operator =
  TLam ("ArrProjInput", Star, typecase_arr_left (TVar "ArrProjInput"))

let arr_right_operator =
  TLam ("ArrProjInput", Star, typecase_arr_right (TVar "ArrProjInput"))

let eq_app =
  TyLam ("EqAppA", Star,
    TyLam ("EqAppB", Star,
      TyLam ("EqAppF", kstarfun,
        Lam ("equality", eq_ty (TVar "EqAppA") (TVar "EqAppB"),
          TyLam ("EqAppG", kstarfun,
            Lam ("value",
              TApp (TVar "EqAppG", TApp (TVar "EqAppF", TVar "EqAppA")),
              let composed_family =
                TLam ("EqAppX", Star,
                  TApp (TVar "EqAppG", TApp (TVar "EqAppF", TVar "EqAppX")))
              in
              App (TyApp (Var "equality", composed_family), Var "value")))))))

let arrow_eq_projection family =
  TyLam ("ArrEqA1", Star,
    TyLam ("ArrEqA2", Star,
      TyLam ("ArrEqB1", Star,
        TyLam ("ArrEqB2", Star,
          Lam ("equality",
            eq_ty (arrow (TVar "ArrEqA1") (TVar "ArrEqA2"))
              (arrow (TVar "ArrEqB1") (TVar "ArrEqB2")),
            let projected =
              apps (tyapps eq_app
                [arrow (TVar "ArrEqA1") (TVar "ArrEqA2");
                 arrow (TVar "ArrEqB1") (TVar "ArrEqB2"); family])
                [Var "equality"]
            in projected)))))

let arr_left = arrow_eq_projection arr_left_operator
let arr_right = arrow_eq_projection arr_right_operator

(* Typecase can expose the body of an iso-recursive type as a type-level
   function; this is the artifact's intensional Unfold operator. *)
let unfold_type_operator =
  TLam ("UnfoldInput", Star,
    Typecase
      (TLam ("UnfoldArrL", Star,
        TLam ("UnfoldArrR", Star, bottom_ty)),
       constant_op bottom_ty,
       constant_op bottom_ty,
       TLam ("UnfoldF", kmuop,
         TLam ("UnfoldA", Star,
           TApp (TApp (TVar "UnfoldF", TApp (TMuOp, TVar "UnfoldF")),
             TVar "UnfoldA"))),
       TVar "UnfoldInput"))

let eq_unfold =
  TyLam ("EqUnfoldF1", kmuop,
    TyLam ("EqUnfoldA1", Star,
      TyLam ("EqUnfoldF2", kmuop,
        TyLam ("EqUnfoldA2", Star,
          let left = TMu (TVar "EqUnfoldF1", TVar "EqUnfoldA1") in
          let right = TMu (TVar "EqUnfoldF2", TVar "EqUnfoldA2") in
          Lam ("equality", eq_ty left right,
            apps (tyapps eq_app [left; right; unfold_type_operator])
              [Var "equality"])))))

let all_ty out inside a =
  Typecase
    (TLam ("ArrL", Star, TLam ("ArrR", Star, bottom_ty)), out, inside,
     TLam ("RecF", kmuop, TLam ("RecA", Star, bottom_ty)), a)
let tc_all_ty a =
  Forall ("TC_Arr", KArrow (Star, KArrow (Star, Star)),
    Forall ("TC_Out", kstarfun,
      Forall ("TC_In", kstarfun,
        Forall ("TC_Mu", KArrow (kmuop, kstarfun),
          eq_ty
            (Typecase (TVar "TC_Arr", TVar "TC_Out", TVar "TC_In", TVar "TC_Mu", a))
            (all_ty (TVar "TC_Out") (TVar "TC_In") a)))))
let un_all_ty a =
  Forall ("UnOut", kstarfun,
    eq_ty (all_ty (TVar "UnOut") id_op a) (TApp (TVar "UnOut", a)))
let is_all_ty a =
  let tc = tc_all_ty a and un = un_all_ty a in
  Forall ("PairResult", Star,
    arrow (arrow tc (arrow un (TVar "PairResult"))) (TVar "PairResult"))
let strip_all_ty a =
  Forall ("StripTarget", Star,
    arrow (all_ty id_op (constant_op (TVar "StripTarget")) a) (TVar "StripTarget"))
let under_all_ty a =
  Forall ("UnderF1", kstarfun,
    Forall ("UnderF2", kstarfun,
      arrow
        (Forall ("UnderX", Star,
          arrow (TApp (TVar "UnderF1", TVar "UnderX"))
            (TApp (TVar "UnderF2", TVar "UnderX"))))
        (arrow (all_ty id_op (TVar "UnderF1") a)
          (all_ty id_op (TVar "UnderF2") a))))
let inst_ty a b =
  Forall ("InstF", kstarfun,
    arrow (all_ty id_op (TVar "InstF") a) (TApp (TVar "InstF", b)))
let mu_unfolded f a = TApp (TApp (f, TApp (TMuOp, f)), a)

(* PExpF V P A ports all seven constructors from the artifact. *)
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
    Forall ("PExpArg", Star,
      arrow (p_at (arrow (TVar "PExpArg") a))
        (arrow (p_at (TVar "PExpArg")) r))
  in
  let tabs_case =
    arrow (is_all_ty a)
      (arrow (strip_all_ty a)
        (arrow (under_all_ty a)
          (arrow (all_ty id_op p a) r)))
  in
  let tapp_case =
    Forall ("TAppIndex", Star,
      arrow (is_all_ty (TVar "TAppIndex"))
        (arrow (inst_ty (TVar "TAppIndex") a)
          (arrow (p_at (TVar "TAppIndex")) r)))
  in
  let fold_case =
    Forall ("NodeFoldF", kmuop,
      Forall ("NodeFoldA", Star,
        arrow (eq_ty (TMu (TVar "NodeFoldF", TVar "NodeFoldA")) a)
          (arrow (p_at (mu_unfolded (TVar "NodeFoldF") (TVar "NodeFoldA"))) r)))
  in
  let unfold_case =
    Forall ("NodeUnfoldF", kmuop,
      Forall ("NodeUnfoldA", Star,
        arrow (eq_ty (mu_unfolded (TVar "NodeUnfoldF") (TVar "NodeUnfoldA")) a)
          (arrow (p_at (TMu (TVar "NodeUnfoldF", TVar "NodeUnfoldA"))) r)))
  in
  TLam ("P", kstarfun,
    TLam ("A", Star,
      Forall ("R", Star,
        arrow (arrow v_at_a r)
          (arrow abs_case (arrow app_case
            (arrow tabs_case (arrow tapp_case
              (arrow fold_case (arrow unfold_case r)))))))))

let pexp_ty v a = TMu (pexp_f v, a)
let pexp_family v = TApp (TMuOp, pexp_f v)
let exp_ty a = Forall ("V", kstarfun, pexp_ty (TVar "V") a)

let bool_term b =
  TyLam ("C", Star,
    Lam ("yes", TVar "C",
      Lam ("no", TVar "C", Var (if b then "yes" else "no"))))

let refl ty =
  TyLam ("F", kstarfun,
    Lam ("value", TApp (TVar "F", ty), Var "value"))

let pair_term left_ty right_ty left_term right_term =
  TyLam ("PairResult", Star,
    Lam ("combine", arrow left_ty (arrow right_ty (TVar "PairResult")),
      apps (Var "combine") [left_term; right_term]))

let tc_all_term a =
  TyLam ("TC_Arr", KArrow (Star, KArrow (Star, Star)),
    TyLam ("TC_Out", kstarfun,
      TyLam ("TC_In", kstarfun,
        TyLam ("TC_Mu", KArrow (kmuop, kstarfun),
          refl (Typecase (TVar "TC_Arr", TVar "TC_Out", TVar "TC_In", TVar "TC_Mu", a))))))

let un_all_term a =
  TyLam ("UnOut", kstarfun,
    refl (all_ty (TVar "UnOut") id_op a))

let is_all_term a =
  pair_term (tc_all_ty a) (un_all_ty a) (tc_all_term a) (un_all_term a)

(* The dissertation defines a closed type inhabitant T_K for every kind K.
   The quoter uses it to instantiate a redundant quantifier in StripAll. *)
let rec kind_inhabitant = function
  | Star -> Forall ("KindInhabitantX", Star, TVar "KindInhabitantX")
  | KArrow (domain, codomain) ->
      TLam ("KindInhabitantF", domain, kind_inhabitant codomain)

let strip_all_term poly_type =
  let binder_kind = match poly_type with
    | Forall (_, kind, _) -> kind
    | _ -> failwith "StripAll witness expects a universal type"
  in
  TyLam ("StripTarget", Star,
    Lam ("poly", all_ty id_op (constant_op (TVar "StripTarget")) poly_type,
      TyApp (Var "poly", kind_inhabitant binder_kind)))

let under_all_term poly_type =
  let binder, binder_kind, body_type = match poly_type with
    | Forall (x, kind, body) -> x, kind, body
    | _ -> failwith "UnderAll witness expects a universal type"
  in
  TyLam ("UnderF1", kstarfun,
    TyLam ("UnderF2", kstarfun,
      Lam ("map", Forall ("UnderB", Star,
        arrow (TApp (TVar "UnderF1", TVar "UnderB"))
          (TApp (TVar "UnderF2", TVar "UnderB"))),
        Lam ("poly", all_ty id_op (TVar "UnderF1") poly_type,
          TyLam ("UnderPolyX", binder_kind,
            let instantiated_body = Calculus.subst_ty binder
                (TVar "UnderPolyX") body_type in
            App (TyApp (Var "map", instantiated_body),
              TyApp (Var "poly", TVar "UnderPolyX")))))))

let inst_term poly_type type_arg =
  TyLam ("InstF", kstarfun,
    Lam ("poly", all_ty id_op (TVar "InstF") poly_type,
      TyApp (Var "poly", type_arg)))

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
  let tabs_case =
    arrow (is_all_ty a)
      (arrow (strip_all_ty a)
        (arrow (under_all_ty a)
          (arrow (all_ty id_op (pexp_family v) a) r)))
  in
  let tapp_case =
    Forall ("TAppIndex", Star,
      arrow (is_all_ty (TVar "TAppIndex"))
        (arrow (inst_ty (TVar "TAppIndex") a)
          (arrow (pexp_ty v (TVar "TAppIndex")) r)))
  in
  let fold_case =
    Forall ("LayerFoldF", kmuop,
      Forall ("LayerFoldA", Star,
        arrow (eq_ty (TMu (TVar "LayerFoldF", TVar "LayerFoldA")) a)
          (arrow (pexp_ty v (mu_unfolded (TVar "LayerFoldF") (TVar "LayerFoldA"))) r)))
  in
  let unfold_case =
    Forall ("LayerUnfoldF", kmuop,
      Forall ("LayerUnfoldA", Star,
        arrow (eq_ty (mu_unfolded (TVar "LayerUnfoldF") (TVar "LayerUnfoldA")) a)
          (arrow (pexp_ty v (TMu (TVar "LayerUnfoldF", TVar "LayerUnfoldA"))) r)))
  in
  TyLam ("R", Star,
    Lam ("onVar", variable_case,
      Lam ("onAbs", abstraction_case,
        Lam ("onApp", application_case,
          Lam ("onTabs", tabs_case,
            Lam ("onTapp", tapp_case,
              Lam ("onFold", fold_case,
                Lam ("onUnfold", unfold_case, choose))))))))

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

let tabs_constructor =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      Lam ("isAll", is_all_ty (TVar "A"),
        Lam ("stripAll", strip_all_ty (TVar "A"),
          Lam ("underAll", under_all_ty (TVar "A"),
            Lam ("body", all_ty id_op (pexp_family (TVar "V")) (TVar "A"),
              let chosen = apps (Var "onTabs")
                  [Var "isAll"; Var "stripAll"; Var "underAll"; Var "body"] in
              Fold (pexp_f (TVar "V"), TVar "A",
                build_layer (TVar "V") (TVar "A") chosen)))))))

let tapp_constructor =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("B", Star,
        Lam ("isAll", is_all_ty (TVar "A"),
          Lam ("inst", inst_ty (TVar "A") (TVar "B"),
            Lam ("body", pexp_ty (TVar "V") (TVar "A"),
              let chosen = apps (TyApp (Var "onTapp", TVar "A"))
                  [Var "isAll"; Var "inst"; Var "body"] in
              Fold (pexp_f (TVar "V"), TVar "B",
                build_layer (TVar "V") (TVar "B") chosen)))))))

let fold_constructor =
  TyLam ("V", kstarfun,
    TyLam ("CtorFoldF", kmuop,
      TyLam ("CtorFoldA", Star,
        Lam ("body", pexp_ty (TVar "V")
            (mu_unfolded (TVar "CtorFoldF") (TVar "CtorFoldA")),
          let chosen = apps (tyapps (Var "onFold")
              [TVar "CtorFoldF"; TVar "CtorFoldA"])
              [refl (TMu (TVar "CtorFoldF", TVar "CtorFoldA")); Var "body"] in
          Fold (pexp_f (TVar "V"), TMu (TVar "CtorFoldF", TVar "CtorFoldA"),
            build_layer (TVar "V")
              (TMu (TVar "CtorFoldF", TVar "CtorFoldA")) chosen)))))

let unfold_constructor =
  TyLam ("V", kstarfun,
    TyLam ("CtorUnfoldF", kmuop,
      TyLam ("CtorUnfoldA", Star,
        Lam ("body", pexp_ty (TVar "V")
            (TMu (TVar "CtorUnfoldF", TVar "CtorUnfoldA")),
          let target = mu_unfolded (TVar "CtorUnfoldF") (TVar "CtorUnfoldA") in
          let chosen = apps (tyapps (Var "onUnfold")
              [TVar "CtorUnfoldF"; TVar "CtorUnfoldA"])
              [refl target; Var "body"] in
          Fold (pexp_f (TVar "V"), target,
            build_layer (TVar "V") target chosen)))))

let make_var v a value = apps (tyapps var_constructor [v; a]) [value]
let make_abs v a b body = apps (tyapps abs_constructor [v; a; b]) [body]
let make_app v a b fn arg = apps (tyapps app_constructor [v; a; b]) [fn; arg]

(* Typed application elaboration is an ordinary Fωμi term over Exp. Its
   indices enforce that the argument has the function's domain and the result
   has the function's codomain. *)
let typed_apply_exp =
  TyLam ("ApplyA", Star,
    TyLam ("ApplyB", Star,
      Lam ("function-exp", exp_ty (arrow (TVar "ApplyA") (TVar "ApplyB")),
        Lam ("argument-exp", exp_ty (TVar "ApplyA"),
          TyLam ("ApplyV", kstarfun,
            make_app (TVar "ApplyV") (TVar "ApplyA") (TVar "ApplyB")
              (TyApp (Var "function-exp", TVar "ApplyV"))
              (TyApp (Var "argument-exp", TVar "ApplyV")))))))

let make_tabs v a is_all strip under body =
  apps (tyapps tabs_constructor [v; a]) [is_all; strip; under; body]
let make_tapp v a b is_all inst body =
  apps (tyapps tapp_constructor [v; a; b]) [is_all; inst; body]
let make_fold v f a body =
  apps (tyapps fold_constructor [v; f; a]) [body]
let make_unfold v f a body =
  apps (tyapps unfold_constructor [v; f; a]) [body]

let exp_in_context_ty context source_ty =
  Forall ("V", kstarfun,
    List.fold_right
      (fun (_, variable_ty) body ->
        arrow (TApp (TVar "V", variable_ty)) body)
      context (pexp_ty (TVar "V") source_ty))

let ensure_exp_index context source_ty represented =
  let represented_ty = Calculus.type_of [] [] represented in
  let expected_ty = exp_in_context_ty context source_ty in
  if not (Calculus.type_equal represented_ty expected_ty) then
    failwith "quotation produced an Exp value at the wrong type index"

(* A checked bootstrap quotation from a term in context to its typed
   representation. Context variables become object-language variable nodes;
   the result takes one V A value for each free source variable. *)
let quote_exp_in_context context term =
  List.iter (fun (_, variable_ty) ->
    if Calculus.kind_of [] variable_ty <> Star then
      failwith "quotation context types must have kind *") context;
  let source_ty = Calculus.type_of [] context term in
  if Calculus.kind_of [] source_ty <> Star then
    failwith "quote_exp expects a term whose type has kind *";
  let forbidden = Calculus.free_term_vars term @ List.map fst context in
  let fresh depth =
    let rec choose n =
      let candidate = "__exp" ^ string_of_int n in
      if List.mem candidate forbidden then choose (n + 1) else candidate
    in choose depth
  in
  let rec quote_p v kctx source_ctx repr_env depth term =
    let result_ty = Calculus.type_of kctx source_ctx term in
    match term with
    | Var x ->
        (match List.assoc_opt x repr_env with
         | Some represented -> represented
         | None -> Var x)
    | Lam (x, arg_ty, body) ->
        (match result_ty with
         | Arrow (expected_arg, result_ty) ->
             if not (Calculus.type_equal arg_ty expected_arg) then
               failwith "quotation saw an inconsistent lambda annotation";
             let name = fresh depth in
             let body_repr = quote_p v kctx ((x, arg_ty) :: source_ctx)
                 ((x, Var name) :: repr_env) (depth + 1) body in
             make_abs v arg_ty result_ty
               (Lam (name, pexp_ty v arg_ty, body_repr))
         | _ -> failwith "quotation expected a function type for lambda")
    | App (fn, arg) ->
        (match Calculus.type_of kctx source_ctx fn with
         | Arrow (arg_ty, result_ty) ->
             make_app v arg_ty result_ty
               (quote_p v kctx source_ctx repr_env depth fn)
               (quote_p v kctx source_ctx repr_env depth arg)
         | _ -> failwith "quotation expected a function type for application")
    | TyLam (x, kind, body) ->
        (match result_ty with
         | Forall (_, result_kind, _body_ty) when kind = result_kind ->
             let body_repr = quote_p v ((x, kind) :: kctx) source_ctx repr_env
                 depth body in
             let represented_body = TyLam (x, kind, body_repr) in
             make_tabs v result_ty
               (is_all_term result_ty)
               (strip_all_term result_ty)
               (under_all_term result_ty)
               represented_body
         | _ -> failwith "quotation expected a universal type for type lambda")
    | TyApp (fn, arg_ty) ->
        (match Calculus.type_of kctx source_ctx fn with
         | Forall (x, _, body_ty) ->
             let result_ty = Calculus.subst_ty x arg_ty body_ty in
             make_tapp v (Calculus.type_of kctx source_ctx fn) result_ty
               (is_all_term (Calculus.type_of kctx source_ctx fn))
               (inst_term (Calculus.type_of kctx source_ctx fn) arg_ty)
               (quote_p v kctx source_ctx repr_env depth fn)
         | _ -> failwith "quotation expected a universal type for type application")
    | Fold (f, a, body) ->
        make_fold v f a
          (quote_p v kctx source_ctx repr_env depth body)
    | Unfold (f, a, body) ->
        make_unfold v f a
          (quote_p v kctx source_ctx repr_env depth body)
  in
  let variable_args = List.mapi (fun index (name, variable_ty) ->
    name, variable_ty, fresh index) context in
  let variable_repr_env = List.map (fun (name, variable_ty, argument) ->
    name, make_var (TVar "V") variable_ty (Var argument)) variable_args in
  let represented_body =
    quote_p (TVar "V") [] context variable_repr_env (List.length context) term
  in
  let represented_body = List.fold_right
    (fun (_, variable_ty, argument) body ->
      Lam (argument, TApp (TVar "V", variable_ty), body))
    variable_args represented_body in
  let represented =
    TyLam ("V", kstarfun, represented_body)
  in
  ensure_exp_index context source_ty represented;
  represented

let quote_exp term = quote_exp_in_context [] term

let identity_repr v a =
  make_abs v a a (Lam ("x", pexp_ty v a, Var "x"))

let closed_identity_repr a = TyLam ("V", kstarfun, identity_repr (TVar "V") a)

(* Object-language eliminator corresponding to the artifact's [matchExp].
   The handlers are supplied by the caller, so this is useful independently
   of [isAbs] and covers every constructor through the PExpF fold. *)
let match_exp =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      Lam ("expression", pexp_ty (TVar "V") (TVar "A"),
        TyLam ("R", Star,
          let representation = Var "expression" in
          TyApp (Unfold (pexp_f (TVar "V"), TVar "A", representation),
            TVar "R")))))

(* Artifact-style specialization of matchExp to the abstraction case. *)
let match_abs =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("R", Star,
        Lam ("expression", pexp_ty (TVar "V") (TVar "A"),
          Lam ("default", TVar "R",
            Lam ("whenAbs",
              Forall ("MatchA1", Star,
                Forall ("MatchA2", Star,
                  arrow (eq_ty (arrow (TVar "MatchA1") (TVar "MatchA2"))
                    (TVar "A"))
                    (arrow (arrow (pexp_ty (TVar "V") (TVar "MatchA1"))
                      (pexp_ty (TVar "V") (TVar "MatchA2"))) (TVar "R")))),
              let v = TVar "V" and a = TVar "A" and r = TVar "R" in
              let default = Var "default" in
              let var_case = Lam ("value", TApp (v, a), default) in
              let app_case = TyLam ("MatchArg", Star,
                Lam ("fn", pexp_ty v (arrow (TVar "MatchArg") a),
                  Lam ("arg", pexp_ty v (TVar "MatchArg"), default))) in
              let tabs_case = Lam ("isAll", is_all_ty a,
                Lam ("strip", strip_all_ty a,
                  Lam ("under", under_all_ty a,
                    Lam ("body", all_ty id_op (pexp_family v) a, default)))) in
              let tapp_case = TyLam ("MatchTApp", Star,
                Lam ("isAll", is_all_ty (TVar "MatchTApp"),
                  Lam ("inst", inst_ty (TVar "MatchTApp") a,
                    Lam ("body", pexp_ty v (TVar "MatchTApp"), default)))) in
              let fold_case = TyLam ("MatchFoldF", kmuop,
                TyLam ("MatchFoldA", Star,
                  Lam ("eq", eq_ty (TMu (TVar "MatchFoldF", TVar "MatchFoldA")) a,
                    Lam ("body", pexp_ty v
                      (mu_unfolded (TVar "MatchFoldF") (TVar "MatchFoldA")),
                      default)))) in
              let unfold_case = TyLam ("MatchUnfoldF", kmuop,
                TyLam ("MatchUnfoldA", Star,
                  Lam ("eq", eq_ty
                    (mu_unfolded (TVar "MatchUnfoldF") (TVar "MatchUnfoldA")) a,
                    Lam ("body", pexp_ty v
                      (TMu (TVar "MatchUnfoldF", TVar "MatchUnfoldA")),
                      default)))) in
              let instantiated = TyApp (TyApp (match_exp, v), a) in
              let on_expression = App (instantiated, Var "expression") in
              let cases = TyApp (on_expression, r) in
              apps cases [var_case; Var "whenAbs"; app_case; tabs_case;
                tapp_case; fold_case; unfold_case]))))))

let match_t_abs =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("R", Star,
        Lam ("expression", pexp_ty (TVar "V") (TVar "A"),
          Lam ("default", TVar "R",
            Lam ("whenTabs",
              arrow (is_all_ty (TVar "A"))
                (arrow (strip_all_ty (TVar "A"))
                  (arrow (under_all_ty (TVar "A"))
                    (arrow (all_ty id_op (pexp_family (TVar "V")) (TVar "A"))
                      (TVar "R")))),
              let v = TVar "V" and a = TVar "A" and r = TVar "R" in
              let var_case = Lam ("tabs-var", TApp (v, a), Var "default") in
              let abs_case = TyLam ("TabsA1", Star,
                TyLam ("TabsA2", Star,
                  Lam ("tabs-abs-eq",
                    eq_ty (arrow (TVar "TabsA1") (TVar "TabsA2")) a,
                    Lam ("tabs-abs-body", arrow
                      (pexp_ty v (TVar "TabsA1"))
                      (pexp_ty v (TVar "TabsA2")), Var "default"))))
              in
              let app_case = TyLam ("TabsArg", Star,
                Lam ("tabs-app-fn", pexp_ty v (arrow (TVar "TabsArg") a),
                  Lam ("tabs-app-arg", pexp_ty v (TVar "TabsArg"),
                    Var "default")))
              in
              let tapp_case = TyLam ("TabsTApp", Star,
                Lam ("tabs-tapp-isAll", is_all_ty (TVar "TabsTApp"),
                  Lam ("tabs-tapp-inst", inst_ty (TVar "TabsTApp") a,
                    Lam ("tabs-tapp-body", pexp_ty v (TVar "TabsTApp"),
                      Var "default"))))
              in
              let fold_case = TyLam ("TabsFoldF", kmuop,
                TyLam ("TabsFoldA", Star,
                  Lam ("tabs-fold-eq",
                    eq_ty (TMu (TVar "TabsFoldF", TVar "TabsFoldA")) a,
                    Lam ("tabs-fold-body", pexp_ty v
                      (mu_unfolded (TVar "TabsFoldF") (TVar "TabsFoldA")),
                      Var "default"))))
              in
              let unfold_case = TyLam ("TabsUnfoldF", kmuop,
                TyLam ("TabsUnfoldA", Star,
                  Lam ("tabs-unfold-eq",
                    eq_ty (mu_unfolded (TVar "TabsUnfoldF") (TVar "TabsUnfoldA")) a,
                    Lam ("tabs-unfold-body", pexp_ty v
                      (TMu (TVar "TabsUnfoldF", TVar "TabsUnfoldA")),
                      Var "default"))))
              in
              let application = App (TyApp (TyApp (match_exp, v), a), Var "expression") in
              let cases = TyApp (application, r) in
              apps cases [var_case; abs_case; app_case; Var "whenTabs";
                tapp_case; fold_case; unfold_case]))))))

let match_fold =
  TyLam ("V", kstarfun,
    TyLam ("A", Star,
      TyLam ("R", Star,
        Lam ("expression", pexp_ty (TVar "V") (TVar "A"),
          Lam ("default", TVar "R",
            Lam ("whenFold",
              Forall ("FoldF", kmuop,
                Forall ("FoldA", Star,
                  arrow (eq_ty (TMu (TVar "FoldF", TVar "FoldA"))
                    (TVar "A"))
                    (arrow (pexp_ty (TVar "V")
                      (mu_unfolded (TVar "FoldF") (TVar "FoldA")))
                      (TVar "R")))),
              let v = TVar "V" and a = TVar "A" and r = TVar "R" in
              let var_case = Lam ("fold-var", TApp (v, a), Var "default") in
              let abs_case = TyLam ("FoldAbsA1", Star,
                TyLam ("FoldAbsA2", Star,
                  Lam ("fold-abs-eq",
                    eq_ty (arrow (TVar "FoldAbsA1") (TVar "FoldAbsA2")) a,
                    Lam ("fold-abs-body", arrow
                      (pexp_ty v (TVar "FoldAbsA1"))
                      (pexp_ty v (TVar "FoldAbsA2")), Var "default"))))
              in
              let app_case = TyLam ("FoldArg", Star,
                Lam ("fold-app-fn", pexp_ty v (arrow (TVar "FoldArg") a),
                  Lam ("fold-app-arg", pexp_ty v (TVar "FoldArg"),
                    Var "default")))
              in
              let tabs_case = Lam ("fold-isAll", is_all_ty a,
                Lam ("fold-strip", strip_all_ty a,
                  Lam ("fold-under", under_all_ty a,
                    Lam ("fold-tabs-body", all_ty id_op (pexp_family v) a,
                      Var "default"))))
              in
              let tapp_case = TyLam ("FoldTApp", Star,
                Lam ("fold-tapp-isAll", is_all_ty (TVar "FoldTApp"),
                  Lam ("fold-tapp-inst", inst_ty (TVar "FoldTApp") a,
                    Lam ("fold-tapp-body", pexp_ty v (TVar "FoldTApp"),
                      Var "default"))))
              in
              let unfold_case = TyLam ("FoldUnfoldF", kmuop,
                TyLam ("FoldUnfoldA", Star,
                  Lam ("fold-unfold-eq",
                    eq_ty (mu_unfolded (TVar "FoldUnfoldF")
                      (TVar "FoldUnfoldA")) a,
                    Lam ("fold-unfold-body", pexp_ty v
                      (TMu (TVar "FoldUnfoldF", TVar "FoldUnfoldA")),
                      Var "default"))))
              in
              let application = App (TyApp (TyApp (match_exp, v), a), Var "expression") in
              let cases = TyApp (application, r) in
              apps cases [var_case; abs_case; app_case; tabs_case;
                tapp_case; Var "whenFold"; unfold_case]))))))

(* Equality symmetry is definable by applying equality at the predicate
   [X -> Eq X A] to reflexivity. *)
let eq_sym =
  TyLam ("SymA", Star,
    TyLam ("SymB", Star,
      Lam ("equality", eq_ty (TVar "SymA") (TVar "SymB"),
        let predicate = TLam ("SymX", Star,
          eq_ty (TVar "SymX") (TVar "SymA")) in
        apps (TyApp (Var "equality", predicate)) [refl (TVar "SymA")])))

let eq_trans =
  TyLam ("TransA", Star,
    TyLam ("TransB", Star,
      TyLam ("TransC", Star,
        Lam ("first", eq_ty (TVar "TransA") (TVar "TransB"),
          Lam ("second", eq_ty (TVar "TransB") (TVar "TransC"),
            let predicate = TLam ("TransX", Star,
              eq_ty (TVar "TransA") (TVar "TransX")) in
            let reflexive = refl (TVar "TransA") in
            let to_b = App (TyApp (Var "first", predicate), reflexive) in
            App (TyApp (Var "second", predicate), to_b))))))

let pexp_index_family v = TLam ("TransportX", Star, pexp_ty v (TVar "TransportX"))

let transport_pexp v from_ty to_ty equality value =
  let mapped = apps (tyapps eq_app [from_ty; to_ty; pexp_index_family v]) [equality] in
  App (TyApp (mapped, id_op), value)

let transport_unfolded_pexp v f1 a1 f2 a2 target equality_mu equality_body value =
  let source_type = mu_unfolded f1 a1 in
  let middle_type = mu_unfolded f2 a2 in
  let unfolded_equality =
    apps (tyapps eq_unfold [f1; a1; f2; a2]) [equality_mu]
  in
  let composed_equality =
    apps (tyapps eq_trans [source_type; middle_type; target])
      [unfolded_equality; equality_body]
  in
  transport_pexp v source_type target composed_equality value

let transport_unfolded_pexp_term =
  TyLam ("UnfoldTransportV", kstarfun,
    TyLam ("UnfoldTransportF1", kmuop,
      TyLam ("UnfoldTransportA1", Star,
        TyLam ("UnfoldTransportF2", kmuop,
          TyLam ("UnfoldTransportA2", Star,
            TyLam ("UnfoldTransportTarget", Star,
              let f1 = TVar "UnfoldTransportF1" in
              let a1 = TVar "UnfoldTransportA1" in
              let f2 = TVar "UnfoldTransportF2" in
              let a2 = TVar "UnfoldTransportA2" in
              let target = TVar "UnfoldTransportTarget" in
              Lam ("unfold-equality-mu",
                eq_ty (TMu (f1, a1)) (TMu (f2, a2)),
                Lam ("unfold-equality-body",
                  eq_ty (mu_unfolded f2 a2) target,
                  Lam ("unfold-value", pexp_ty (TVar "UnfoldTransportV")
                    (mu_unfolded f1 a1),
                    transport_unfolded_pexp
                      (TVar "UnfoldTransportV") f1 a1 f2 a2 target
                      (Var "unfold-equality-mu") (Var "unfold-equality-body")
                      (Var "unfold-value"))))))))))

(* One object-language beta step for a represented application. It matches the
   function representation, transports the argument/body across the arrow
   index equalities carried by Abs, and falls back to the unchanged App node. *)
let beta_step =
  TyLam ("V", kstarfun,
    TyLam ("BetaA", Star,
      TyLam ("BetaB", Star,
        Lam ("fn", pexp_ty (TVar "V") (arrow (TVar "BetaA") (TVar "BetaB")),
          Lam ("arg", pexp_ty (TVar "V") (TVar "BetaA"),
            let v = TVar "V" and a = TVar "BetaA" and b = TVar "BetaB" in
            let fn = Var "fn" and arg = Var "arg" in
            let fallback = make_app v a b fn arg in
            let handler =
              TyLam ("BetaA1", Star,
                TyLam ("BetaA2", Star,
                  Lam ("arrowEquality", eq_ty
                    (arrow (TVar "BetaA1") (TVar "BetaA2")) (arrow a b),
                    Lam ("body", arrow (pexp_ty v (TVar "BetaA1"))
                      (pexp_ty v (TVar "BetaA2")),
                      let a1 = TVar "BetaA1" and a2 = TVar "BetaA2" in
                      let equality = Var "arrowEquality" in
                      let domain_eq =
                        apps (tyapps arr_left [a1; a2; a; b]) [equality]
                      in
                      let domain_eq =
                        apps (tyapps eq_sym [a1; a]) [domain_eq]
                      in
                      let codomain_eq =
                        apps (tyapps arr_right [a1; a2; a; b]) [equality]
                      in
                      let transported_arg =
                        transport_pexp v a a1 domain_eq arg
                      in
                      let body_result = App (Var "body", transported_arg) in
                      transport_pexp v a2 b codomain_eq body_result))))
            in
            let matched =
              apps (tyapps match_abs [v; arrow a b; pexp_ty v b])
                [fn; fallback; handler]
            in
            matched)))))

(* A first recursive weak-head evaluator over PExp V. It evaluates the
   function side of applications and reduces abstraction heads recursively;
   variables, abstractions, type applications, folds, and unfolds are retained
   as-is. The omitted cases are intentional and documented in the plan. *)
let weak_head_v v =
  let eval_ty =
    Forall ("WeakA", Star,
      arrow (pexp_ty v (TVar "WeakA")) (pexp_ty v (TVar "WeakA")))
  in
  let self = Var "weak-self" in
  let recursive_call a term = App (TyApp (self, a), term) in
  let function_application_handler a =
    TyLam ("WeakArg", Star,
      Lam ("weak-fn", pexp_ty v (arrow (TVar "WeakArg") a),
        Lam ("weak-arg", pexp_ty v (TVar "WeakArg"),
          let arg_ty = TVar "WeakArg" in
          let evaluated_fn = recursive_call (arrow arg_ty a) (Var "weak-fn") in
          let default = make_app v arg_ty a evaluated_fn (Var "weak-arg") in
          let when_abs =
            TyLam ("WeakA1", Star,
              TyLam ("WeakA2", Star,
                Lam ("weak-equality", eq_ty
                  (arrow (TVar "WeakA1") (TVar "WeakA2"))
                  (arrow arg_ty a),
                  Lam ("weak-body", arrow
                    (pexp_ty v (TVar "WeakA1"))
                    (pexp_ty v (TVar "WeakA2")),
                    let a1 = TVar "WeakA1" and a2 = TVar "WeakA2" in
                    let equality = Var "weak-equality" in
                    let input_eq =
                      apps (tyapps arr_left [a1; a2; arg_ty; a]) [equality]
                    in
                    let input_eq = apps (tyapps eq_sym [a1; arg_ty]) [input_eq] in
                    let output_eq =
                      apps (tyapps arr_right [a1; a2; arg_ty; a]) [equality]
                    in
                    let argument = transport_pexp v arg_ty a1 input_eq
                        (Var "weak-arg") in
                    let body_result = App (Var "weak-body", argument) in
                    let body_result = transport_pexp v a2 a output_eq body_result in
                    recursive_call a body_result))))
          in
          apps (tyapps match_abs [v; arrow arg_ty a; pexp_ty v a])
            [evaluated_fn; default; when_abs])))
  in
  let f =
    Lam ("weak-self", eval_ty,
      TyLam ("WeakA", Star,
        Lam ("weak-expression", pexp_ty v (TVar "WeakA"),
          let a = TVar "WeakA" in
          let unchanged = Var "weak-expression" in
          let unchanged_handler = Lam ("weak-node", TApp (v, a), unchanged) in
          let abs_handler = TyLam ("WeakAbsA1", Star,
            TyLam ("WeakAbsA2", Star,
              Lam ("weak-abs-equality",
                eq_ty (arrow (TVar "WeakAbsA1") (TVar "WeakAbsA2")) a,
                Lam ("weak-abs-body",
                  arrow (pexp_ty v (TVar "WeakAbsA1"))
                    (pexp_ty v (TVar "WeakAbsA2")), unchanged))))
          in
          let tabs_handler = Lam ("weak-isAll", is_all_ty a,
            Lam ("weak-strip", strip_all_ty a,
              Lam ("weak-under", under_all_ty a,
                Lam ("weak-tabs-body", all_ty id_op (pexp_family v) a,
                  unchanged))))
          in
          let tapp_handler = TyLam ("WeakTAppIndex", Star,
            Lam ("weak-tapp-isAll", is_all_ty (TVar "WeakTAppIndex"),
              Lam ("weak-inst", inst_ty (TVar "WeakTAppIndex") a,
                Lam ("weak-tapp-body", pexp_ty v (TVar "WeakTAppIndex"),
                  let b = TVar "WeakTAppIndex" in
                  let evaluated = recursive_call b (Var "weak-tapp-body") in
                  let default = make_tapp v b a (Var "weak-tapp-isAll")
                      (Var "weak-inst") evaluated in
                  let when_tabs =
                    Lam ("weak-isAll", is_all_ty b,
                      Lam ("weak-strip", strip_all_ty b,
                        Lam ("weak-under", under_all_ty b,
                          Lam ("weak-tabs-body", all_ty id_op (pexp_family v) b,
                            let instantiated =
                              App (TyApp (Var "weak-inst", pexp_family v),
                                Var "weak-tabs-body")
                            in
                            recursive_call a instantiated))))
                  in
                  apps (tyapps match_t_abs [v; b; pexp_ty v a])
                    [evaluated; default; when_tabs]))))
          in
          let fold_handler = TyLam ("WeakFoldF", kmuop,
            TyLam ("WeakFoldA", Star,
              Lam ("weak-fold-equality",
                eq_ty (TMu (TVar "WeakFoldF", TVar "WeakFoldA")) a,
                Lam ("weak-fold-body", pexp_ty v
                  (mu_unfolded (TVar "WeakFoldF") (TVar "WeakFoldA")),
                  unchanged))))
          in
          let unfold_handler = TyLam ("WeakUnfoldF", kmuop,
            TyLam ("WeakUnfoldA", Star,
              Lam ("weak-unfold-equality",
                eq_ty (mu_unfolded (TVar "WeakUnfoldF") (TVar "WeakUnfoldA")) a,
                Lam ("weak-unfold-body", pexp_ty v
                  (TMu (TVar "WeakUnfoldF", TVar "WeakUnfoldA")),
                  let f = TVar "WeakUnfoldF" and b = TVar "WeakUnfoldA" in
                  let recursive = TMu (f, b) in
                  let recursive_body_type = mu_unfolded f b in
                  let evaluated = recursive_call recursive
                      (Var "weak-unfold-body") in
                  let default = transport_pexp v recursive_body_type a
                      (Var "weak-unfold-equality")
                      (make_unfold v f b evaluated) in
                  let when_fold = TyLam ("WeakFoldF", kmuop,
                    TyLam ("WeakFoldA", Star,
                      Lam ("weak-fold-equality",
                        eq_ty (TMu (TVar "WeakFoldF", TVar "WeakFoldA"))
                          recursive,
                        Lam ("weak-fold-body", pexp_ty v
                          (mu_unfolded (TVar "WeakFoldF") (TVar "WeakFoldA")),
                          let fold_f = TVar "WeakFoldF" in
                          let fold_a = TVar "WeakFoldA" in
                          let source_type = mu_unfolded fold_f fold_a in
                          let unfolded_equality =
                            apps (tyapps eq_unfold [fold_f; fold_a; f; b])
                              [Var "weak-fold-equality"]
                          in
                          let composed_equality =
                            apps (tyapps eq_trans
                              [source_type; recursive_body_type; a])
                              [unfolded_equality; Var "weak-unfold-equality"]
                          in
                          let transported = transport_pexp v source_type a
                              composed_equality (Var "weak-fold-body") in
                          recursive_call a transported))))
                  in
                  apps (tyapps match_fold [v; recursive; pexp_ty v a])
                    [evaluated; default; when_fold]))))
          in
          let handlers =
            [unchanged_handler; abs_handler; function_application_handler a;
             tabs_handler; tapp_handler; fold_handler; unfold_handler]
          in
          let matcher = App (TyApp (TyApp (match_exp, v), a), unchanged) in
          apps (TyApp (matcher, pexp_ty v a)) handlers)))
  in
  Parser.fix_term eval_ty f

let weak_head_program =
  TyLam ("WeakProgramV", kstarfun,
    weak_head_v (TVar "WeakProgramV"))

let weak_head =
  TyLam ("WeakProgramA", Star,
    Lam ("weak-program-input", exp_ty (TVar "WeakProgramA"),
      TyLam ("WeakProgramV", kstarfun,
        let v = TVar "WeakProgramV" and a = TVar "WeakProgramA" in
        let input = TyApp (Var "weak-program-input", v) in
        let evaluator = TyApp (weak_head_program, v) in
        App (TyApp (evaluator, a), input))))

(* A typed, object-language let builder. It lowers a represented rhs and a
   represented continuation to application of a represented abstraction. *)
let let_exp =
  TyLam ("A", Star,
    TyLam ("B", Star,
      Lam ("rhs", exp_ty (TVar "A"),
        Lam ("body",
          Forall ("V", kstarfun,
            arrow (pexp_ty (TVar "V") (TVar "A"))
              (pexp_ty (TVar "V") (TVar "B"))),
          TyLam ("V", kstarfun,
            let v = TVar "V" and a = TVar "A" and b = TVar "B" in
            let rhs = TyApp (Var "rhs", v) in
            let body = TyApp (Var "body", v) in
            make_app v a b (make_abs v a b body) rhs)))))

(* Church encoding of the single surface form [let]. Both its constructor and
   expander are ordinary object-language terms. The node stores typed core
   data; source names and parsing remain part of the OCaml bridge. *)
let let_body_ty a b =
  Forall ("LetV", kstarfun,
    arrow (pexp_ty (TVar "LetV") a) (pexp_ty (TVar "LetV") b))

let let_syntax_ty a b =
  Forall ("LetResult", Star,
    arrow (arrow (exp_ty a) (arrow (let_body_ty a b) (TVar "LetResult")))
      (TVar "LetResult"))

let make_let_syntax =
  TyLam ("A", Star,
    TyLam ("B", Star,
      Lam ("rhs", exp_ty (TVar "A"),
        Lam ("body", let_body_ty (TVar "A") (TVar "B"),
          TyLam ("LetResult", Star,
            Lam ("onLet",
              arrow (exp_ty (TVar "A"))
                (arrow (let_body_ty (TVar "A") (TVar "B"))
                  (TVar "LetResult")),
              apps (Var "onLet") [Var "rhs"; Var "body"]))))))

let expand_let_syntax =
  TyLam ("A", Star,
    TyLam ("B", Star,
      Lam ("node", let_syntax_ty (TVar "A") (TVar "B"),
        let a = TVar "A" and b = TVar "B" in
        let on_let = Lam ("rhs", exp_ty a,
          Lam ("body", let_body_ty a b,
            apps (TyApp (TyApp (let_exp, a), b)) [Var "rhs"; Var "body"])) in
        App (TyApp (Var "node", exp_ty b), on_let))))

(* A second library-defined syntax node and expander. [if] stores typed Exp
   operands; its expander instantiates the Church boolean and emits an Exp. *)
let if_syntax_ty a =
  Forall ("IfResult", Star,
    arrow (arrow (exp_ty bool_ty)
      (arrow (exp_ty a) (arrow (exp_ty a) (TVar "IfResult"))))
      (TVar "IfResult"))

let make_if_syntax =
  TyLam ("IfA", Star,
    Lam ("if-condition", exp_ty bool_ty,
      Lam ("if-then", exp_ty (TVar "IfA"),
        Lam ("if-else", exp_ty (TVar "IfA"),
          TyLam ("IfResult", Star,
            Lam ("on-if",
              arrow (exp_ty bool_ty)
                (arrow (exp_ty (TVar "IfA"))
                  (arrow (exp_ty (TVar "IfA")) (TVar "IfResult"))),
              apps (Var "on-if")
                [Var "if-condition"; Var "if-then"; Var "if-else"]))))))

let if_exp =
  TyLam ("IfExpandA", Star,
    Lam ("if-cond-exp", exp_ty bool_ty,
      Lam ("if-then-exp", exp_ty (TVar "IfExpandA"),
        Lam ("if-else-exp", exp_ty (TVar "IfExpandA"),
          TyLam ("IfExpandV", kstarfun,
            let a = TVar "IfExpandA" and v = TVar "IfExpandV" in
            let cond = TyApp (Var "if-cond-exp", v) in
            let then_branch = TyApp (Var "if-then-exp", v) in
            let else_branch = TyApp (Var "if-else-exp", v) in
            let choose = make_tapp v bool_ty (arrow a (arrow a a))
                (is_all_term bool_ty) (inst_term bool_ty a) cond in
            let choose_then = make_app v a (arrow a a) choose then_branch in
            make_app v a a choose_then else_branch)))))

let expand_if_syntax =
  TyLam ("IfExpandSyntaxA", Star,
    Lam ("if-syntax-node", if_syntax_ty (TVar "IfExpandSyntaxA"),
      let a = TVar "IfExpandSyntaxA" in
      let on_if = Lam ("if-cond", exp_ty bool_ty,
        Lam ("if-then", exp_ty a,
          Lam ("if-else", exp_ty a,
            apps (tyapps if_exp [a])
              [Var "if-cond"; Var "if-then"; Var "if-else"]))) in
      App (TyApp (Var "if-syntax-node", exp_ty a), on_if)))

(* A library-level [when] expander composed from the existing object-language
   [if] syntax expander. The bootstrap supplies the quotation for its default
   false branch; the composition itself runs as an Fωμi term. *)
let when_expander =
  let default_false = quote_exp (bool_term false) in
  Lam ("when-condition", exp_ty bool_ty,
    Lam ("when-body", exp_ty bool_ty,
      let syntax = apps (TyApp (make_if_syntax, bool_ty))
          [Var "when-condition"; Var "when-body"; default_false] in
      App (TyApp (expand_if_syntax, bool_ty), syntax)))

let is_abs_at v a representation =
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
  let tabs_handler = Lam ("isAll", is_all_ty a,
    Lam ("stripAll", strip_all_ty a,
      Lam ("underAll", under_all_ty a,
        Lam ("body", all_ty id_op (pexp_family v) a, bool_term true))))
  in
  let tapp_handler = TyLam ("TAppIndex", Star,
    Lam ("isAll", is_all_ty (TVar "TAppIndex"),
      Lam ("inst", inst_ty (TVar "TAppIndex") a,
        Lam ("body", pexp_ty v (TVar "TAppIndex"), bool_term false))))
  in
  let fold_handler = TyLam ("FoldF", kmuop,
    TyLam ("FoldA", Star,
      Lam ("equality", eq_ty (TMu (TVar "FoldF", TVar "FoldA")) a,
        Lam ("body", pexp_ty v (mu_unfolded (TVar "FoldF") (TVar "FoldA")),
          bool_term false))))
  in
  let unfold_handler = TyLam ("UnfoldF", kmuop,
    TyLam ("UnfoldA", Star,
      Lam ("equality", eq_ty (mu_unfolded (TVar "UnfoldF") (TVar "UnfoldA")) a,
        Lam ("body", pexp_ty v (TMu (TVar "UnfoldF", TVar "UnfoldA")),
          bool_term false))))
  in
  apps (TyApp (App (TyApp (TyApp (match_exp, v), a), representation), bool_ty))
    [var_handler; abs_handler; app_handler; tabs_handler;
     tapp_handler; fold_handler; unfold_handler]

let is_app_at v a representation =
  let no = bool_term false and yes = bool_term true in
  let var_handler = Lam ("app-test-var", TApp (v, a), no) in
  let abs_handler = TyLam ("AppTestA1", Star,
    TyLam ("AppTestA2", Star,
      Lam ("app-test-eq",
        eq_ty (arrow (TVar "AppTestA1") (TVar "AppTestA2")) a,
        Lam ("app-test-body",
          arrow (pexp_ty v (TVar "AppTestA1"))
            (pexp_ty v (TVar "AppTestA2")), no)))) in
  let app_handler = TyLam ("AppTestB", Star,
    Lam ("app-test-fn", pexp_ty v (arrow (TVar "AppTestB") a),
      Lam ("app-test-arg", pexp_ty v (TVar "AppTestB"), yes))) in
  let tabs_handler = Lam ("app-test-is-all", is_all_ty a,
    Lam ("app-test-strip", strip_all_ty a,
      Lam ("app-test-under", under_all_ty a,
        Lam ("app-test-tabs-body", all_ty id_op (pexp_family v) a, no)))) in
  let tapp_handler = TyLam ("AppTestTApp", Star,
    Lam ("app-test-tapp-is-all", is_all_ty (TVar "AppTestTApp"),
      Lam ("app-test-inst", inst_ty (TVar "AppTestTApp") a,
        Lam ("app-test-tapp-body", pexp_ty v (TVar "AppTestTApp"), no)))) in
  let fold_handler = TyLam ("AppTestFoldF", kmuop,
    TyLam ("AppTestFoldA", Star,
      Lam ("app-test-fold-eq",
        eq_ty (TMu (TVar "AppTestFoldF", TVar "AppTestFoldA")) a,
        Lam ("app-test-fold-body",
          pexp_ty v
            (mu_unfolded (TVar "AppTestFoldF") (TVar "AppTestFoldA")),
          no)))) in
  let unfold_handler = TyLam ("AppTestUnfoldF", kmuop,
    TyLam ("AppTestUnfoldA", Star,
      Lam ("app-test-unfold-eq",
        eq_ty
          (mu_unfolded (TVar "AppTestUnfoldF") (TVar "AppTestUnfoldA")) a,
        Lam ("app-test-unfold-body",
          pexp_ty v (TMu (TVar "AppTestUnfoldF", TVar "AppTestUnfoldA")),
          no)))) in
  let matcher = App (TyApp (TyApp (match_exp, v), a), representation) in
  apps (TyApp (matcher, bool_ty))
    [var_handler; abs_handler; app_handler; tabs_handler;
     tapp_handler; fold_handler; unfold_handler]

let is_abs =
  let v = TLam ("X", Star, bool_ty) in
  TyLam ("A", Star,
    Lam ("expression", exp_ty (TVar "A"),
      is_abs_at v (TVar "A") (TyApp (Var "expression", v))))

let () =
  let check label term =
    try Calculus.type_of [] [] term with
    | Calculus.Error message -> prerr_endline (label ^ ": " ^ message); exit 1
  in
  let base = bool_ty in
  let fn_type = arrow base base in
  List.iter (fun kind ->
    if Calculus.kind_of [] (kind_inhabitant kind) <> kind then
      failwith ("kind inhabitant has the wrong kind for " ^ string_of_kind kind))
    [Star; kstarfun; KArrow (kstarfun, kstarfun); KArrow (kmuop, Star)];
  ignore (check "Church pair constructor" pair_constructor);
  ignore (check "Church pair first projection" (pair_project true));
  ignore (check "Church pair second projection" (pair_project false));
  let pair_value =
    apps (tyapps pair_constructor [base; base]) [bool_term true; bool_term false]
  in
  let first_value = App (tyapps (pair_project true) [base; base], pair_value) in
  let second_value = App (tyapps (pair_project false) [base; base], pair_value) in
  if not (Calculus.type_equal (check "Church pair type" pair_value) (pair_ty base base)) then
    failwith "Church pair constructor has the wrong library type";
  if Quotation.quote (Calculus.eval first_value) <> Quotation.quote (bool_term true) then
    failwith "Church pair first projection returned the wrong component";
  if Quotation.quote (Calculus.eval second_value) <> Quotation.quote (bool_term false) then
    failwith "Church pair second projection returned the wrong component";
  ignore (check "iso-recursive Maybe constructor" maybe_just);
  ignore (check "iso-recursive Maybe empty constructor" maybe_nothing);
  ignore (check "iso-recursive Maybe eliminator" maybe_case);
  let some_true = App (TyApp (maybe_just, base), bool_term true) in
  let no_bool = TyApp (maybe_nothing, base) in
  if not (Calculus.type_equal (check "Maybe Just type" some_true) (maybe_ty base)) ||
     not (Calculus.type_equal (check "Maybe Nothing type" no_bool) (maybe_ty base)) then
    failwith "Maybe constructor has the wrong recursive type";
  let inspect_some = apps (tyapps maybe_case [base; bool_ty])
      [some_true; Lam ("some-payload", base, Var "some-payload"); bool_term false] in
  let inspect_none = apps (tyapps maybe_case [base; bool_ty])
      [no_bool; Lam ("none-payload", base, bool_term true); bool_term false] in
  if Quotation.quote (Calculus.eval inspect_some) <> Quotation.quote (bool_term true) then
    failwith "Maybe eliminator failed to select the Just branch";
  if Quotation.quote (Calculus.eval inspect_none) <> Quotation.quote (bool_term false) then
    failwith "Maybe eliminator failed to select the Nothing branch";
  ignore (check "recursive List empty constructor" list_nil);
  ignore (check "recursive List cons constructor" list_cons);
  ignore (check "recursive List one-layer eliminator" list_case);
  let empty_list = TyApp (list_nil, base) in
  let nonempty_list = apps (TyApp (list_cons, base))
      [bool_term true; empty_list] in
  if not (Calculus.type_equal (check "List nil type" empty_list) (list_ty base)) ||
     not (Calculus.type_equal (check "List cons type" nonempty_list) (list_ty base)) then
    failwith "List constructors have the wrong recursive type";
  let on_list_cons = Lam ("list-item", base,
    Lam ("list-rest", list_ty base, Var "list-item")) in
  let inspect_nonempty = apps (tyapps list_case [base; bool_ty])
      [nonempty_list; on_list_cons; bool_term false] in
  let inspect_empty = apps (tyapps list_case [base; bool_ty])
      [empty_list; on_list_cons; bool_term false] in
  if Quotation.quote (Calculus.eval inspect_nonempty) <>
       Quotation.quote (bool_term true) then
    failwith "List eliminator failed to expose the cons case";
  if Quotation.quote (Calculus.eval inspect_empty) <>
       Quotation.quote (bool_term false) then
    failwith "List eliminator failed to select the nil case";
  ignore (check "object-language matchTAbs" match_t_abs);
  ignore (check "object-language matchFold" match_fold);
  ignore (check "object-language recursive weak-head evaluator" weak_head);
  ignore (check "object-language eqApp" eq_app);
  ignore (check "object-language eqSym" eq_sym);
  ignore (check "object-language eqTrans" eq_trans);
  ignore (check "object-language arrL" arr_left);
  ignore (check "object-language arrR" arr_right);
  ignore (check "object-language eqUnfold" eq_unfold);
  ignore (check "object-language recursive-body transport" transport_unfolded_pexp_term);
  ignore (check "object-language represented beta step" beta_step);
  if not (Calculus.type_equal
      (Calculus.normalize (TApp (arr_left_operator, arrow base fn_type))) base) then
    failwith "arrL type operator did not select an arrow domain";
  if not (Calculus.type_equal
      (Calculus.normalize (TApp (arr_right_operator, arrow base fn_type))) fn_type) then
    failwith "arrR type operator did not select an arrow codomain";
  let arr_l_refl = apps (tyapps arr_left [base; fn_type; base; fn_type])
      [refl (arrow base fn_type)] in
  let arr_r_refl = apps (tyapps arr_right [base; fn_type; base; fn_type])
      [refl (arrow base fn_type)] in
  let trans_refl =
    apps (tyapps eq_trans [base; base; base]) [refl base; refl base]
  in
  if not (Calculus.type_equal
      (Calculus.type_of [] [] arr_l_refl)
      (Calculus.type_of [] [] (refl base))) then
    failwith "arrL did not produce evidence at the projected domain equality";
  if not (Calculus.type_equal
      (Calculus.type_of [] [] arr_r_refl)
      (Calculus.type_of [] [] (refl fn_type))) then
    failwith "arrR did not produce evidence at the projected codomain equality";
  if not (Calculus.type_equal (Calculus.type_of [] [] trans_refl)
      (Calculus.type_of [] [] (refl base))) then
    failwith "eqTrans did not produce evidence at the composed equality index";
  ignore (check "object-language matchExp" match_exp);
  ignore (check "object-language matchAbs" match_abs);
  ignore (check "object-language typed let" let_exp);
  ignore (check "object-language typed application elaborator" typed_apply_exp);
  ignore (check "object-language let syntax constructor" make_let_syntax);
  ignore (check "object-language let syntax expander" expand_let_syntax);
  ignore (check "object-language conditional expander" if_exp);
  ignore (check "object-language conditional syntax constructor" make_if_syntax);
  ignore (check "object-language conditional syntax expander" expand_if_syntax);
  ignore (check "object-language when expander composed from if" when_expander);
  let source_identity = Lam ("apply-source-x", bool_ty, Var "apply-source-x") in
  let source_true = bool_term true in
  let forged_quote_index_rejected =
    try
      ensure_exp_index [] bool_ty (quote_exp source_identity);
      false
    with Failure message ->
      message = "quotation produced an Exp value at the wrong type index"
  in
  if not forged_quote_index_rejected then
    failwith "quotation index guard accepted a representation at the wrong index";
  let open_source_context = ["open-function", fn_type] in
  let open_source_term =
    Lam ("open-argument", base,
      App (Var "open-function", Var "open-argument"))
  in
  let open_quotation = quote_exp_in_context open_source_context open_source_term in
  let open_quotation_type = exp_in_context_ty open_source_context fn_type in
  if not (Calculus.type_equal open_quotation_type
      (check "open typed quotation" open_quotation)) then
    failwith "open quotation has an unexpected context or result index";
  let open_variable_family = constant_op bool_ty in
  let open_quotation_body =
    App (TyApp (open_quotation, open_variable_family), bool_term true)
  in
  let open_quotation_classification =
    is_abs_at open_variable_family fn_type open_quotation_body
  in
  if Calculus.eval open_quotation_classification <> bool_term true then
    failwith "object-language isAbs failed on a contextual open-term quotation";
  let typed_application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
      [quote_exp source_identity; quote_exp source_true] in
  if not (Calculus.type_equal (check "typed application expansion" typed_application)
      (exp_ty bool_ty)) then
    failwith "typed application elaborator changed the result index";
  let expected_application = quote_exp (App (source_identity, source_true)) in
  if not (quotation_alpha_equal (Calculus.eval typed_application)
      (Calculus.eval expected_application)) then
    failwith "typed application elaborator emitted the wrong represented application";
  let ill_typed_application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
      [quote_exp source_identity; quote_exp source_identity] in
  let rejected_wrong_index =
    try ignore (Calculus.type_of [] [] ill_typed_application); false
    with Calculus.Error _ -> true
  in
  if not rejected_wrong_index then
    failwith "typed application elaborator accepted an argument at the wrong index";
  let read_file path =
    let channel = open_in path in
    let contents = really_input_string channel (in_channel_length channel) in
    close_in channel;
    contents
  in
  let run_surface_let path =
    let syntax = Parser.parse (read_file path) in
    let host_expansion = Parser.term syntax in
    let binder, annotation, rhs_syntax, body_syntax =
      match syntax with
      | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
          binder, annotation, rhs, body
      | _ -> failwith (path ^ ": expected a let binding")
    in
    let a = Parser.ty annotation in
    let rhs = Parser.term rhs_syntax in
    let rhs_ty = Calculus.type_of [] [] rhs in
    if not (Calculus.type_equal a rhs_ty) then
      failwith (path ^ ": annotation disagrees with rhs type");
    let b, continuation = match body_syntax with
      | EAtom name when name = binder ->
          a, TyLam ("V", kstarfun,
            Lam ("let-bound", pexp_ty (TVar "V") a, Var "let-bound"))
      | EList [EAtom "app"; EAtom fn; arg_syntax] when fn = binder ->
          (match Calculus.normalize rhs_ty with
           | Arrow (arg_ty, result_ty) ->
               let arg = Parser.term arg_syntax in
               let arg_actual = Calculus.type_of [] [] arg in
               if not (Calculus.type_equal arg_ty arg_actual) then
                 failwith (path ^ ": let body argument has the wrong type");
               let arg_repr = quote_exp arg in
               result_ty,
               TyLam ("V", kstarfun,
                 Lam ("let-function", pexp_ty (TVar "V") a,
                   make_app (TVar "V") arg_ty result_ty (Var "let-function")
                     (TyApp (arg_repr, TVar "V"))))
           | _ -> failwith (path ^ ": application body requires a function rhs"))
      | EList [EAtom "lam"; EList [EAtom y; y_annotation];
          EList [EAtom "app"; EAtom fn; EAtom argument]]
        when fn = binder && argument = y ->
          (match Calculus.normalize rhs_ty with
           | Arrow (arg_ty, result_ty) ->
               let y_ty = Parser.ty y_annotation in
               if not (Calculus.type_equal y_ty arg_ty) then
                 failwith (path ^ ": lambda parameter type disagrees with let function");
               Arrow (y_ty, result_ty),
               TyLam ("V", kstarfun,
                 Lam ("let-function", pexp_ty (TVar "V") a,
                   make_abs (TVar "V") y_ty result_ty
                     (Lam (y, pexp_ty (TVar "V") y_ty,
                       make_app (TVar "V") arg_ty result_ty
                         (Var "let-function") (Var y)))))
           | _ -> failwith (path ^ ": lambda application body requires a function rhs"))
      | EList [EAtom "lam"; EList [EAtom y; y_annotation]; EAtom body]
        when y = binder && body = y ->
          let y_ty = Parser.ty y_annotation in
          Arrow (y_ty, y_ty),
          TyLam ("V", kstarfun,
            Lam ("shadowed-let", pexp_ty (TVar "V") a,
              make_abs (TVar "V") y_ty y_ty
                (Lam (y, pexp_ty (TVar "V") y_ty, Var y))))
      | _ -> failwith (path ^ ": unsupported let body in this bootstrap bridge")
    in
    let rhs_repr = quote_exp rhs in
    let object_syntax =
      apps (TyApp (TyApp (make_let_syntax, a), b)) [rhs_repr; continuation]
    in
    let object_expansion =
      App (TyApp (TyApp (expand_let_syntax, a), b), object_syntax)
    in
    if not (Calculus.type_equal (check (path ^ " object-language expansion")
        object_expansion) (exp_ty b)) then
      failwith (path ^ ": object-language macro changed the result type");
    let expected_repr = quote_exp host_expansion in
    if Quotation.quote (Calculus.eval object_expansion) <>
       Quotation.quote (Calculus.eval expected_repr) then
      failwith (path ^ ": object-language expansion disagrees with host desugaring")
  in
  run_surface_let "examples/let-identity.fw";
  run_surface_let "examples/let-apply.fw";
  run_surface_let "examples/let-lambda-call.fw";
  run_surface_let "examples/let-lambda-apply.fw";
  let run_surface_if path =
    let syntax = Parser.parse (read_file path) in
    let condition_syntax, then_syntax, else_syntax = match syntax with
      | EList [EAtom "if"; condition; yes; no] -> condition, yes, no
      | _ -> failwith (path ^ ": expected an if form")
    in
    let condition = Parser.term condition_syntax in
    let yes = Parser.term then_syntax and no = Parser.term else_syntax in
    let condition_ty = Calculus.type_of [] [] condition in
    if not (Calculus.type_equal condition_ty bool_ty) then
      failwith (path ^ ": if condition must have type Bool");
    let result_ty = Calculus.type_of [] [] yes in
    if not (Calculus.type_equal result_ty (Calculus.type_of [] [] no)) then
      failwith (path ^ ": if branches must have the same type");
    let quoted_condition = quote_exp condition
    and quoted_yes = quote_exp yes
    and quoted_no = quote_exp no in
    let syntax_node = apps (TyApp (make_if_syntax, result_ty))
        [quoted_condition; quoted_yes; quoted_no] in
    let expansion = App (TyApp (expand_if_syntax, result_ty), syntax_node) in
    if not (Calculus.type_equal (check (path ^ " object expansion") expansion)
        (exp_ty result_ty)) then
      failwith (path ^ ": object-language expansion changed the result type");
    let explicit_core = App (App (TyApp (condition, result_ty), yes), no) in
    let expected = quote_exp explicit_core in
    if not (quotation_alpha_equal (Calculus.eval expansion)
        (Calculus.eval expected)) then
      failwith (path ^ ": object-language expansion differs from explicit core");
    let expected_value = if path = "examples/if-true.fw" then yes else no in
    if not (Quotation.quote (Calculus.eval explicit_core) =
        Quotation.quote (Calculus.eval expected_value)) then
      failwith (path ^ ": explicit conditional core evaluates incorrectly")
  in
  run_surface_if "examples/if-true.fw";
  run_surface_if "examples/if-false.fw";
  let run_surface_when path =
    let syntax = Parser.parse (read_file path) in
    let condition_syntax, body_syntax = match syntax with
      | EList [EAtom "when"; condition; body] -> condition, body
      | _ -> failwith (path ^ ": expected a when form")
    in
    let condition = Parser.term condition_syntax
    and body = Parser.term body_syntax in
    if not (Calculus.type_equal (Calculus.type_of [] [] condition) bool_ty) then
      failwith (path ^ ": when condition must have type Bool");
    if not (Calculus.type_equal (Calculus.type_of [] [] body) bool_ty) then
      failwith (path ^ ": when body must have type Bool");
    let expansion = apps when_expander [quote_exp condition; quote_exp body] in
    if not (Calculus.type_equal (check (path ^ " object expansion") expansion)
        (exp_ty bool_ty)) then
      failwith (path ^ ": object-language when expansion changed the result type");
    let explicit_core = App
        (App (TyApp (condition, bool_ty), body), bool_term false) in
    if not (quotation_alpha_equal (Calculus.eval expansion)
        (Calculus.eval (quote_exp explicit_core))) then
      failwith (path ^ ": when expansion differs from its if desugaring");
    let expected = if path = "examples/when-true.fw" then body else bool_term false in
    if not (quotation_alpha_equal (Calculus.eval explicit_core)
        (Calculus.eval expected)) then
      failwith (path ^ ": when desugaring evaluates incorrectly")
  in
  run_surface_when "examples/when-true.fw";
  run_surface_when "examples/when-false.fw";
  let rejects_bad_if path expected =
    try run_surface_if path; false with Failure message -> message = path ^ expected
  in
  if not (rejects_bad_if "examples/bad-if-condition.fw"
      ": if condition must have type Bool") then
    failwith "conditional bridge accepted a non-boolean condition";
  if not (rejects_bad_if "examples/bad-if-branches.fw"
      ": if branches must have the same type") then
    failwith "conditional bridge accepted branches with different types";
  let rejected_bad_let =
    try
      run_surface_let "examples/bad-let-application.fw";
      false
    with Failure message ->
      message = "examples/bad-let-application.fw: application body requires a function rhs"
  in
  if not rejected_bad_let then
    failwith "typed let bridge accepted an application of a non-function binding";
  let v_bool = TLam ("X", Star, bool_ty) in
  let check_weak_head_retains label a represented =
    let evaluated =
      Calculus.eval_weak_head
        (App (TyApp (TyApp (weak_head_program, v_bool), a), represented))
    in
    let expected = Calculus.eval_weak_head represented in
    if not (quotation_alpha_equal evaluated expected) then
      failwith ("weakHeadV changed a retained " ^ label ^ " node")
  in
  let weak_variable = make_var v_bool base (bool_term true) in
  let weak_abstraction =
    make_abs v_bool base base
      (Lam ("weak-retained-x", pexp_ty v_bool base, Var "weak-retained-x"))
  in
  let weak_poly_type = Forall ("WeakTypeX", Star, fn_type) in
  let weak_type_abstraction =
    make_tabs v_bool weak_poly_type
      (is_all_term weak_poly_type)
      (strip_all_term weak_poly_type)
      (under_all_term weak_poly_type)
      (TyLam ("WeakTypeX", Star,
        make_var v_bool fn_type (bool_term true)))
  in
  let weak_fold_family =
    TLam ("WeakFoldArg", kstarfun,
      TLam ("WeakFoldIndex", Star, fn_type))
  in
  let weak_fold =
    make_fold v_bool weak_fold_family base
      (make_var v_bool fn_type (bool_term true))
  in
  check_weak_head_retains "variable" base weak_variable;
  check_weak_head_retains "abstraction" fn_type weak_abstraction;
  check_weak_head_retains "type abstraction" weak_poly_type weak_type_abstraction;
  check_weak_head_retains "fold" (TMu (weak_fold_family, base)) weak_fold;
  let weak_neutral_fn = make_var v_bool fn_type (bool_term true) in
  let weak_neutral_arg = make_var v_bool base (bool_term false) in
  let weak_neutral_application =
    make_app v_bool base base weak_neutral_fn weak_neutral_arg
  in
  let weak_neutral_result =
    Calculus.eval_weak_head
      (App
        (TyApp (TyApp (weak_head_program, v_bool), base),
          weak_neutral_application))
  in
  if Calculus.eval_weak_head
       (is_app_at v_bool base weak_neutral_result) <> bool_term true then
    failwith "weakHeadV did not preserve a non-redex application";
  let poly_type = Forall ("PolyX", Star, fn_type) in
  if Calculus.type_equal
       (Forall ("X", Star, TVar "B")) (Forall ("B", Star, TVar "B")) then
    failwith "alpha-equivalence confused a free variable with a bound variable";
  if not (Calculus.type_equal
       (Forall ("X", Star, Forall ("X", Star, TVar "X")))
       (Forall ("A", Star, Forall ("B", Star, TVar "B")))) then
    failwith "alpha-equivalence failed under nested shadowing";
  if Calculus.kind_of [] (TApp (TMuOp, pexp_f v_bool)) <> kstarfun then
    failwith "mu type-family operator has an unexpected kind";
  let source_identity = Lam ("SourceX", base, Var "SourceX") in
  let quoted_identity = quote_exp source_identity in
  let source_identity_ty = Calculus.type_of [] [] source_identity in
  if not (Calculus.type_equal (exp_ty source_identity_ty)
      (check "quoted term abstraction" quoted_identity)) then
    failwith "quotation changed the term-abstraction type";
  if Calculus.eval (apps (TyApp (is_abs, source_identity_ty)) [quoted_identity])
     <> bool_term true then
    failwith "quoted term abstraction was not recognized by isAbs";
  let source_true = bool_term true in
  let quoted_true = quote_exp source_true in
  let represented_identity_application =
    quote_exp (App (source_identity, source_true))
  in
  let weak_identity_application =
    App (TyApp (weak_head, base), represented_identity_application)
  in
  if not (Calculus.type_equal (check "weak-head identity result" weak_identity_application)
      (exp_ty base)) then
    failwith "weak-head evaluation changed the application result index";
  let weak_identity_result = Calculus.eval_weak_head weak_identity_application in
  let classify_exp a represented = apps (TyApp (is_abs, a)) [represented] in
  if Calculus.eval_weak_head (classify_exp base weak_identity_result) <> bool_term true then
    failwith "weak-head evaluator did not expose the returned type abstraction";
  if Calculus.eval_weak_head (classify_exp base represented_identity_application) <> bool_term false then
    failwith "weak-head evaluator input was not an application representation";
  let represented_type_abstraction =
    TyLam ("V", kstarfun,
      make_tabs (TVar "V") poly_type (is_all_term poly_type)
        (strip_all_term poly_type) (under_all_term poly_type)
        (TyLam ("PolyX", Star, identity_repr (TVar "V") base)))
  in
  let tabs_handler = Lam ("tabs-isAll", is_all_ty poly_type,
    Lam ("tabs-strip", strip_all_ty poly_type,
      Lam ("tabs-under", under_all_ty poly_type,
        Lam ("tabs-body", all_ty id_op (pexp_family v_bool) poly_type,
          bool_term true))))
  in
  let match_tabs = apps
      (tyapps match_t_abs [v_bool; poly_type; bool_ty])
      [TyApp (represented_type_abstraction, v_bool); bool_term false; tabs_handler]
  in
  if Calculus.eval_weak_head match_tabs <> bool_term true then
    failwith "matchTAbs did not select a represented type abstraction";
  let source_polymorphic_identity =
    TyLam ("WeakPolyX", Star, source_identity)
  in
  let source_type_application = TyApp (source_polymorphic_identity, base) in
  let represented_type_application = quote_exp source_type_application in
  let weak_type_application_raw =
    apps (TyApp (weak_head_v v_bool, fn_type))
      [TyApp (represented_type_application, v_bool)]
  in
  let match_abs_true = TyLam ("AbsTestA1", Star,
    TyLam ("AbsTestA2", Star,
      Lam ("abs-test-eq",
        eq_ty (arrow (TVar "AbsTestA1") (TVar "AbsTestA2")) fn_type,
        Lam ("abs-test-body",
          arrow (pexp_ty v_bool (TVar "AbsTestA1"))
            (pexp_ty v_bool (TVar "AbsTestA2")), bool_term true))))
  in
  let weak_type_application_raw_result = Calculus.eval_weak_head weak_type_application_raw in
  let classify_abs_raw = apps
      (tyapps match_abs [v_bool; fn_type; bool_ty])
      [weak_type_application_raw_result; bool_term false; match_abs_true]
  in
  if Calculus.eval_weak_head classify_abs_raw <> bool_term true then
    failwith "weakHeadV did not reduce a represented type application to a term abstraction";
  let weak_type_application =
    App (TyApp (weak_head, fn_type), represented_type_application)
  in
  if not (Calculus.type_equal (check "weak-head type-application result"
      weak_type_application) (exp_ty fn_type)) then
    failwith "weak-head type application changed its result index";
  let weak_type_result = Calculus.eval_weak_head weak_type_application in
  if Calculus.eval_weak_head (classify_exp fn_type weak_type_result) <> bool_term true then
    failwith "weak-head evaluator did not instantiate a represented type abstraction";
  if Calculus.eval_weak_head (classify_exp fn_type represented_type_application) <> bool_term false then
    failwith "type-application input was not represented as an application";
  let beta_identity =
    apps (tyapps beta_step [v_bool; base; base])
      [TyApp (quoted_identity, v_bool); TyApp (quoted_true, v_bool)]
  in
  if not (Calculus.type_equal (check "represented beta result" beta_identity)
      (pexp_ty v_bool base)) then
    failwith "represented beta reduction changed the result type";
  if Quotation.quote (Calculus.eval beta_identity) <>
     Quotation.quote (Calculus.eval (TyApp (quoted_true, v_bool))) then
    failwith "object-language beta step did not reduce identity application";
  let source_constant =
    Lam ("ConstantX", base,
      Lam ("ConstantY", base, Var "ConstantX"))
  in
  let quoted_constant = quote_exp source_constant in
  let constant_beta =
    apps (tyapps beta_step [v_bool; base; fn_type])
      [TyApp (quoted_constant, v_bool); TyApp (quoted_true, v_bool)]
  in
  let expected_constant_result =
    quote_exp (Lam ("ExpectedY", base, source_true))
  in
  if not (Calculus.type_equal (check "represented constant beta result" constant_beta)
      (pexp_ty v_bool fn_type)) then
    failwith "represented constant beta reduction changed its result type";
  if Quotation.quote (Calculus.eval constant_beta) <>
     Quotation.quote (Calculus.eval (TyApp (expected_constant_result, v_bool))) then
    failwith "object-language beta step failed to substitute beneath an abstraction";
  let function_identity = Lam ("FunctionX", fn_type, Var "FunctionX") in
  let higher_identity =
    Lam ("HigherX", arrow fn_type fn_type, function_identity)
  in
  let nested_function = App (higher_identity, function_identity) in
  let nested_application = App (nested_function, source_identity) in
  let quoted_nested_function = quote_exp nested_function in
  let beta_fallback =
    apps (tyapps beta_step [v_bool; fn_type; fn_type])
      [TyApp (quoted_nested_function, v_bool); TyApp (quoted_identity, v_bool)]
  in
  let expected_fallback = quote_exp nested_application in
  if Quotation.quote (Calculus.eval beta_fallback) <>
     Quotation.quote (Calculus.eval (TyApp (expected_fallback, v_bool))) then
    failwith "represented beta step changed an application with a non-abstraction function";
  let let_body =
    TyLam ("V", kstarfun,
      Lam ("bound", pexp_ty (TVar "V") source_identity_ty, Var "bound"))
  in
  let expanded_let =
    apps (TyApp (TyApp (let_exp, source_identity_ty), source_identity_ty))
      [quoted_identity; let_body]
  in
  let expanded_let_ty = check "object-language let expansion" expanded_let in
  if not (Calculus.type_equal expanded_let_ty (exp_ty source_identity_ty)) then
    failwith "typed let expansion changed its result type";
  let expected_let =
    TyLam ("V", kstarfun,
      let v = TVar "V" in
      make_app v source_identity_ty source_identity_ty
        (make_abs v source_identity_ty source_identity_ty
          (Lam ("bound", pexp_ty v source_identity_ty, Var "bound")))
        (TyApp (quoted_identity, v)))
  in
  if Calculus.eval expanded_let <> Calculus.eval expected_let then
    failwith "typed let did not expand to application of an abstraction";
  if Calculus.eval (apps (TyApp (is_abs, source_identity_ty)) [expanded_let])
     <> bool_term false then
    failwith "typed let did not lower to an application node";
  let source_application = App (source_identity, bool_term true) in
  let quoted_application = quote_exp source_application in
  let source_application_ty = Calculus.type_of [] [] source_application in
  if not (Calculus.type_equal (exp_ty source_application_ty)
      (check "quoted term application" quoted_application)) then
    failwith "quotation changed the term-application type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_application_ty)) [quoted_application])
     <> bool_term false then
    failwith "quoted term application was not recognized by isAbs";
  let source_poly_identity =
    TyLam ("PolyType", Star,
      Lam ("x", TVar "PolyType", Var "x"))
  in
  let quoted_poly_identity = quote_exp source_poly_identity in
  let source_poly_identity_ty =
    Calculus.type_of [] [] source_poly_identity
  in
  if not (Calculus.type_equal (exp_ty source_poly_identity_ty)
      (check "quoted polymorphic identity" quoted_poly_identity)) then
    failwith "quotation changed the polymorphic identity type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_poly_identity_ty)) [quoted_poly_identity])
     <> bool_term true then
    failwith "quoted type abstraction was not recognized by isAbs";
  let source_higher_kind_identity =
    TyLam ("HigherKindF", kstarfun,
      Lam ("higher-kind-value",
        Forall ("HigherKindA", Star,
          TApp (TVar "HigherKindF", TVar "HigherKindA")),
        Var "higher-kind-value"))
  in
  let quoted_higher_kind_identity = quote_exp source_higher_kind_identity in
  let source_higher_kind_identity_ty =
    Calculus.type_of [] [] source_higher_kind_identity
  in
  if not (Calculus.type_equal (exp_ty source_higher_kind_identity_ty)
      (check "quoted higher-kinded type abstraction"
        quoted_higher_kind_identity)) then
    failwith "higher-kinded quotation changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_higher_kind_identity_ty))
         [quoted_higher_kind_identity]) <> bool_term true then
    failwith "higher-kinded type abstraction was not recognized by isAbs";
  let nested_higher_kind = KArrow (kstarfun, kstarfun) in
  let source_nested_higher_kind_identity =
    TyLam ("NestedHigherKindG", nested_higher_kind,
      Lam ("nested-higher-kind-value",
        Forall ("NestedHigherKindA", Star,
          TApp
            (TApp (TVar "NestedHigherKindG", id_op),
              TVar "NestedHigherKindA")),
        Var "nested-higher-kind-value"))
  in
  let quoted_nested_higher_kind_identity =
    quote_exp source_nested_higher_kind_identity
  in
  let source_nested_higher_kind_identity_ty =
    Calculus.type_of [] [] source_nested_higher_kind_identity
  in
  if not (Calculus.type_equal
      (exp_ty source_nested_higher_kind_identity_ty)
      (check "quoted nested higher-kinded type abstraction"
        quoted_nested_higher_kind_identity)) then
    failwith "nested higher-kinded quotation changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_nested_higher_kind_identity_ty))
         [quoted_nested_higher_kind_identity]) <> bool_term true then
    failwith "nested higher-kinded abstraction was not recognized by isAbs";
  let source_higher_kind_application =
    TyApp (source_higher_kind_identity, id_op)
  in
  let quoted_higher_kind_application =
    quote_exp source_higher_kind_application
  in
  let source_higher_kind_application_ty =
    Calculus.type_of [] [] source_higher_kind_application
  in
  if not (Calculus.type_equal (exp_ty source_higher_kind_application_ty)
      (check "quoted higher-kinded type application"
        quoted_higher_kind_application)) then
    failwith "higher-kinded type application changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_higher_kind_application_ty))
         [quoted_higher_kind_application]) <> bool_term false then
    failwith "higher-kinded type application was misclassified as an abstraction";
  let source_type_application = TyApp (source_poly_identity, base) in
  let quoted_type_application = quote_exp source_type_application in
  let source_type_application_ty =
    Calculus.type_of [] [] source_type_application
  in
  if not (Calculus.type_equal (exp_ty source_type_application_ty)
      (check "quoted type application" quoted_type_application)) then
    failwith "quotation changed the type-application type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_type_application_ty)) [quoted_type_application])
     <> bool_term false then
    failwith "quoted type application was not recognized by isAbs";
  ignore (check "variable constructor" (make_var v_bool base (bool_term true)));
  ignore (check "abstraction constructor"
    (make_abs v_bool base base
      (Lam ("x", pexp_ty v_bool base, Var "x"))));
  ignore (check "IsAll witness" (is_all_term poly_type));
  ignore (check "StripAll witness" (strip_all_term poly_type));
  ignore (check "UnderAll witness" (under_all_term poly_type));
  ignore (check "Inst witness" (inst_term poly_type fn_type));
  let abstraction = closed_identity_repr base in
  let nested_identity = closed_identity_repr fn_type in
  let application =
    TyLam ("V", kstarfun,
      make_app (TVar "V") fn_type fn_type
        (identity_repr (TVar "V") fn_type)
        (identity_repr (TVar "V") base))
  in
  let match_abs_handler =
    TyLam ("MatchA1", Star,
      TyLam ("MatchA2", Star,
        Lam ("eq", eq_ty
          (arrow (TVar "MatchA1") (TVar "MatchA2")) fn_type,
          Lam ("body", arrow
            (pexp_ty v_bool (TVar "MatchA1"))
            (pexp_ty v_bool (TVar "MatchA2")), bool_term true))))
  in
  let run_match_abs represented =
    let raw = TyApp (represented, v_bool) in
    let v_matcher = TyApp (match_abs, v_bool) in
    let a_matcher = TyApp (v_matcher, fn_type) in
    let result_matcher = TyApp (a_matcher, bool_ty) in
    let expression_matcher = App (result_matcher, raw) in
    ignore (check "matchAbs at V" v_matcher);
    ignore (check "matchAbs at result" result_matcher);
    ignore (check "matchAbs at expression" expression_matcher);
    let with_default = App (expression_matcher, bool_term false) in
    ignore (check "matchAbs at default" with_default);
    let application = App (with_default, match_abs_handler) in
    ignore (check "object-language matchAbs invocation" application);
    Calculus.eval application
  in
  if run_match_abs abstraction <> bool_term true then
    failwith "object-language matchAbs did not select an abstraction";
  if run_match_abs application <> bool_term false then
    failwith "object-language matchAbs did not select its default case";
  let type_abstraction =
    TyLam ("V", kstarfun,
      make_tabs (TVar "V") poly_type
        (is_all_term poly_type)
        (strip_all_term poly_type)
        (under_all_term poly_type)
        (TyLam ("PolyX", Star, identity_repr (TVar "V") base)))
  in
  let type_application =
    TyLam ("V", kstarfun,
      make_tapp (TVar "V") poly_type fn_type
        (is_all_term poly_type)
        (inst_term poly_type fn_type)
        (make_tabs (TVar "V") poly_type
          (is_all_term poly_type)
          (strip_all_term poly_type)
          (under_all_term poly_type)
          (TyLam ("PolyX", Star, identity_repr (TVar "V") base))))
  in
  let recursive_family =
    TLam ("FoldArg", kstarfun, TLam ("FoldIndex", Star, fn_type))
  in
  let recursive_type = TMu (recursive_family, base) in
  let expected_unfolded_type = mu_unfolded recursive_family base in
  if not (Calculus.type_equal (TApp (unfold_type_operator, recursive_type))
      expected_unfolded_type) then
    failwith "Unfold type operator did not expose the recursive body";
  let recursive_equality =
    apps (tyapps eq_unfold
      [recursive_family; base; recursive_family; base])
      [refl recursive_type]
  in
  if not (Calculus.type_equal (Calculus.type_of [] [] recursive_equality)
      (Calculus.type_of [] [] (refl expected_unfolded_type))) then
    failwith "eqUnfold did not transport recursive type equality to its unfolding";
  let source_fold = Fold (recursive_family, base, source_identity) in
  let quoted_fold = quote_exp source_fold in
  if not (Calculus.type_equal (exp_ty recursive_type)
      (check "quoted fold" quoted_fold)) then
    failwith "quotation changed the fold type";
  if Calculus.eval (apps (TyApp (is_abs, recursive_type)) [quoted_fold])
     <> bool_term false then
    failwith "quoted fold was not recognized by isAbs";
  let source_unfold = Unfold (recursive_family, base, source_fold) in
  let quoted_unfold = quote_exp source_unfold in
  if not (Calculus.type_equal (exp_ty fn_type)
      (check "quoted unfold" quoted_unfold)) then
    failwith "quotation changed the unfold type";
  if Calculus.eval (apps (TyApp (is_abs, fn_type)) [quoted_unfold])
     <> bool_term false then
    failwith "quoted unfold was not recognized by isAbs";
  let weak_unfold_result = Calculus.eval_weak_head
      (App (TyApp (weak_head, fn_type), quoted_unfold)) in
  if not (Calculus.type_equal (Calculus.type_of [] [] weak_unfold_result)
      (exp_ty fn_type)) then
    failwith "weak-head unfold reduction changed its result index";
  if Calculus.eval_weak_head (classify_exp fn_type weak_unfold_result) <> bool_term true then
    failwith "weak-head evaluator did not reduce unfold of a represented fold";
  if Calculus.eval_weak_head (classify_exp fn_type quoted_unfold) <> bool_term false then
    failwith "unfold input was not represented as an unfold node";
  let folded_representation =
    TyLam ("V", kstarfun,
      make_fold (TVar "V") recursive_family base
        (identity_repr (TVar "V") base))
  in
  let fold_handler = TyLam ("MatchFoldF", kmuop,
    TyLam ("MatchFoldA", Star,
      Lam ("match-fold-equality",
        eq_ty (TMu (TVar "MatchFoldF", TVar "MatchFoldA")) recursive_type,
        Lam ("match-fold-body", pexp_ty v_bool
          (mu_unfolded (TVar "MatchFoldF") (TVar "MatchFoldA")),
          bool_term true))))
  in
  let match_fold_result = apps
      (tyapps match_fold [v_bool; recursive_type; bool_ty])
      [TyApp (folded_representation, v_bool); bool_term false; fold_handler]
  in
  if Calculus.eval_weak_head match_fold_result <> bool_term true then
    failwith "matchFold did not select a represented fold";
  let unfolded_representation =
    TyLam ("V", kstarfun,
      make_unfold (TVar "V") recursive_family base
        (make_fold (TVar "V") recursive_family base
          (identity_repr (TVar "V") base)))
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
  List.iter (fun (label, represented_type, repr, expected) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term expected then
      failwith ("typed object-language isAbs failed on " ^ label)
  ) ["type abstraction", poly_type, type_abstraction, true;
     "type application", fn_type, type_application, false];
  List.iter (fun (label, represented_type, repr) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term false then
      failwith ("typed object-language isAbs failed on " ^ label)
  ) ["fold", recursive_type, folded_representation;
     "unfold", fn_type, unfolded_representation];
  (* A bounded, table-driven check of Theorem 3.5.1's typed-output claim for
     closed examples spanning every term constructor and higher-kind binders.
     This is regression coverage, not an exhaustive proof. *)
  List.iter (fun (label, source) ->
    let source_ty = Calculus.type_of [] [] source in
    let represented = quote_exp source in
    let represented_ty = Calculus.type_of [] [] represented in
    if not (Calculus.type_equal represented_ty (exp_ty source_ty)) then
      failwith ("closed quotation property failed its Exp index for " ^ label);
    if Calculus.free_term_vars represented <> [] then
      failwith ("closed quotation property produced free term variables for " ^ label)
  ) ["variable-free literal", bool_term true;
     "term abstraction", source_identity;
     "application", source_application;
     "type abstraction", source_poly_identity;
     "type application", source_type_application;
     "higher-kinded type abstraction", source_higher_kind_identity;
     "higher-kinded type application", source_higher_kind_application;
     "nested higher-kinded abstraction", source_nested_higher_kind_identity;
     "fold", source_fold;
     "unfold", source_unfold];
  print_endline "matchExp, matchAbs, typed application elaboration, library let/if/when, Church pair, iso-recursive Maybe/List, seven Exp cases, quotation, and isAbs checks passed."
