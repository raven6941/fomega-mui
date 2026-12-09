open Syntax
open Typed_exp

exception Expansion_fuel_exhausted of { limit : int; consumed : int }

type verified_expansion = {
  form : string;
  core_program : term;
  result_type : ty;
  object_expansion : term;
}

type extension_handler =
  fuel:int -> label:string -> expected_type:ty option -> expr -> verified_expansion option

type session = {
  mutable extension_registry : (string * extension_handler) list;
  mutable expansion_budget : Calculus.evaluation_budget option;
  mutable source_origins : Source_origin.t option;
  mutable compile_closed_runner :
    int -> string -> ty option -> expr -> term * ty * bool;
}

let new_session ?source_origins () = {
  extension_registry = [];
  expansion_budget = None;
  source_origins;
  compile_closed_runner = (fun _ _ _ _ ->
    failwith "surface expansion compiler is not initialized");
}

let register_extension session name handler =
  if List.mem_assoc name session.extension_registry then
    invalid_arg ("surface extension already registered: " ^ name);
  session.extension_registry <- session.extension_registry @ [name, handler]

let registered_extension session name =
  List.mem_assoc name session.extension_registry

let with_expansion_budget session fuel action =
  match session.expansion_budget with
  | Some _ -> action ()
  | None ->
      let budget = Calculus.make_evaluation_budget fuel in
      session.expansion_budget <- Some budget;
      Fun.protect action ~finally:(fun () -> session.expansion_budget <- None)

let eval_expansion ?budget fuel term =
  let budget = Option.value budget ~default:(Calculus.make_evaluation_budget fuel) in
  try
    Calculus.eval_with_budget budget term
  with
  | Calculus.Evaluation_fuel_exhausted ->
      raise (Expansion_fuel_exhausted {
        limit = budget.Calculus.initial;
        consumed = budget.Calculus.initial - budget.Calculus.remaining })

let compile_closed session ?(fuel = 1_000_000) ?expected_type label syntax =
  with_expansion_budget session fuel (fun () ->
    session.compile_closed_runner fuel label expected_type syntax)

let register_object_syntax session ~name ~arguments ~handler ~reference =
  if registered_extension session name then
    failwith ("object syntax conflicts with registered extension: " ^ name);
  let rec instantiate substitutions = function
    | EAtom variable when String.length variable > 1 && variable.[0] = '$' ->
        (match List.assoc_opt variable substitutions with
         | Some expression -> expression
         | None -> failwith ("object syntax " ^ name ^
             " reference uses unbound " ^ variable))
    | EList forms -> EList (List.map (instantiate substitutions) forms)
    | expression -> expression
  in
  register_extension session name (fun ~fuel ~label ~expected_type syntax ->
    match syntax with
    | EList (EAtom head :: operands) when head = name
        && List.length operands = List.length arguments ->
        let substitutions = List.combine arguments operands in
        let compiled_arguments = List.map (fun operand ->
          let term, ty, _ = compile_closed session ~fuel ~expected_type:bool_ty label operand in
          if not (Calculus.type_equal ty bool_ty) then
            failwith (label ^ ": object syntax arguments must be Bool expressions");
          term
        ) operands in
        let core_syntax = instantiate substitutions reference in
        let core_program, result_type, _ =
          compile_closed session ~fuel ?expected_type label core_syntax in
        let object_expansion =
          List.fold_left (fun fn argument -> App (fn, quote_exp argument))
            handler compiled_arguments in
        Some { form = name; core_program; result_type; object_expansion }
    | _ -> failwith (label ^ ": malformed object syntax invocation for " ^ name))

