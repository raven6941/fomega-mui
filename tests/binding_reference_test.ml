open Syntax

(* This deliberately small reference model uses nameless binder indices. It is
   independent of the production checker's string-based alpha comparison and
   quotation representation. *)
type ref_name = Bound of int | Free of string

type ref_ty =
  | RVar of ref_name
  | RArrow of ref_ty * ref_ty
  | RForall of kind * ref_ty
  | RTLam of kind * ref_ty
  | RTApp of ref_ty * ref_ty
  | RTMu of ref_ty * ref_ty
  | RTypecase of ref_ty * ref_ty * ref_ty * ref_ty * ref_ty
  | RMuOp
  | RTypecaseOp

type ref_term =
  | RBoundTerm of int
  | RFreeTerm of string
  | RLamTerm of ref_ty * ref_term
  | RAppTerm of ref_term * ref_term
  | RTyLamTerm of kind * ref_term
  | RTyAppTerm of ref_term * ref_ty
  | RFoldTerm of ref_ty * ref_ty * ref_term
  | RUnfoldTerm of ref_ty * ref_ty * ref_term

let rec scope_ty names = function
  | TVar name ->
      let rec depth index = function
        | [] -> RVar (Free name)
        | candidate :: rest ->
            if candidate = name then RVar (Bound index)
            else depth (index + 1) rest
      in depth 0 names
  | Arrow (a,b) -> RArrow (scope_ty names a, scope_ty names b)
  | Forall (name,kind,body) -> RForall (kind, scope_ty (name::names) body)
  | TLam (name,kind,body) -> RTLam (kind, scope_ty (name::names) body)
  | TApp (fn,arg) -> RTApp (scope_ty names fn, scope_ty names arg)
  | TMu (family,index) -> RTMu (scope_ty names family, scope_ty names index)
  | Typecase (a,b,c,d,t) ->
      RTypecase (scope_ty names a, scope_ty names b, scope_ty names c,
        scope_ty names d, scope_ty names t)
  | TMuOp -> RMuOp
  | TTypecase -> RTypecaseOp

let rec scope_term ty_names term_names = function
  | Var name ->
      let rec depth index = function
        | [] -> RFreeTerm name
        | candidate :: rest ->
            if candidate = name then RBoundTerm index
            else depth (index + 1) rest
      in depth 0 term_names
  | Lam (name,ty,body) ->
      RLamTerm (scope_ty ty_names ty, scope_term ty_names (name::term_names) body)
  | App (fn,arg) -> RAppTerm (scope_term ty_names term_names fn,
      scope_term ty_names term_names arg)
  | TyLam (name,kind,body) ->
      RTyLamTerm (kind, scope_term (name::ty_names) term_names body)
  | TyApp (fn,ty) -> RTyAppTerm (scope_term ty_names term_names fn,
      scope_ty ty_names ty)
  | Fold (family,index,body) -> RFoldTerm (scope_ty ty_names family,
      scope_ty ty_names index, scope_term ty_names term_names body)
  | Unfold (family,index,body) -> RUnfoldTerm (scope_ty ty_names family,
      scope_ty ty_names index, scope_term ty_names term_names body)

let rec scope_quotation ty_names term_context = function
  | Quotation.RBound index -> RBoundTerm index
  | Quotation.RFree name ->
      let rec lookup index = function
        | [] -> RFreeTerm name
        | candidate :: rest ->
            if candidate = name then RBoundTerm index else lookup (index + 1) rest
      in lookup 0 term_context
  | Quotation.RLam (ty,body) ->
      RLamTerm (scope_ty ty_names ty,
        scope_quotation ty_names ("__quotation_binder_depth__" :: term_context) body)
  | Quotation.RApp (fn,arg) ->
      RAppTerm (scope_quotation ty_names term_context fn,
        scope_quotation ty_names term_context arg)
  | Quotation.RTyLam (name,kind,body) ->
      RTyLamTerm (kind, scope_quotation (name::ty_names) term_context body)
  | Quotation.RTyApp (fn,ty) ->
      RTyAppTerm (scope_quotation ty_names term_context fn, scope_ty ty_names ty)
  | Quotation.RFold (family,index,body) ->
      RFoldTerm (scope_ty ty_names family, scope_ty ty_names index,
        scope_quotation ty_names term_context body)
  | Quotation.RUnfold (family,index,body) ->
      RUnfoldTerm (scope_ty ty_names family, scope_ty ty_names index,
        scope_quotation ty_names term_context body)

