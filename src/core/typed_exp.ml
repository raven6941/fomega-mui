open Syntax

let arrow a b = Arrow (a, b)
let apps f xs = List.fold_left (fun fn x -> App (fn, x)) f xs
let tyapps f xs = List.fold_left (fun fn x -> TyApp (fn, x)) f xs

let quotation_alpha_equal ?meter left right =
  let same_ty env left right =
    Calculus.alpha_equal ?meter env (Calculus.normalize ?meter left)
      (Calculus.normalize ?meter right) in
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

let ensure_exp_index ?meter context source_ty represented =
  let represented_ty = Calculus.type_of ?meter [] [] represented in
  let expected_ty = exp_in_context_ty context source_ty in
  if not (Calculus.type_equal ?meter represented_ty expected_ty) then
    failwith "quotation produced an Exp value at the wrong type index"

(* Quote a checked source term into PExp, with selected source variables
   mapped to already represented object-language values. The caller owns the
   typing evidence for those values; this is useful inside binder callbacks,
   where the value is itself a PExp node. *)
let quote_pexp_in_context ?meter ?(kind_context = []) v context repr_env term =
  List.iter (fun (_, variable_ty) ->
    if Calculus.kind_of ?meter kind_context variable_ty <> Star then
      failwith "quotation context types must have kind *") context;
  let source_ty = Calculus.type_of ?meter kind_context context term in
  if Calculus.kind_of ?meter kind_context source_ty <> Star then
    failwith "quote_exp expects a term whose type has kind *";
  let object_names = List.concat_map Calculus.free_term_vars (List.map snd repr_env) in
  let forbidden = Calculus.free_term_vars term @ List.map fst context @ object_names in
  let fresh depth =
    let rec choose n =
      let candidate = "__exp" ^ string_of_int n in
      if List.mem candidate forbidden then choose (n + 1) else candidate
    in choose depth
  in
  let rec quote_p v kctx source_ctx repr_env depth term =
    let result_ty = Calculus.type_of ?meter kctx source_ctx term in
    match term with
    | Var x ->
        (match List.assoc_opt x repr_env with
         | Some represented -> represented
         | None -> Var x)
    | Lam (x, arg_ty, body) ->
        (match result_ty with
         | Arrow (expected_arg, result_ty) ->
             if not (Calculus.type_equal ?meter arg_ty expected_arg) then
               failwith "quotation saw an inconsistent lambda annotation";
             let name = fresh depth in
             let body_repr = quote_p v kctx ((x, arg_ty) :: source_ctx)
                 ((x, Var name) :: repr_env) (depth + 1) body in
             make_abs v arg_ty result_ty
               (Lam (name, pexp_ty v arg_ty, body_repr))
         | _ -> failwith "quotation expected a function type for lambda")
    | App (fn, arg) ->
        (match Calculus.normalize ?meter (Calculus.type_of ?meter kctx source_ctx fn) with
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
        let function_ty =
          Calculus.normalize ?meter (Calculus.type_of ?meter kctx source_ctx fn) in
        (match function_ty with
         | Forall (x, _, body_ty) ->
             let result_ty = Calculus.normalize ?meter
                 (Calculus.subst_ty ?meter x arg_ty body_ty) in
             make_tapp v function_ty result_ty
               (is_all_term function_ty)
               (inst_term function_ty arg_ty)
               (quote_p v kctx source_ctx repr_env depth fn)
         | _ -> failwith "quotation expected a universal type for type application")
    | Fold (f, a, body) ->
        make_fold v f a (quote_p v kctx source_ctx repr_env depth body)
    | Unfold (f, a, body) ->
        make_unfold v f a (quote_p v kctx source_ctx repr_env depth body)
  in
  quote_p v kind_context context repr_env (List.length context) term

(* A checked bootstrap quotation from a term in context to its typed
   representation. Context variables become object-language variable nodes;
   the result takes one V A value for each free source variable. *)
let quote_exp_in_context ?meter context term =
  List.iter (fun (_, variable_ty) ->
    if Calculus.kind_of ?meter [] variable_ty <> Star then
      failwith "quotation context types must have kind *") context;
  let source_ty = Calculus.type_of ?meter [] context term in
  if Calculus.kind_of ?meter [] source_ty <> Star then
    failwith "quote_exp expects a term whose type has kind *";
  let forbidden = Calculus.free_term_vars term @ List.map fst context in
  let fresh depth =
    let rec choose n =
      let candidate = "__exp" ^ string_of_int n in
      if List.mem candidate forbidden then choose (n + 1) else candidate
    in choose depth
  in
  let variable_args = List.mapi (fun index (name, variable_ty) ->
    name, variable_ty, fresh index) context in
  let variable_repr_env = List.map (fun (name, variable_ty, argument) ->
    name, make_var (TVar "V") variable_ty (Var argument)) variable_args in
  let represented_body = quote_pexp_in_context ?meter (TVar "V") context variable_repr_env term in
  let represented_body = List.fold_right
    (fun (_, variable_ty, argument) body ->
      Lam (argument, TApp (TVar "V", variable_ty), body))
    variable_args represented_body in
  let represented =
    TyLam ("V", kstarfun, represented_body)
  in
  ensure_exp_index ?meter context source_ty represented;
  represented

let quote_exp ?meter term = quote_exp_in_context ?meter [] term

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

(* Church numerals are used as a library result type for structural syntax
   measurements. *)
let exp_nat_ty = Forall ("ExpNat", Star,
    arrow (arrow (TVar "ExpNat") (TVar "ExpNat"))
      (arrow (TVar "ExpNat") (TVar "ExpNat")))

let exp_nat_zero = TyLam ("ExpNatN", Star,
    Lam ("ExpNatSucc", arrow (TVar "ExpNatN") (TVar "ExpNatN"),
      Lam ("ExpNatZero", TVar "ExpNatN", Var "ExpNatZero")))

let exp_nat_succ = Lam ("ExpNatPred", exp_nat_ty,
    TyLam ("ExpNatN", Star,
      Lam ("ExpNatStep", arrow (TVar "ExpNatN") (TVar "ExpNatN"),
        Lam ("ExpNatStart", TVar "ExpNatN",
          App (Var "ExpNatStep",
            apps (TyApp (Var "ExpNatPred", TVar "ExpNatN"))
              [Var "ExpNatStep"; Var "ExpNatStart"])))))

let exp_nat_add = Lam ("ExpNatLeft", exp_nat_ty,
    Lam ("ExpNatRight", exp_nat_ty,
      TyLam ("ExpNatN", Star,
        Lam ("ExpNatStep", arrow (TVar "ExpNatN") (TVar "ExpNatN"),
          Lam ("ExpNatStart", TVar "ExpNatN",
            apps (TyApp (Var "ExpNatLeft", TVar "ExpNatN"))
              [Var "ExpNatStep";
               apps (TyApp (Var "ExpNatRight", TVar "ExpNatN"))
                 [Var "ExpNatStep"; Var "ExpNatStart"]])))))

let exp_size_v = constant_op exp_nat_ty

(* Object-language size fold over PExp. Term abstractions are opened with a
   dummy represented variable; type abstractions are mapped through UnderAll
   and opened with their supplied StripAll witness. The input is a closed Exp
   wrapper, so this counts its complete represented term. *)
let size_exp_pexp =
  let a = TVar "SizeA" and v = exp_size_v in
  let size_type = Forall ("SizeA", Star,
      arrow (pexp_ty v (TVar "SizeA")) exp_nat_ty) in
  let self = Var "size-self" in
  let size_at ty representation = App (TyApp (self, ty), representation) in
  let add_one amount = App (exp_nat_succ, amount) in
  let add_sizes left right = App (App (exp_nat_add, left), right) in
  let on_var = Lam ("size-variable", TApp (v, a), add_one exp_nat_zero) in
  let on_abs = TyLam ("SizeA1", Star,
      TyLam ("SizeA2", Star,
        Lam ("size-abs-equality",
          eq_ty (arrow (TVar "SizeA1") (TVar "SizeA2")) a,
          Lam ("size-abs-body",
            arrow (pexp_ty v (TVar "SizeA1"))
              (pexp_ty v (TVar "SizeA2")),
            add_one
              (size_at (TVar "SizeA2")
                (App (Var "size-abs-body",
                  make_var v (TVar "SizeA1") exp_nat_zero))))))) in
  let on_app = TyLam ("SizeArg", Star,
      Lam ("size-app-function", pexp_ty v (arrow (TVar "SizeArg") a),
        Lam ("size-app-argument", pexp_ty v (TVar "SizeArg"),
          add_one (add_sizes
            (size_at (arrow (TVar "SizeArg") a) (Var "size-app-function"))
            (size_at (TVar "SizeArg") (Var "size-app-argument")))))) in
  let on_tabs = Lam ("size-tabs-isAll", is_all_ty a,
      Lam ("size-tabs-strip", strip_all_ty a,
        Lam ("size-tabs-under", under_all_ty a,
          Lam ("size-tabs-body", all_ty id_op (pexp_family v) a,
            let map_size = TyLam ("SizeMapX", Star,
                Lam ("size-map-expression", pexp_ty v (TVar "SizeMapX"),
                  size_at (TVar "SizeMapX") (Var "size-map-expression"))) in
            let mapped_body = apps
                (tyapps (Var "size-tabs-under")
                  [pexp_family v; constant_op exp_nat_ty])
                [map_size; Var "size-tabs-body"] in
            let opened = App (TyApp (Var "size-tabs-strip", exp_nat_ty), mapped_body) in
            add_one opened)))) in
  let on_tapp = TyLam ("SizeTApp", Star,
      Lam ("size-tapp-isAll", is_all_ty (TVar "SizeTApp"),
        Lam ("size-tapp-inst", inst_ty (TVar "SizeTApp") a,
          Lam ("size-tapp-body", pexp_ty v (TVar "SizeTApp"),
            add_one (size_at (TVar "SizeTApp") (Var "size-tapp-body")))))) in
  let on_fold = TyLam ("SizeFoldF", kmuop,
      TyLam ("SizeFoldA", Star,
        Lam ("size-fold-equality",
          eq_ty (TMu (TVar "SizeFoldF", TVar "SizeFoldA")) a,
          Lam ("size-fold-body",
            pexp_ty v (mu_unfolded (TVar "SizeFoldF") (TVar "SizeFoldA")),
            add_one (size_at
              (mu_unfolded (TVar "SizeFoldF") (TVar "SizeFoldA"))
              (Var "size-fold-body")))))) in
  let on_unfold = TyLam ("SizeUnfoldF", kmuop,
      TyLam ("SizeUnfoldA", Star,
        Lam ("size-unfold-equality",
          eq_ty (mu_unfolded (TVar "SizeUnfoldF") (TVar "SizeUnfoldA")) a,
          Lam ("size-unfold-body",
            pexp_ty v (TMu (TVar "SizeUnfoldF", TVar "SizeUnfoldA")),
            add_one (size_at
              (TMu (TVar "SizeUnfoldF", TVar "SizeUnfoldA"))
              (Var "size-unfold-body")))))) in
  let matcher = App (TyApp (TyApp (match_exp, v), a), Var "size-expression") in
  let folded = apps (TyApp (matcher, exp_nat_ty))
      [on_var; on_abs; on_app; on_tabs; on_tapp; on_fold; on_unfold] in
  let function_body = Lam ("size-expression", pexp_ty v a, folded) in
  Parser.fix_term size_type
    (Lam ("size-self", size_type, TyLam ("SizeA", Star, function_body)))

let size_exp = TyLam ("SizeA", Star,
    Lam ("size-expression", exp_ty (TVar "SizeA"),
      App (TyApp (size_exp_pexp, TVar "SizeA"),
        TyApp (Var "size-expression", exp_size_v))))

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

(* Library-facing let builder: accept a represented function as Exp (A -> B)
   and turn it into the continuation shape consumed by [let_exp]. *)
let let_exp_function =
  TyLam ("LetFnA", Star,
    TyLam ("LetFnB", Star,
      Lam ("let-function-rhs", exp_ty (TVar "LetFnA"),
        Lam ("let-function-body", exp_ty (arrow (TVar "LetFnA") (TVar "LetFnB")),
          let a = TVar "LetFnA" and b = TVar "LetFnB" and v = TVar "LetFnV" in
          TyLam ("LetFnV", kstarfun,
            make_app v a b
              (TyApp (Var "let-function-body", v))
              (TyApp (Var "let-function-rhs", v)))))))

(* Open-context let is the same object-language desugaring, specialized to
   PExp operands and a PExp-valued continuation. *)
let let_pexp =
  TyLam ("LetPExpA", Star,
    TyLam ("LetPExpB", Star,
      TyLam ("LetPExpV", kstarfun,
        Lam ("let-rhs-pexp", pexp_ty (TVar "LetPExpV") (TVar "LetPExpA"),
          Lam ("let-body-pexp",
            arrow (pexp_ty (TVar "LetPExpV") (TVar "LetPExpA"))
              (pexp_ty (TVar "LetPExpV") (TVar "LetPExpB")),
            make_app (TVar "LetPExpV") (TVar "LetPExpA") (TVar "LetPExpB")
              (make_abs (TVar "LetPExpV") (TVar "LetPExpA") (TVar "LetPExpB")
                (Var "let-body-pexp"))
              (Var "let-rhs-pexp"))))))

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

(* The open-term worker takes PExp operands directly. Keeping this worker
   separate lets a library expander run beneath an object-language binder. *)
let if_pexp =
  TyLam ("IfPExpA", Star,
    TyLam ("IfPExpV", kstarfun,
      Lam ("if-cond-pexp", pexp_ty (TVar "IfPExpV") bool_ty,
        Lam ("if-then-pexp", pexp_ty (TVar "IfPExpV") (TVar "IfPExpA"),
          Lam ("if-else-pexp", pexp_ty (TVar "IfPExpV") (TVar "IfPExpA"),
            let a = TVar "IfPExpA" and v = TVar "IfPExpV" in
            let choose = make_tapp v bool_ty (arrow a (arrow a a))
                (is_all_term bool_ty) (inst_term bool_ty a) (Var "if-cond-pexp") in
            let choose_then = make_app v a (arrow a a) choose (Var "if-then-pexp") in
            make_app v a a choose_then (Var "if-else-pexp"))))))

(* [when] is an object-language composition of [if_pexp] with the closed
   Church-false representation; it adds no privileged case to the worker. *)
let when_pexp =
  let false_exp = quote_exp (bool_term false) in
  TyLam ("WhenPExpV", kstarfun,
    Lam ("when-condition-pexp", pexp_ty (TVar "WhenPExpV") bool_ty,
      Lam ("when-body-pexp", pexp_ty (TVar "WhenPExpV") bool_ty,
        apps (tyapps if_pexp [bool_ty; TVar "WhenPExpV"])
          [Var "when-condition-pexp"; Var "when-body-pexp";
           TyApp (false_exp, TVar "WhenPExpV")])))

let if_exp =
  TyLam ("IfExpandA", Star,
    Lam ("if-cond-exp", exp_ty bool_ty,
      Lam ("if-then-exp", exp_ty (TVar "IfExpandA"),
        Lam ("if-else-exp", exp_ty (TVar "IfExpandA"),
          TyLam ("IfExpandV", kstarfun,
            let v = TVar "IfExpandV" in
            apps (tyapps if_pexp [TVar "IfExpandA"; v])
              [TyApp (Var "if-cond-exp", v);
               TyApp (Var "if-then-exp", v);
               TyApp (Var "if-else-exp", v)])))))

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

let exp_bool_not = Lam ("exp-bool-not", bool_ty,
    TyLam ("ExpNotC", Star,
      Lam ("exp-not-yes", TVar "ExpNotC",
        Lam ("exp-not-no", TVar "ExpNotC",
          apps (TyApp (Var "exp-bool-not", TVar "ExpNotC"))
            [Var "exp-not-no"; Var "exp-not-yes"]))))

let exp_bool_and = Lam ("exp-bool-left", bool_ty,
    Lam ("exp-bool-right", bool_ty,
      apps (TyApp (Var "exp-bool-left", bool_ty))
        [Var "exp-bool-right"; bool_term false]))

let is_tabs_at v a representation =
  let handler = Lam ("tabs-test-isAll", is_all_ty a,
      Lam ("tabs-test-strip", strip_all_ty a,
        Lam ("tabs-test-under", under_all_ty a,
          Lam ("tabs-test-body", all_ty id_op (pexp_family v) a,
            bool_term true)))) in
  apps (tyapps match_t_abs [v; a; bool_ty])
    [representation; bool_term false; handler]

let is_fold_at v a representation =
  let handler = TyLam ("IsFoldF", kmuop,
      TyLam ("IsFoldA", Star,
        Lam ("is-fold-equality",
          eq_ty (TMu (TVar "IsFoldF", TVar "IsFoldA")) a,
          Lam ("is-fold-body",
            pexp_ty v (mu_unfolded (TVar "IsFoldF") (TVar "IsFoldA")),
            bool_term true)))) in
  apps (tyapps match_fold [v; a; bool_ty])
    [representation; bool_term false; handler]

(* A recursive object-language predicate for β/Type-β/fold-unfold normality
   of a closed Exp. It recursively checks children and excludes the three
   corresponding head redexes. *)
let normal_form_pexp =
  let v = constant_op bool_ty and a = TVar "NormalA" in
  let normal_type = Forall ("NormalA", Star,
      arrow (pexp_ty v (TVar "NormalA")) bool_ty) in
  let self = Var "normal-self" in
  let normal_at ty representation = App (TyApp (self, ty), representation) in
  let conjunction left right = App (App (exp_bool_and, left), right) in
  let negation value = App (exp_bool_not, value) in
  let on_var = Lam ("normal-variable", TApp (v, a), bool_term true) in
  let on_abs = TyLam ("NormalA1", Star,
      TyLam ("NormalA2", Star,
        Lam ("normal-abs-equality",
          eq_ty (arrow (TVar "NormalA1") (TVar "NormalA2")) a,
          Lam ("normal-abs-body",
            arrow (pexp_ty v (TVar "NormalA1"))
              (pexp_ty v (TVar "NormalA2")),
            normal_at (TVar "NormalA2")
              (App (Var "normal-abs-body",
                make_var v (TVar "NormalA1") (bool_term false))))))) in
  let on_app = TyLam ("NormalArg", Star,
      Lam ("normal-app-function",
        pexp_ty v (arrow (TVar "NormalArg") a),
        Lam ("normal-app-argument", pexp_ty v (TVar "NormalArg"),
          let fn = Var "normal-app-function" and arg = Var "normal-app-argument" in
          conjunction (negation (is_abs_at v (arrow (TVar "NormalArg") a) fn))
            (conjunction (normal_at (arrow (TVar "NormalArg") a) fn)
              (normal_at (TVar "NormalArg") arg))))) in
  let on_tabs = Lam ("normal-tabs-isAll", is_all_ty a,
      Lam ("normal-tabs-strip", strip_all_ty a,
        Lam ("normal-tabs-under", under_all_ty a,
          Lam ("normal-tabs-body", all_ty id_op (pexp_family v) a,
            let map_normal = TyLam ("NormalMapX", Star,
                Lam ("normal-map-expression", pexp_ty v (TVar "NormalMapX"),
                  normal_at (TVar "NormalMapX") (Var "normal-map-expression"))) in
            let mapped = apps
                (tyapps (Var "normal-tabs-under")
                  [pexp_family v; constant_op bool_ty])
                [map_normal; Var "normal-tabs-body"] in
            App (TyApp (Var "normal-tabs-strip", bool_ty), mapped))))) in
  let on_tapp = TyLam ("NormalTApp", Star,
      Lam ("normal-tapp-isAll", is_all_ty (TVar "NormalTApp"),
        Lam ("normal-tapp-inst", inst_ty (TVar "NormalTApp") a,
          Lam ("normal-tapp-body", pexp_ty v (TVar "NormalTApp"),
            let body = Var "normal-tapp-body" in
            conjunction (negation (is_tabs_at v (TVar "NormalTApp") body))
              (normal_at (TVar "NormalTApp") body))))) in
  let on_fold = TyLam ("NormalFoldF", kmuop,
      TyLam ("NormalFoldA", Star,
        Lam ("normal-fold-equality",
          eq_ty (TMu (TVar "NormalFoldF", TVar "NormalFoldA")) a,
          Lam ("normal-fold-body",
            pexp_ty v (mu_unfolded (TVar "NormalFoldF") (TVar "NormalFoldA")),
            normal_at
              (mu_unfolded (TVar "NormalFoldF") (TVar "NormalFoldA"))
              (Var "normal-fold-body"))))) in
  let on_unfold = TyLam ("NormalUnfoldF", kmuop,
      TyLam ("NormalUnfoldA", Star,
        Lam ("normal-unfold-equality",
          eq_ty (mu_unfolded (TVar "NormalUnfoldF") (TVar "NormalUnfoldA")) a,
          Lam ("normal-unfold-body",
            pexp_ty v (TMu (TVar "NormalUnfoldF", TVar "NormalUnfoldA")),
            let body = Var "normal-unfold-body" in
            conjunction (negation
              (is_fold_at v (TMu (TVar "NormalUnfoldF", TVar "NormalUnfoldA")) body))
              (normal_at (TMu (TVar "NormalUnfoldF", TVar "NormalUnfoldA")) body))))) in
  let matcher = App (TyApp (TyApp (match_exp, v), a), Var "normal-expression") in
  let folded = apps (TyApp (matcher, bool_ty))
      [on_var; on_abs; on_app; on_tabs; on_tapp; on_fold; on_unfold] in
  Parser.fix_term normal_type
    (Lam ("normal-self", normal_type,
      TyLam ("NormalA", Star,
        Lam ("normal-expression", pexp_ty v a, folded))))

let normal_form_exp = TyLam ("NormalA", Star,
    Lam ("normal-exp", exp_ty (TVar "NormalA"),
      App (TyApp (normal_form_pexp, TVar "NormalA"),
        TyApp (Var "normal-exp", constant_op bool_ty))))

let is_abs =
  let v = TLam ("X", Star, bool_ty) in
  TyLam ("A", Star,
    Lam ("expression", exp_ty (TVar "A"),
      is_abs_at v (TVar "A") (TyApp (Var "expression", v))))