let verify_object_evaluation ~fuel label core_program result_type object_expansion =
  let identity_type_operator = TLam ("Decoded", Star, TVar "Decoded") in
  let object_evaluation =
    TyApp (App (TyApp (weak_head, result_type), object_expansion),
      identity_type_operator)
    |> Calculus.eval_weak_head_with_fuel fuel
    |> eval_expansion fuel
  in
  let host_evaluation =
    try Calculus.eval_weak_head_with_fuel fuel core_program with
  | Calculus.Evaluation_fuel_exhausted ->
      raise (Expansion_fuel_exhausted { limit = fuel; consumed = fuel })
  in
  let expected = quote_exp host_evaluation
      |> fun exp -> TyApp (exp, identity_type_operator)
      |> eval_expansion fuel in
  if not (quotation_alpha_equal object_evaluation expected) then
    failwith (label ^ ": object-language Exp evaluation disagrees with host weak-head evaluation")

let parse_term session syntax =
  match session.source_origins with
  | Some origins -> Parser.term_with_origins origins syntax
  | None -> Parser.term syntax

let rec contains_surface_extension session = function
  | EList (EAtom name :: _) when registered_extension session name -> true
  | EList forms -> List.exists (contains_surface_extension session) forms
  | _ -> false

(* Execute a Boolean-valued expansion through the object-language evaluator.
   This checked decoder intentionally covers only closed Church Booleans; all
   other result types still use the bootstrap's host-lowered core path. *)
let execute_object_boolean ~fuel result_type object_expansion =
  if not (Calculus.type_equal result_type bool_ty) then None
  else
    let identity_type_operator = TLam ("Decoded", Star, TVar "Decoded") in
    let evaluated_representation =
      TyApp (App (TyApp (weak_head, result_type), object_expansion),
        identity_type_operator)
      |> Calculus.eval_weak_head_with_fuel fuel
      |> eval_expansion fuel
    in
    let represented_boolean value =
      quote_exp (bool_term value)
      |> fun expression -> TyApp (expression, identity_type_operator)
      |> eval_expansion fuel
    in
    if quotation_alpha_equal evaluated_representation (represented_boolean true)
    then Some (bool_term true)
    else if quotation_alpha_equal evaluated_representation (represented_boolean false)
    then Some (bool_term false)
    else failwith "object-language Boolean result was not a closed Church Boolean"

(* The object-language expander produces an Exp value. The bootstrap bridge
   checks it against the host's known lowering. General result types still use
   that checked host term for execution; canonical Bool results have the
   object-language execution slice below. *)
let expand_let session ?(fuel = 1_000_000) ?expected_type:_ label syntax =
  let binder, annotation, rhs_syntax, body_syntax =
    match syntax with
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        binder, annotation, rhs, body
    | _ -> failwith (label ^ ": expected a let binding")
  in
  let a = Parser.ty annotation in
  let rhs, rhs_ty, _ = compile_closed session ~fuel ~expected_type:a label rhs_syntax in
  if not (Calculus.type_equal a rhs_ty) then
    failwith (label ^ ": annotation disagrees with rhs type");
  let check_host_application_body () =
    let body = parse_term session body_syntax in
    ignore (Calculus.type_of ?origin_map:session.source_origins [] []
      (App (Lam (binder, a, body), rhs)))
  in
  let b, continuation, core_body = match body_syntax with
    | EAtom name when name = binder ->
        a, TyLam ("V", kstarfun,
          Lam ("let-bound", pexp_ty (TVar "V") a, Var "let-bound")),
        Var binder
    | EList [EAtom "app"; EAtom fn; arg_syntax] when fn = binder ->
        (match Calculus.normalize rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let arg, arg_actual, _ = compile_closed session ~fuel ~expected_type:arg_ty label arg_syntax in
             if not (Calculus.type_equal arg_ty arg_actual) then
               failwith (label ^ ": let body argument has the wrong type");
             let arg_repr = quote_exp arg in
             result_ty,
             TyLam ("V", kstarfun,
               Lam ("let-function", pexp_ty (TVar "V") a,
                 make_app (TVar "V") arg_ty result_ty (Var "let-function")
                   (TyApp (arg_repr, TVar "V")))),
             App (Var binder, arg)
         | _ -> check_host_application_body ();
             failwith (label ^ ": application body requires a function rhs"))
    | EList [EAtom "lam"; EList [EAtom y; y_annotation];
        EList [EAtom "app"; EAtom fn; EAtom argument]]
      when fn = binder && argument = y ->
        (match Calculus.normalize rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let y_ty = Parser.ty y_annotation in
             if not (Calculus.type_equal y_ty arg_ty) then
               failwith (label ^ ": lambda parameter type disagrees with let function");
             Arrow (y_ty, result_ty),
             TyLam ("V", kstarfun,
               Lam ("let-function", pexp_ty (TVar "V") a,
                 make_abs (TVar "V") y_ty result_ty
                   (Lam (y, pexp_ty (TVar "V") y_ty,
                     make_app (TVar "V") arg_ty result_ty
                       (Var "let-function") (Var y))))),
             Lam (y, y_ty, App (Var binder, Var y))
         | _ -> check_host_application_body ();
             failwith (label ^ ": lambda application body requires a function rhs"))
    | EList [EAtom "lam"; EList [EAtom y; y_annotation]; EAtom body]
      when y = binder && body = y ->
        let y_ty = Parser.ty y_annotation in
        Arrow (y_ty, y_ty),
        TyLam ("V", kstarfun,
          Lam ("shadowed-let", pexp_ty (TVar "V") a,
            make_abs (TVar "V") y_ty y_ty
              (Lam (y, pexp_ty (TVar "V") y_ty, Var y)))),
        Lam (y, y_ty, Var y)
    | _ -> failwith (label ^ ": unsupported let body in this bootstrap bridge")
  in
  let host_expansion = App (Lam (binder, a, core_body), rhs) in
  let rhs_repr = quote_exp rhs in
  let object_syntax =
    apps (TyApp (TyApp (make_let_syntax, a), b)) [rhs_repr; continuation]
  in
  let object_expansion =
    App (TyApp (TyApp (expand_let_syntax, a), b), object_syntax)
  in
  let object_type = Calculus.type_of ?origin_map:session.source_origins [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty b)) then
    failwith (label ^ ": object-language macro changed the result type");
  let expected_repr = quote_exp host_expansion in
  if not (quotation_alpha_equal
      (eval_expansion ?budget:session.expansion_budget fuel object_expansion)
      (eval_expansion ?budget:session.expansion_budget fuel expected_repr)) then
    failwith (label ^ ": object-language expansion disagrees with host desugaring");
  let actual_type = Calculus.type_of ?origin_map:session.source_origins [] [] host_expansion in
  if not (Calculus.type_equal actual_type b) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form = "let"; core_program = host_expansion; result_type = b; object_expansion }