let rec ref_subst_type target replacement = function
  | RVar (Free name) when name = target -> replacement
  | RVar _ as ty -> ty
  | RArrow (domain, codomain) ->
      RArrow (ref_subst_type target replacement domain,
        ref_subst_type target replacement codomain)
  | RForall (kind, body) ->
      RForall (kind, ref_subst_type target replacement body)
  | RTLam (kind, body) -> RTLam (kind, ref_subst_type target replacement body)
  | RTApp (fn, arg) -> RTApp (ref_subst_type target replacement fn,
      ref_subst_type target replacement arg)
  | RTMu (family, index) -> RTMu (ref_subst_type target replacement family,
      ref_subst_type target replacement index)
  | RTypecase (arr, out, inside, rec_case, ty) ->
      RTypecase (ref_subst_type target replacement arr,
        ref_subst_type target replacement out,
        ref_subst_type target replacement inside,
        ref_subst_type target replacement rec_case,
        ref_subst_type target replacement ty)
  | (RMuOp | RTypecaseOp) as operator -> operator

let rec ref_subst_term target replacement = function
  | RBoundTerm _ as term -> term
  | RFreeTerm name when name = target -> replacement
  | RFreeTerm _ as term -> term
  | RLamTerm (ty, body) -> RLamTerm (ty, ref_subst_term target replacement body)
  | RAppTerm (fn, arg) -> RAppTerm (ref_subst_term target replacement fn,
      ref_subst_term target replacement arg)
  | RTyLamTerm (kind, body) ->
      RTyLamTerm (kind, ref_subst_term target replacement body)
  | RTyAppTerm (fn, ty) -> RTyAppTerm (ref_subst_term target replacement fn, ty)
  | RFoldTerm (family, index, body) ->
      RFoldTerm (family, index, ref_subst_term target replacement body)
  | RUnfoldTerm (family, index, body) ->
      RUnfoldTerm (family, index, ref_subst_term target replacement body)

let rec ref_subst_term_types target replacement = function
  | RBoundTerm _ | RFreeTerm _ as term -> term
  | RLamTerm (ty, body) ->
      RLamTerm (ref_subst_type target replacement ty,
        ref_subst_term_types target replacement body)
  | RAppTerm (fn, arg) -> RAppTerm (ref_subst_term_types target replacement fn,
      ref_subst_term_types target replacement arg)
  | RTyLamTerm (kind, body) ->
      RTyLamTerm (kind, ref_subst_term_types target replacement body)
  | RTyAppTerm (fn, ty) -> RTyAppTerm (ref_subst_term_types target replacement fn,
      ref_subst_type target replacement ty)
  | RFoldTerm (family, index, body) ->
      RFoldTerm (ref_subst_type target replacement family,
        ref_subst_type target replacement index,
        ref_subst_term_types target replacement body)
  | RUnfoldTerm (family, index, body) ->
      RUnfoldTerm (ref_subst_type target replacement family,
        ref_subst_type target replacement index,
        ref_subst_term_types target replacement body)

(* The reduction oracle substitutes a de Bruijn index directly. Replacements
   used here are closed, so no lifting is needed when crossing a binder. *)
