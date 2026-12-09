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

let rec scope_quotation ty_names = function
  | Quotation.RBound index -> RBoundTerm index
  | Quotation.RFree name -> RFreeTerm name
  | Quotation.RLam (ty,body) ->
      RLamTerm (scope_ty ty_names ty, scope_quotation ty_names body)
  | Quotation.RApp (fn,arg) ->
      RAppTerm (scope_quotation ty_names fn, scope_quotation ty_names arg)
  | Quotation.RTyLam (name,kind,body) ->
      RTyLamTerm (kind, scope_quotation (name::ty_names) body)
  | Quotation.RTyApp (fn,ty) ->
      RTyAppTerm (scope_quotation ty_names fn, scope_ty ty_names ty)
  | Quotation.RFold (family,index,body) ->
      RFoldTerm (scope_ty ty_names family, scope_ty ty_names index,
        scope_quotation ty_names body)
  | Quotation.RUnfold (family,index,body) ->
      RUnfoldTerm (scope_ty ty_names family, scope_ty ty_names index,
        scope_quotation ty_names body)

let check_alpha_case context left right =
  let expected = scope_ty [] left = scope_ty [] right in
  let actual = Calculus.alpha_equal [] left right in
  if actual <> expected then
    failwith ("production alpha-equivalence disagrees with nameless reference: " ^
      string_of_ty left ^ " versus " ^ string_of_ty right);
  match Calculus.kind_of context left, Calculus.kind_of context right with
  | Star, Star -> ()
  | _ -> failwith "bounded alpha generator emitted a non-proper type"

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
    let quoted = Quotation.quote term |> scope_quotation [] in
    if reference <> quoted then
      failwith ("host quotation differs from independent nameless model: " ^
        string_of_term term)
  ) terms;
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
    let scoped_source = scope_term [] [] term in
    let scoped_quote = Quotation.quote_in_context kind_context term_context term
        |> scope_quotation [] in
    if scoped_source <> scoped_quote then
      failwith ("open quotation differs from independent model: " ^
        string_of_term term)
  ) generated_open_terms;
  print_endline "Independent nameless binding reference checks passed."