let supported_body binder = function
  | EAtom name when name = binder -> true
  | EList [EAtom "app"; EAtom fn; _] when fn = binder -> true
  | EList [EAtom "lam"; EList [EAtom y; _];
      EList [EAtom "app"; EAtom fn; EAtom argument]]
    when fn = binder && argument = y -> true
  | EList [EAtom "lam"; EList [EAtom y; _]; EAtom body]
    when y = binder && body = y -> true
  | _ -> false

let try_expand_let session ?(fuel = 1_000_000) ?expected_type label syntax =
  match syntax with
  | EList [EAtom "let"; EList [EAtom binder; _; _]; body]
    when supported_body binder body -> Some (expand_let session ~fuel ?expected_type label syntax)
  | _ -> None

let verified_result session ?(fuel = 1_000_000) label form core_program result_type object_expansion =
  let object_type = Calculus.type_of ?origin_map:session.source_origins [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty result_type)) then
    failwith (label ^ ": object-language expansion changed its result type");
  let expected = quote_exp core_program in
  if not (quotation_alpha_equal
      (eval_expansion ?budget:session.expansion_budget fuel object_expansion)
      (eval_expansion ?budget:session.expansion_budget fuel expected)) then
    failwith (label ^ ": object-language expansion disagrees with explicit core");
  let core_type = Calculus.type_of ?origin_map:session.source_origins [] [] core_program in
  if not (Calculus.type_equal core_type result_type) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form; core_program; result_type; object_expansion }