let ref_subst_bound target replacement term =
  let rec go depth = function
    | RBoundTerm index when index = target + depth -> replacement
    | RBoundTerm index when index > target + depth -> RBoundTerm (index - 1)
    | RBoundTerm _ as term -> term
    | RFreeTerm _ as term -> term
    | RLamTerm (ty, body) -> RLamTerm (ty, go (depth + 1) body)
    | RAppTerm (fn, arg) -> RAppTerm (go depth fn, go depth arg)
    | RTyLamTerm (kind, body) -> RTyLamTerm (kind, go depth body)
    | RTyAppTerm (fn, ty) -> RTyAppTerm (go depth fn, ty)
    | RFoldTerm (family, index, body) -> RFoldTerm (family, index, go depth body)
    | RUnfoldTerm (family, index, body) -> RUnfoldTerm (family, index, go depth body)
  in
  go 0 term

let ref_subst_type_bound target replacement ty =
  let rec go depth = function
    | RVar (Bound index) when index = target + depth -> replacement
    | RVar (Bound index) when index > target + depth -> RVar (Bound (index - 1))
    | RVar _ as ty -> ty
    | RArrow (a, b) -> RArrow (go depth a, go depth b)
    | RForall (kind, body) -> RForall (kind, go (depth + 1) body)
    | RTLam (kind, body) -> RTLam (kind, go (depth + 1) body)
    | RTApp (fn, arg) -> RTApp (go depth fn, go depth arg)
    | RTMu (family, index) -> RTMu (go depth family, go depth index)
    | RTypecase (a, b, c, d, e) ->
        RTypecase (go depth a, go depth b, go depth c, go depth d, go depth e)
    | (RMuOp | RTypecaseOp) as operator -> operator
  in
  go 0 ty

let ref_subst_term_type_bound target replacement term =
  let rec go depth = function
    | RBoundTerm _ | RFreeTerm _ as term -> term
    | RLamTerm (ty, body) ->
        RLamTerm (ref_subst_type_bound target replacement ty, go depth body)
    | RAppTerm (fn, arg) -> RAppTerm (go depth fn, go depth arg)
    | RTyLamTerm (kind, body) -> RTyLamTerm (kind, go (depth + 1) body)
    | RTyAppTerm (fn, ty) ->
        RTyAppTerm (go depth fn, ref_subst_type_bound target replacement ty)
    | RFoldTerm (family, index, body) ->
        RFoldTerm (ref_subst_type_bound target replacement family,
          ref_subst_type_bound target replacement index, go depth body)
    | RUnfoldTerm (family, index, body) ->
        RUnfoldTerm (ref_subst_type_bound target replacement family,
          ref_subst_type_bound target replacement index, go depth body)
  in
  go 0 term

(* A small bidirectional-free reference inferencer over nameless terms. It is
   intentionally independent of Calculus.type_of and the name-based checker.
   It covers the generated fragment (including polymorphism and iso-recursion),
   not arbitrary Typecase-heavy programs. *)
let rec ref_kind_of context = function
  | RVar (Bound index) -> List.nth context index
  | RVar (Free name) -> failwith ("reference kinding: unbound type " ^ name)
  | RArrow (a,b) ->
      if ref_kind_of context a = Star && ref_kind_of context b = Star then Star
      else failwith "reference kinding: arrow components must have kind *"
  | RForall (kind,body) ->
      if ref_kind_of (kind::context) body = Star then Star
      else failwith "reference kinding: forall body must have kind *"
  | RTLam (kind,body) -> KArrow (kind, ref_kind_of (kind::context) body)
  | RTApp (fn,arg) ->
      (match ref_kind_of context fn with
       | KArrow (domain,codomain) when domain = ref_kind_of context arg -> codomain
       | _ -> failwith "reference kinding: invalid type application")
  | RTMu (family,index) ->
      let star_to_star = KArrow (Star,Star) in
      let mu_kind = KArrow (star_to_star,KArrow (Star,Star)) in
      if ref_kind_of context family = mu_kind && ref_kind_of context index = Star
      then Star else failwith "reference kinding: invalid recursive type"
  | RTypecase _ -> failwith "reference kinding: Typecase outside generated fragment"
  | RMuOp -> KArrow (KArrow (Star,Star),KArrow (Star,Star))
  | RTypecaseOp -> failwith "reference kinding: Typecase outside generated fragment"