let expand_if session ?(fuel = 1_000_000) ?expected_type label syntax =
  let condition_syntax, yes_syntax, no_syntax = match syntax with
    | EList [EAtom "if"; condition; yes; no] -> condition, yes, no
    | _ -> failwith (label ^ ": expected an if form")
  in
  let condition, condition_type, _ = compile_closed session ~fuel label condition_syntax in
  let compile_branch branch = compile_closed session ~fuel ?expected_type label branch in
  let yes, result_type, _ = compile_branch yes_syntax in
  let no, no_type, _ = compile_branch no_syntax in
  if not (Calculus.type_equal condition_type bool_ty) then
    failwith (label ^ ": if condition must have type Bool");
  if not (Calculus.type_equal result_type no_type) then
    failwith (label ^ ": if branches must have the same type");
  let syntax_node =
    apps (TyApp (make_if_syntax, result_type))
      [quote_exp condition; quote_exp yes; quote_exp no]
  in
  let object_expansion = App (TyApp (expand_if_syntax, result_type), syntax_node) in
  let core_program = App (App (TyApp (condition, result_type), yes), no) in
  verified_result session ~fuel label "if" core_program result_type object_expansion

(* Compile the restricted open surface language recursively. Each source term
   variable is paired with its PExp callback value, so nested term binders and
   extension calls compose without closing over host AST nodes. *)
let expand_open_surface_under_lambda session ?(fuel = 1_000_000) ?expected_type label syntax =
  (match syntax with
   | EList (EAtom ("lam" | "tlam") :: _) -> ()
   | _ -> failwith (label ^ ": open surface expansion requires a binder"));
  let v = TVar "OpenSurfaceV" in
  let fresh_index = ref 0 in
  let fresh_object_name context repr_env =
    let forbidden = List.map fst context @
      List.concat_map Calculus.free_term_vars (List.map snd repr_env) in
    let rec choose () =
      let candidate = "__surface" ^ string_of_int !fresh_index in
      incr fresh_index;
      if List.mem candidate forbidden then choose () else candidate
    in choose ()
  in
  let require_bool label ty =
    if not (Calculus.type_equal ty bool_ty) then
      failwith (label ^ ": expected a Bool expression")
  in
  let rec compile kctx context repr_env syntax =
    match syntax with
    | EList [EAtom "tlam"; EList [EAtom name; kind_syntax]; body] ->
        let kind = Parser.kind kind_syntax in
        let body_core, body_ty, body_repr =
          compile ((name, kind) :: kctx) context repr_env body in
        let result_ty = Forall (name, kind, body_ty) in
        let core = TyLam (name, kind, body_core) in
        let represented_body = TyLam (name, kind, body_repr) in
        let represented = make_tabs v result_ty
            (is_all_term result_ty) (strip_all_term result_ty)
            (under_all_term result_ty) represented_body in
        core, result_ty, represented
    | EAtom name when List.mem_assoc name context ->
        let variable_ty = List.assoc name context in
        (match List.assoc_opt name repr_env with
         | Some represented_value ->
             Var name, variable_ty, represented_value
         | None -> failwith (label ^ ": missing open representation for variable " ^ name))
    | EList [EAtom "lam"; EList [EAtom name; annotation]; body] ->
        let argument_ty = Parser.ty annotation in
        if Calculus.kind_of kctx argument_ty <> Star then
          failwith (label ^ ": lambda parameter type must have kind *");
        let object_name = fresh_object_name ((name, argument_ty) :: context) repr_env in
        let body_core, body_ty, body_repr =
          compile kctx ((name, argument_ty) :: context)
            ((name, Var object_name) :: repr_env) body in
        let core = Lam (name, argument_ty, body_core) in
        let represented = make_abs v argument_ty body_ty
            (Lam (object_name, pexp_ty v argument_ty, body_repr)) in
        core, Arrow (argument_ty, body_ty), represented
    | EList [EAtom "if"; condition; yes; no] ->
        let condition_core, condition_ty, condition_repr = compile kctx context repr_env condition in
        let yes_core, yes_ty, yes_repr = compile kctx context repr_env yes in
        let no_core, no_ty, no_repr = compile kctx context repr_env no in
        require_bool "if condition" condition_ty;
        if not (Calculus.type_equal yes_ty no_ty) then
          failwith (label ^ ": if branches must have the same type");
        let core = App (App (TyApp (condition_core, yes_ty), yes_core), no_core) in
        let represented = apps (tyapps if_pexp [yes_ty; v])
            [condition_repr; yes_repr; no_repr] in
        core, yes_ty, represented
    | EList [EAtom "when"; condition; body] ->
        let condition_core, condition_ty, condition_repr = compile kctx context repr_env condition in
        let body_core, body_ty, body_repr = compile kctx context repr_env body in
        require_bool "when condition" condition_ty;
        require_bool "when body" body_ty;
        let core = App (App (TyApp (condition_core, bool_ty), body_core), bool_term false) in
        let represented = apps (tyapps when_pexp [v]) [condition_repr; body_repr] in
        core, bool_ty, represented
    | EList [EAtom "let"; EList [EAtom name; annotation; rhs]; body] ->
        let binding_ty = Parser.ty annotation in
        if Calculus.kind_of kctx binding_ty <> Star then
          failwith (label ^ ": let annotation must have kind *");
        let rhs_core, rhs_ty, rhs_repr = compile kctx context repr_env rhs in
        if not (Calculus.type_equal binding_ty rhs_ty) then
          failwith (label ^ ": let annotation disagrees with rhs type");
        let object_name = fresh_object_name ((name, binding_ty) :: context) repr_env in
        let body_core, body_ty, body_repr =
          compile kctx ((name, binding_ty) :: context)
            ((name, Var object_name) :: repr_env) body in
        let core = App (Lam (name, binding_ty, body_core), rhs_core) in
        let continuation = Lam (object_name, pexp_ty v binding_ty, body_repr) in
        let represented = apps (tyapps let_pexp [binding_ty; body_ty; v])
            [rhs_repr; continuation] in
        core, body_ty, represented
    | EList [EAtom "app"; fn; arg] ->
        let fn_core, fn_ty, fn_repr = compile kctx context repr_env fn in
        let arg_core, arg_ty, arg_repr = compile kctx context repr_env arg in
        (match Calculus.normalize fn_ty with
         | Arrow (domain, codomain) when Calculus.type_equal domain arg_ty ->
             App (fn_core, arg_core), codomain,
             make_app v domain codomain fn_repr arg_repr
         | Arrow (domain, _) ->
             failwith (label ^ ": application argument has type " ^
               string_of_ty arg_ty ^ ", expected " ^ string_of_ty domain)
         | _ -> failwith (label ^ ": application function is not a function"))
    | EList [EAtom "tapp"; fn; argument_ty_syntax] ->
        let argument_ty = Parser.ty argument_ty_syntax in
        if Calculus.kind_of kctx argument_ty <> Star then
          failwith (label ^ ": type application argument must have kind *");
        let fn_core, fn_ty, fn_repr = compile kctx context repr_env fn in
        (match Calculus.normalize fn_ty with
         | Forall (name, _, body_ty) ->
             let result_ty = Calculus.subst_ty name argument_ty body_ty in
             let core = TyApp (fn_core, argument_ty) in
             let represented = make_tapp v fn_ty result_ty
                 (is_all_term fn_ty) (inst_term fn_ty argument_ty) fn_repr in
             core, result_ty, represented
         | _ -> failwith (label ^ ": type application function is not polymorphic"))
    | EList [EAtom "fold"; family_syntax; index_syntax; payload] ->
        let family = Parser.ty family_syntax and index = Parser.ty index_syntax in
        if Calculus.kind_of kctx family <> kmuop ||
           Calculus.kind_of kctx index <> Star then
          failwith (label ^ ": fold expects a recursive family and a type index");
        let payload_core, payload_ty, payload_repr =
          compile kctx context repr_env payload in
        let expected_payload = mu_unfolded family index in
        if not (Calculus.type_equal payload_ty expected_payload) then
          failwith (label ^ ": fold payload has the wrong unfolded type");
        Fold (family, index, payload_core), TMu (family, index),
        make_fold v family index payload_repr
    | EList [EAtom "unfold"; family_syntax; index_syntax; payload] ->
        let family = Parser.ty family_syntax and index = Parser.ty index_syntax in
        if Calculus.kind_of kctx family <> kmuop ||
           Calculus.kind_of kctx index <> Star then
          failwith (label ^ ": unfold expects a recursive family and a type index");
        let payload_core, payload_ty, payload_repr =
          compile kctx context repr_env payload in
        if not (Calculus.type_equal payload_ty (TMu (family, index))) then
          failwith (label ^ ": unfold payload has the wrong recursive type");
        Unfold (family, index, payload_core), mu_unfolded family index,
        make_unfold v family index payload_repr
    | _ ->
        if contains_surface_extension session syntax then
          failwith (label ^ ": unsupported open surface form in binder context");
        let core =
          try parse_term session syntax with
          | Parser.Parse_error _ ->
              failwith (label ^ ": unsupported open surface form in binder context")
        in
        let result_ty = Calculus.type_of ?origin_map:session.source_origins kctx context core in
        core, result_ty,
        quote_pexp_in_context ~kind_context:kctx v context repr_env core
  in
  let root_core, root_ty, root_repr = compile [] [] [] syntax in
  (match expected_type with
   | Some expected when not (Calculus.type_equal expected root_ty) ->
       failwith (label ^ ": expanded lambda does not have the expected type")
   | _ -> ());
  let object_expansion = TyLam ("OpenSurfaceV", kstarfun, root_repr) in
  verified_result session ~fuel label "open-surface" root_core root_ty object_expansion