let rec ref_normalize ty =
  match ty with
  | RVar _ | RMuOp | RTypecaseOp -> ty
  | RArrow (a,b) -> RArrow (ref_normalize a, ref_normalize b)
  | RForall (kind,body) -> RForall (kind,ref_normalize body)
  | RTLam (kind,body) -> RTLam (kind,ref_normalize body)
  | RTApp (fn,arg) ->
      let fn = ref_normalize fn and arg = ref_normalize arg in
      (match fn with
       | RTLam (_,body) -> ref_normalize (ref_subst_type_bound 0 arg body)
       | RTApp (RMuOp,family) -> RTMu (ref_normalize family,arg)
       | _ -> RTApp (fn,arg))
  | RTMu (family,index) -> RTMu (ref_normalize family,ref_normalize index)
  | RTypecase _ -> failwith "reference normalization: Typecase outside generated fragment"

let ref_type_equal left right = ref_normalize left = ref_normalize right

let ref_infer kind_context term_context term =
  let rec infer kinds terms = function
    | RBoundTerm index -> List.nth terms index
    | RFreeTerm name -> failwith ("reference inference: free term " ^ name)
    | RLamTerm (annotation,body) ->
        if ref_kind_of kinds annotation <> Star then
          failwith "reference inference: lambda annotation is not proper";
        RArrow (annotation,infer kinds (annotation::terms) body)
    | RAppTerm (fn,arg) ->
        (match ref_normalize (infer kinds terms fn) with
         | RArrow (domain,codomain) when ref_type_equal domain (infer kinds terms arg) -> codomain
         | _ -> failwith "reference inference: invalid application")
    | RTyLamTerm (kind,body) ->
        let result = infer (kind::kinds) terms body in
        if ref_kind_of (kind::kinds) result <> Star then
          failwith "reference inference: type abstraction result is not proper";
        RForall (kind,result)
    | RTyAppTerm (fn,arg) ->
        let argument_kind = ref_kind_of kinds arg in
        (match ref_normalize (infer kinds terms fn) with
         | RForall (kind,body) when kind = argument_kind ->
             ref_normalize (ref_subst_type_bound 0 arg body)
         | _ -> failwith "reference inference: invalid type application")
    | RFoldTerm (family,index,payload) ->
        let recursive = RTMu (family,index) in
        let unfolded = ref_normalize (RTApp (RTApp (family,RTApp (RMuOp,family)),index)) in
        if ref_kind_of kinds family <> KArrow (KArrow (Star,Star),KArrow (Star,Star)) ||
           ref_kind_of kinds index <> Star ||
           not (ref_type_equal (infer kinds terms payload) unfolded) then
          failwith "reference inference: invalid fold";
        recursive
    | RUnfoldTerm (family,index,payload) ->
        let recursive = RTMu (family,index) in
        let unfolded = ref_normalize (RTApp (RTApp (family,RTApp (RMuOp,family)),index)) in
        if ref_kind_of kinds family <> KArrow (KArrow (Star,Star),KArrow (Star,Star)) ||
           ref_kind_of kinds index <> Star ||
           not (ref_type_equal (infer kinds terms payload) recursive) then
          failwith "reference inference: invalid unfold";
        unfolded
  in
  infer kind_context term_context term