let expand_if_under_lambda session ?(fuel = 1_000_000) ?expected_type label syntax =
  expand_open_surface_under_lambda session ~fuel ?expected_type label syntax

let expand_when_under_lambda session ?(fuel = 1_000_000) ?expected_type label syntax =
  expand_open_surface_under_lambda session ~fuel ?expected_type label syntax

let expand_when session ?(fuel = 1_000_000) label syntax =
  let condition_syntax, body_syntax = match syntax with
    | EList [EAtom "when"; condition; body] -> condition, body
    | _ -> failwith (label ^ ": expected a when form")
  in
  let condition, condition_type, _ = compile_closed session ~fuel label condition_syntax in
  let body, body_type, _ = compile_closed session ~fuel label body_syntax in
  if not (Calculus.type_equal condition_type bool_ty) then
    failwith (label ^ ": when condition must have type Bool");
  if not (Calculus.type_equal body_type bool_ty) then
    failwith (label ^ ": when body must have type Bool");
  let object_expansion = apps when_expander [quote_exp condition; quote_exp body] in
  let core_program = App (App (TyApp (condition, bool_ty), body), bool_term false) in
  verified_result session ~fuel label "when" core_program bool_ty object_expansion

let validate_extension_output session ~fuel label result =
  let object_type = Calculus.type_of ?origin_map:session.source_origins [] [] result.object_expansion in
  if not (Calculus.type_equal object_type (exp_ty result.result_type)) then
    failwith (label ^ ": extension result is not an Exp at its declared type");
  let core_type = Calculus.type_of ?origin_map:session.source_origins [] [] result.core_program in
  if not (Calculus.type_equal core_type result.result_type) then
    failwith (label ^ ": extension core program does not have its declared type");
  let expected = quote_exp result.core_program in
  if not (quotation_alpha_equal
      (eval_expansion ?budget:session.expansion_budget fuel result.object_expansion)
      (eval_expansion ?budget:session.expansion_budget fuel expected)) then
    failwith (label ^ ": extension Exp disagrees with its checked core program");
  result

let check_expected_type ?origin_map label expected_type result =
  match expected_type with
  | None -> ()
  | Some expected ->
      (try Calculus.check ?origin_map [] [] result.core_program expected with
       | Calculus.Error message ->
           failwith (label ^ ": extension result does not satisfy expected type: " ^ message));
      if not (Calculus.type_equal result.result_type expected) then
        failwith (label ^ ": extension result declares a type different from the expected type")

let try_expand session ?(fuel = 1_000_000) ?expected_type label syntax =
  match syntax with
  | EList (EAtom name :: _) ->
      (match List.assoc_opt name session.extension_registry with
       | None -> None
       | Some handler ->
           Option.map (fun result ->
             let result = validate_extension_output session ~fuel label result in
             check_expected_type ?origin_map:session.source_origins label expected_type result;
             result)
           (handler ~fuel ~label ~expected_type syntax))
  | _ -> None

let compile_closed_impl session fuel label expected_type syntax =
  match try_expand session ~fuel ?expected_type label syntax with
  | Some result -> result.core_program, result.result_type, true
  | None ->
      let term, had_nested_expansion = match syntax with
        | EList (EAtom ("lam" | "tlam") :: _ as forms)
          when contains_surface_extension session (EList forms) ->
            let result = expand_open_surface_under_lambda session
                ~fuel ?expected_type label syntax in
            result.core_program, true
        | EList [EAtom "app"; fn; arg] ->
            let fn, fn_type, fn_expanded = compile_closed session ~fuel label fn in
            let arg, _, arg_expanded = match Calculus.normalize fn_type with
              | Arrow (domain, _) ->
                  (match try_expand session ~fuel ~expected_type:domain label arg with
                   | Some result -> result.core_program, result.result_type, true
                   | None -> compile_closed session ~fuel label arg)
              | _ -> compile_closed session ~fuel label arg
            in
            App (fn, arg), fn_expanded || arg_expanded
        | EList [EAtom "tapp"; fn; arg] ->
            let fn, _, expanded = compile_closed session ~fuel label fn in
            TyApp (fn, Parser.ty arg), expanded
        | EList [EAtom "fold"; family; index; payload] ->
            let payload, _, expanded = compile_closed session ~fuel label payload in
            Fold (Parser.ty family, Parser.ty index, payload), expanded
        | EList [EAtom "unfold"; family; index; payload] ->
            let payload, _, expanded = compile_closed session ~fuel label payload in
            Unfold (Parser.ty family, Parser.ty index, payload), expanded
        | EList [EAtom "fix"; index; fn] ->
            let fn, _, expanded = compile_closed session ~fuel label fn in
            Parser.fix_term (Parser.ty index) fn, expanded
        | EList (EAtom ("lam" | "tlam") :: _ as forms)
          when contains_surface_extension session (EList forms) ->
            failwith (label ^ ": nested surface expansion under a binder requires an open-context bridge")
        | _ -> parse_term session syntax, false
      in
      let inferred = Calculus.type_of ?origin_map:session.source_origins [] [] term in
      (match expected_type with
       | None -> term, inferred, had_nested_expansion
       | Some expected ->
           (try Calculus.check ?origin_map:session.source_origins [] [] term expected with
            | Calculus.Error message -> failwith (label ^ ": " ^ message));
           term, expected, had_nested_expansion)

let create_session ?source_origins () =
  let session = new_session ?source_origins () in
  session.compile_closed_runner <- compile_closed_impl session;
  register_extension session "let"
    (fun ~fuel ~label ~expected_type syntax ->
      try_expand_let session ~fuel ?expected_type label syntax);
  register_extension session "if"
    (fun ~fuel ~label ~expected_type syntax ->
      Some (expand_if session ~fuel ?expected_type label syntax));
  register_extension session "when"
    (fun ~fuel ~label ~expected_type:_ syntax -> Some (expand_when session ~fuel label syntax));
  session