let ref_eval_weak_head fuel term =
  let rec eval steps term =
    if steps <= 0 then failwith "reference weak-head evaluation fuel exhausted";
    match term with
    | RAppTerm (fn,arg) ->
        (match eval (steps - 1) fn with
         | RLamTerm (_,body) -> eval (steps - 1) (ref_subst_bound 0 arg body)
         | fn' -> RAppTerm (fn',arg))
    | RTyAppTerm (fn,arg) ->
        (match eval (steps - 1) fn with
         | RTyLamTerm (_,body) ->
             eval (steps - 1) (ref_subst_term_type_bound 0 arg body)
         | fn' -> RTyAppTerm (fn',arg))
    | RUnfoldTerm (family,index,payload) ->
        (match eval (steps - 1) payload with
         | RFoldTerm (family',index',body)
           when ref_type_equal family family' && ref_type_equal index index' ->
             eval (steps - 1) body
         | payload' -> RUnfoldTerm (family,index,payload'))
    | (RBoundTerm _ | RFreeTerm _ | RLamTerm _ | RTyLamTerm _ | RFoldTerm _) as value -> value
  in
  eval fuel term

let check_alpha_case context left right =
  let expected = scope_ty [] left = scope_ty [] right in
  let actual = Calculus.alpha_equal [] left right in
  if actual <> expected then
    failwith ("production alpha-equivalence disagrees with nameless reference: " ^
      string_of_ty left ^ " versus " ^ string_of_ty right);
  match Calculus.kind_of context left, Calculus.kind_of context right with
  | Star, Star -> ()
  | _ -> failwith "bounded alpha generator emitted a non-proper type"

let rec term_size = function
  | Var _ -> 1
  | Lam (_, _, body) -> 1 + term_size body
  | App (fn, argument) -> 1 + term_size fn + term_size argument
  | TyLam (_, _, body) -> 1 + term_size body
  | TyApp (fn, _) -> 1 + term_size fn
  | Fold (_, _, body) | Unfold (_, _, body) -> 1 + term_size body

let rec term_subterms term =
  let direct = match term with
    | Var _ -> []
    | Lam (_, _, body) | TyLam (_, _, body) | TyApp (body, _)
    | Fold (_, _, body) | Unfold (_, _, body) -> [body]
    | App (fn, argument) -> [fn; argument]
  in
  direct @ List.concat_map term_subterms direct

let () =
  let context = ["A", Star; "B", Star; "Free", Star] in
  let atoms = List.map (fun name -> TVar name) ["A"; "B"; "Free"] in
  let arrows = List.concat_map (fun a ->
      List.map (fun b -> Arrow (a,b)) atoms) atoms in
  let forall_types = List.concat_map (fun binder ->
      List.map (fun body -> Forall (binder,Star,body)) atoms) ["A"; "X"] in
  let twice_bound = [
    Forall ("A",Star,Forall ("A",Star,Arrow (TVar "A", TVar "B")));
    Forall ("A",Star,Forall ("B",Star,Arrow (TVar "A", TVar "B")));
    Forall ("X",Star,Forall ("Y",Star,Arrow (TVar "X", TVar "Y")));
  ] in
  let higher_kind = KArrow (Star,Star) in
  let applied_higher_kinds = [
    Forall ("F",higher_kind,Forall ("A",Star,TApp (TVar "F", TVar "A")));
    Forall ("G",higher_kind,Forall ("X",Star,TApp (TVar "G", TVar "X")));
  ] in
  let generated_types = atoms @ arrows @ forall_types @ twice_bound @ applied_higher_kinds in
  List.iter (fun left -> List.iter (fun right ->
    check_alpha_case context left right) generated_types) generated_types;

  let identity_type = Forall ("C",Star,Arrow (TVar "C", TVar "C")) in
  let identity = TyLam ("C",Star,Lam ("x",TVar "C",Var "x")) in
  let id_at_identity = TyApp (identity, identity_type) in
  let family = TLam ("R",KArrow (Star,Star),TLam ("X",Star,TVar "X")) in
  let terms = [
    identity;
    Lam ("x",identity_type,Var "x");
    App (Lam ("x",identity_type,Var "x"),identity);
    id_at_identity;
    Lam ("f",Arrow (identity_type,identity_type),
      Lam ("x",identity_type,App (Var "f",Var "x")));
    Fold (family,identity_type,identity);
    Unfold (family,identity_type,Fold (family,identity_type,identity));
  ] in
  List.iter (fun term ->
    let expected_type = Calculus.type_of [] [] term in
    Calculus.check [] [] term expected_type;
    let reference = scope_term [] [] term in
    let quoted = Quotation.quote term |> scope_quotation [] [] in
    if reference <> quoted then
      failwith ("host quotation differs from independent nameless model: " ^
        string_of_term term)
  ) terms;
  let check_root_reduction label source reference_step =
    let expected = reference_step (scope_term [] [] source) in
    let actual = Calculus.eval_weak_head source |> scope_term [] [] in
    if actual <> expected then
      failwith ("root reduction disagrees with independent nameless step: " ^ label);
    let before = Calculus.type_of [] [] source in
    let after = Calculus.type_of [] [] (Calculus.eval_weak_head source) in
    if not (Calculus.type_equal before after) then
      failwith ("root reduction changed its type: " ^ label)
  in
  let replacement = identity in
  let term_beta = App
      (Lam ("argument", identity_type,
        Lam ("shadow", identity_type, Var "argument")), replacement) in
  check_root_reduction "term beta under a shadowing binder" term_beta
    (function
      | RAppTerm (RLamTerm (_, body), argument) ->
          ref_subst_bound 0 argument body
      | _ -> failwith "reference term-beta shape mismatch");
  let type_beta = TyApp
      (TyLam ("T", Star, Lam ("value", TVar "T", Var "value")), identity_type) in
  check_root_reduction "type beta in an open term body" type_beta
    (function
      | RTyAppTerm (RTyLamTerm (_, body), argument) ->
          ref_subst_term_type_bound 0 argument body
      | _ -> failwith "reference type-beta shape mismatch");
  let fold_redex = Fold (family, identity_type, replacement) in
  let unfold_redex = Unfold (family, identity_type, fold_redex) in
  check_root_reduction "unfold of fold" unfold_redex
    (function
      | RUnfoldTerm (_, _, RFoldTerm (_, _, body)) -> body
      | _ -> failwith "reference fold/unfold shape mismatch");
  let substitution_sources = terms @ List.map (fun ty ->
    Lam ("input", ty, App (Var "f", Var "input"))) generated_types in
  let term_replacements = [Var "input"; Lam ("z", TVar "Free", Var "z");
    TyLam ("A", Star, Lam ("v", TVar "A", Var "v"))] in
  List.iter (fun source -> List.iter (fun target ->
    List.iter (fun replacement ->
      let expected = ref_subst_term target
          (scope_term [] [] replacement) (scope_term [] [] source) in
      let actual = Calculus.subst_term target replacement source
          |> scope_term [] [] in
      if actual <> expected then
        failwith ("term substitution disagrees with nameless model: " ^
          string_of_term source)
    ) term_replacements
  ) ["x"; "input"; "f"; "missing"]) substitution_sources;
  let type_replacements = [TVar "Fresh"; Arrow (TVar "A", TVar "Fresh")] in
  List.iter (fun source -> List.iter (fun target ->
    List.iter (fun replacement ->
      let expected = ref_subst_term_types target
          (scope_ty [] replacement) (scope_term [] [] source) in
      let actual = Calculus.subst_term_ty target replacement source
          |> scope_term [] [] in
      if actual <> expected then
        failwith ("type substitution in terms disagrees with nameless model: " ^
          string_of_term source)
    ) type_replacements
  ) ["A"; "C"; "Free"]) substitution_sources;
  List.iter (fun source -> List.iter (fun target ->
    List.iter (fun replacement ->
      let expected = ref_subst_type target (scope_ty [] replacement)
          (scope_ty [] source) in
      let actual = Calculus.subst_ty target replacement source |> scope_ty [] in
      if actual <> expected then
        failwith ("type substitution disagrees with nameless model: " ^
          string_of_ty source)
    ) type_replacements
  ) ["A"; "X"; "Free"]) generated_types;
  List.iter (fun ty ->
    let value = Lam ("value", ty, Var "value") in
    let value_type = Arrow (ty, ty) in
    let redex = App (Lam ("argument", value_type, Var "argument"), value) in
    let before = Calculus.type_of context [] redex in
    let after = Calculus.type_of context [] (Calculus.eval_weak_head redex) in
    if not (Calculus.type_equal before after) then
      failwith ("bounded generated beta step failed preservation: " ^
        string_of_term redex)
  ) generated_types;
  let kind_context = ["A",Star; "B",Star; "Free",Star] in
  let generated_open_terms = List.concat_map (fun ty ->
    let identity = Lam ("x",ty,Var "x") in
    let shadowing = Lam ("input",ty,Lam ("input",ty,Var "input")) in
    [ ([("input",ty)], Var "input", ty);
      ([("input",ty)], App (identity,Var "input"), ty);
      ([], shadowing, Arrow (ty,Arrow (ty,ty))) ]) generated_types
  in
  List.iter (fun (term_context,term,expected_type) ->
    Calculus.check kind_context term_context term expected_type;
    let scoped_source = scope_term [] (List.map fst term_context) term in
    let scoped_quote = Quotation.quote_in_context kind_context term_context term
        |> scope_quotation [] (List.map fst term_context) in
    if scoped_source <> scoped_quote then
      failwith ("open quotation differs from independent model: " ^
        string_of_term term)
  ) generated_open_terms;
  let poly_identity = TyLam ("P", Star, Lam ("value", TVar "P", Var "value")) in
  let recursive_family = TLam ("F", KArrow (Star, Star),
      TLam ("Index", Star, TVar "Index")) in
  let higher_kind_context = ["F", higher_kind; "A", Star] in
  let higher_kind_types = [TApp (TVar "F", TVar "A");
    Arrow (TVar "A", TApp (TVar "F", TVar "A"))] in
  let typed_type_inputs = List.map (fun ty -> kind_context, ty) generated_types @
      List.map (fun ty -> higher_kind_context, ty) higher_kind_types in
  List.iter (fun (current_kind_context, ty) ->
    let value = Lam ("kept", ty, Var "kept") in
    let argument_type = Arrow (ty, ty) in
    let body = Lam ("shadow", ty, App (Var "x", Var "shadow")) in
    let redex = App (Lam ("x", argument_type, body), value) in
    let reference_redex = scope_term (List.map fst current_kind_context) [] redex in
    let expected = match reference_redex with
      | RAppTerm (RLamTerm (_, body), replacement) ->
          ref_subst_bound 0 replacement body
      | _ -> failwith "generated beta reference produced a non-redex" in
    let reduced = Calculus.eval_weak_head redex in
    if scope_term (List.map fst current_kind_context) [] reduced <> expected then
      failwith ("generated nested beta disagrees with nameless reduction: " ^
        string_of_term redex);
    let type_names = List.map fst current_kind_context in
    let compare_weak_head label source =
      let reference_source = scope_term type_names [] source in
      let expected_observation = ref_eval_weak_head 64 reference_source in
      let actual_observation = Calculus.eval_weak_head source
          |> scope_term type_names [] in
      if actual_observation <> expected_observation then
        failwith ("bounded nameless weak-head oracle disagrees (" ^ label ^ "): " ^
          string_of_term source)
    in
    compare_weak_head "generated nested term beta" redex;
    let polymorphic_identity = TyLam ("Poly", Star,
        Lam ("poly-value", TVar "Poly", Var "poly-value")) in
    let multi_step = App (TyApp (polymorphic_identity, ty), value) in
    compare_weak_head "type beta followed by term beta" multi_step;
    let function_type = Arrow (ty,ty) in
    let recursive_redex = Unfold (recursive_family, function_type,
        Fold (recursive_family, function_type, value)) in
    compare_weak_head "unfold of fold" recursive_redex;
    let before_type = Calculus.type_of current_kind_context [] redex in
    let after_type = Calculus.type_of current_kind_context [] reduced in
    if not (Calculus.type_equal before_type after_type) then
      failwith ("generated nested beta failed type preservation: " ^
        string_of_term redex)
  ) typed_type_inputs;
  let generated_typed_terms = List.concat_map (fun (current_kind_context, ty) ->
    let term_context = ["seed", ty; "outer", ty] in
    let expected_arrow = Arrow (ty, ty) in
    let fold = Fold (recursive_family, ty, Var "seed") in
    List.map (fun (term_context, term, expected_type) ->
      (current_kind_context, term_context, term, expected_type))
      [ (term_context, Var "seed", ty);
        (term_context, Var "outer", ty);
        (term_context, Lam ("inside", ty, Var "outer"), expected_arrow);
        (term_context, App (Lam ("argument", ty, Var "argument"), Var "seed"), ty);
        (term_context, App (TyApp (poly_identity, ty), Var "outer"), ty);
        (term_context, TyApp (poly_identity, ty), expected_arrow);
        (term_context, fold, TMu (recursive_family, ty));
        (term_context, Unfold (recursive_family, ty, fold), ty);
        (term_context, TyLam ("Q", Star, Lam ("q", TVar "Q", Var "q")),
          Forall ("Q", Star, Arrow (TVar "Q", TVar "Q"))) ])
    typed_type_inputs in
  let shrink_count = ref 0 in
  List.iter (fun (current_kind_context, term_context, term, expected_type) ->
    Calculus.check current_kind_context term_context term expected_type;
    let names = List.map fst term_context in
    let type_names = List.map fst current_kind_context in
    let reference = scope_term type_names names term in
    let reference_type_context = List.map snd current_kind_context in
    let reference_term_context = List.map (fun (_,ty) -> scope_ty type_names ty) term_context in
    let inferred_reference_type = ref_infer reference_type_context
        reference_term_context reference in
    let expected_reference_type = scope_ty type_names expected_type in
    if not (ref_type_equal inferred_reference_type expected_reference_type) then
      failwith ("independent nameless inference disagrees with fixture type: " ^
        string_of_term term);
    let quotation = Quotation.quote_in_context current_kind_context term_context term
        |> scope_quotation type_names names in
    if reference <> quotation then
      failwith ("generated typed quotation differs from nameless model: " ^
        string_of_term term);
    let shrinks = term_subterms term |> List.sort_uniq compare |> List.filter (fun candidate ->
      term_size candidate < term_size term &&
      try Calculus.type_equal
          (Calculus.type_of current_kind_context term_context candidate) expected_type
      with Calculus.Error _ -> false) in
    List.iter (fun candidate ->
      incr shrink_count;
      Calculus.check current_kind_context term_context candidate expected_type;
      let shrunk_reference = scope_term [] names candidate in
      let shrunk_quotation = Quotation.quote_in_context current_kind_context term_context candidate
          |> scope_quotation [] names in
      if shrunk_reference <> shrunk_quotation then
        failwith ("same-type shrink disagrees with nameless quotation model: " ^
          string_of_term candidate)
    ) shrinks
  ) generated_typed_terms;
  if !shrink_count = 0 then failwith "bounded typed generator produced no valid shrinks";
  Printf.printf "Independent nameless binding reference checks passed (%d generated typed terms with independent inferred types, %d nested beta reductions, %d bounded weak-head observations, and %d same-type shrinks across proper and higher-kinded open type contexts).\n"
    (List.length generated_typed_terms) (List.length typed_type_inputs)
    (3 * List.length typed_type_inputs) !shrink_count
