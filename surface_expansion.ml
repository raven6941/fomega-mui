open Syntax
open Typed_exp

exception Expansion_fuel_exhausted

type verified_expansion = {
  form : string;
  core_program : term;
  result_type : ty;
  object_expansion : term;
}

let eval_expansion fuel term =
  try Calculus.eval_with_fuel fuel term with
  | Calculus.Evaluation_fuel_exhausted -> raise Expansion_fuel_exhausted

let compile_closed_runner : (int -> string -> ty option -> expr -> term * ty * bool) ref =
  ref (fun _ _ _ _ -> failwith "surface expansion compiler is not initialized")

let compile_closed ?(fuel = 1_000_000) ?expected_type label syntax =
  !compile_closed_runner fuel label expected_type syntax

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
    | Calculus.Evaluation_fuel_exhausted -> raise Expansion_fuel_exhausted
  in
  let expected = quote_exp host_evaluation
      |> fun exp -> TyApp (exp, identity_type_operator)
      |> eval_expansion fuel in
  if not (quotation_alpha_equal object_evaluation expected) then
    failwith (label ^ ": object-language Exp evaluation disagrees with host weak-head evaluation")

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
let expand_let ?(fuel = 1_000_000) ?expected_type:_ label syntax =
  let binder, annotation, rhs_syntax, body_syntax =
    match syntax with
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        binder, annotation, rhs, body
    | _ -> failwith (label ^ ": expected a let binding")
  in
  let a = Parser.ty annotation in
  let rhs, rhs_ty, _ = compile_closed ~fuel ~expected_type:a label rhs_syntax in
  if not (Calculus.type_equal a rhs_ty) then
    failwith (label ^ ": annotation disagrees with rhs type");
  let check_host_application_body () =
    let body = Parser.term body_syntax in
    ignore (Calculus.type_of [] [] (App (Lam (binder, a, body), rhs)))
  in
  let b, continuation, core_body = match body_syntax with
    | EAtom name when name = binder ->
        a, TyLam ("V", kstarfun,
          Lam ("let-bound", pexp_ty (TVar "V") a, Var "let-bound")),
        Var binder
    | EList [EAtom "app"; EAtom fn; arg_syntax] when fn = binder ->
        (match Calculus.normalize rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let arg, arg_actual, _ = compile_closed ~fuel ~expected_type:arg_ty label arg_syntax in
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
  let object_type = Calculus.type_of [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty b)) then
    failwith (label ^ ": object-language macro changed the result type");
  let expected_repr = quote_exp host_expansion in
  if not (quotation_alpha_equal (eval_expansion fuel object_expansion)
      (eval_expansion fuel expected_repr)) then
    failwith (label ^ ": object-language expansion disagrees with host desugaring");
  let actual_type = Calculus.type_of [] [] host_expansion in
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

let try_expand_let ?(fuel = 1_000_000) ?expected_type label syntax =
  match syntax with
  | EList [EAtom "let"; EList [EAtom binder; _; _]; body]
    when supported_body binder body -> Some (expand_let ~fuel ?expected_type label syntax)
  | _ -> None

let verified_result ?(fuel = 1_000_000) label form core_program result_type object_expansion =
  let object_type = Calculus.type_of [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty result_type)) then
    failwith (label ^ ": object-language expansion changed its result type");
  let expected = quote_exp core_program in
  if not (quotation_alpha_equal (eval_expansion fuel object_expansion)
      (eval_expansion fuel expected)) then
    failwith (label ^ ": object-language expansion disagrees with explicit core");
  let core_type = Calculus.type_of [] [] core_program in
  if not (Calculus.type_equal core_type result_type) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form; core_program; result_type; object_expansion }

let expand_if ?(fuel = 1_000_000) ?expected_type label syntax =
  let condition_syntax, yes_syntax, no_syntax = match syntax with
    | EList [EAtom "if"; condition; yes; no] -> condition, yes, no
    | _ -> failwith (label ^ ": expected an if form")
  in
  let condition, condition_type, _ = compile_closed ~fuel label condition_syntax in
  let compile_branch branch = compile_closed ~fuel ?expected_type label branch in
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
  verified_result ~fuel label "if" core_program result_type object_expansion

(* First binder-aware expansion slice: the bound variable is supplied as the
   abstraction's PExp argument and closed operands are quoted; the object-
   language PExp worker builds the body without closing over a host AST. *)
let expand_if_under_lambda ?(fuel = 1_000_000) ?expected_type label syntax =
  let name, annotation, condition_syntax, yes_syntax, no_syntax =
    match syntax with
    | EList [EAtom "lam"; EList [EAtom name; annotation];
        EList [EAtom "if"; condition; yes; no]] ->
        name, annotation, condition, yes, no
    | _ -> failwith (label ^ ": expected a lambda whose body is an if form")
  in
  let arg_ty = Parser.ty annotation in
  if Calculus.kind_of [] arg_ty <> Star then
    failwith (label ^ ": lambda parameter type must have kind *");
  let context = [name, arg_ty] in
  let compile_open syntax =
    let term = Parser.term syntax in
    term, Calculus.type_of [] context term
  in
  let condition, condition_ty = compile_open condition_syntax in
  let yes, result_ty = compile_open yes_syntax in
  let no, no_ty = compile_open no_syntax in
  if not (Calculus.type_equal condition_ty bool_ty) then
    failwith (label ^ ": if condition must have type Bool");
  if not (Calculus.type_equal result_ty no_ty) then
    failwith (label ^ ": if branches must have the same type");
  let function_ty = Arrow (arg_ty, result_ty) in
  (match expected_type with
   | Some expected when not (Calculus.type_equal expected function_ty) ->
       failwith (label ^ ": expanded lambda does not have the expected type")
   | _ -> ());
  let core_program = Lam (name, arg_ty,
    App (App (TyApp (condition, result_ty), yes), no)) in
  let v = TVar "IfOpenV" in
  let open_operand source_term =
    match source_term with
    | Var variable when variable = name -> Var name
    | _ when Calculus.free_term_vars source_term = [] ->
        TyApp (quote_exp source_term, v)
    | _ ->
        failwith (label ^ ": this binder-aware slice supports only the bound variable or closed operands")
  in
  let condition_repr = open_operand condition
  and yes_repr = open_operand yes
  and no_repr = open_operand no in
  let body_repr = apps (tyapps if_pexp [result_ty; v])
      [condition_repr; yes_repr; no_repr] in
  let object_expansion = TyLam ("IfOpenV", kstarfun,
    make_abs (TVar "IfOpenV") arg_ty result_ty
      (Lam (name, pexp_ty (TVar "IfOpenV") arg_ty, body_repr))) in
  verified_result ~fuel label "if-under-lambda" core_program function_ty
    object_expansion

let expand_when_under_lambda ?(fuel = 1_000_000) ?expected_type label syntax =
  let name, annotation, condition_syntax, body_syntax =
    match syntax with
    | EList [EAtom "lam"; EList [EAtom name; annotation];
        EList [EAtom "when"; condition; body]] ->
        name, annotation, condition, body
    | _ -> failwith (label ^ ": expected a lambda whose body is a when form")
  in
  let arg_ty = Parser.ty annotation in
  if Calculus.kind_of [] arg_ty <> Star then
    failwith (label ^ ": lambda parameter type must have kind *");
  let context = [name, arg_ty] in
  let compile_open syntax =
    let term = Parser.term syntax in
    term, Calculus.type_of [] context term
  in
  let condition, condition_ty = compile_open condition_syntax in
  let body, body_ty = compile_open body_syntax in
  if not (Calculus.type_equal condition_ty bool_ty) then
    failwith (label ^ ": when condition must have type Bool");
  if not (Calculus.type_equal body_ty bool_ty) then
    failwith (label ^ ": when body must have type Bool");
  let function_ty = Arrow (arg_ty, bool_ty) in
  (match expected_type with
   | Some expected when not (Calculus.type_equal expected function_ty) ->
       failwith (label ^ ": expanded lambda does not have the expected type")
   | _ -> ());
  let core_program = Lam (name, arg_ty,
    App (App (TyApp (condition, bool_ty), body), bool_term false)) in
  let v = TVar "WhenOpenV" in
  let open_operand source_term =
    match source_term with
    | Var variable when variable = name -> Var name
    | _ when Calculus.free_term_vars source_term = [] ->
        TyApp (quote_exp source_term, v)
    | _ ->
        failwith (label ^ ": this binder-aware slice supports only the bound variable or closed operands")
  in
  let condition_repr = open_operand condition
  and body_repr = open_operand body in
  let body_repr = apps (tyapps when_pexp [v]) [condition_repr; body_repr] in
  let object_expansion = TyLam ("WhenOpenV", kstarfun,
    make_abs (TVar "WhenOpenV") arg_ty bool_ty
      (Lam (name, pexp_ty (TVar "WhenOpenV") arg_ty, body_repr))) in
  verified_result ~fuel label "when-under-lambda" core_program function_ty
    object_expansion

let expand_when ?(fuel = 1_000_000) label syntax =
  let condition_syntax, body_syntax = match syntax with
    | EList [EAtom "when"; condition; body] -> condition, body
    | _ -> failwith (label ^ ": expected a when form")
  in
  let condition, condition_type, _ = compile_closed ~fuel label condition_syntax in
  let body, body_type, _ = compile_closed ~fuel label body_syntax in
  if not (Calculus.type_equal condition_type bool_ty) then
    failwith (label ^ ": when condition must have type Bool");
  if not (Calculus.type_equal body_type bool_ty) then
    failwith (label ^ ": when body must have type Bool");
  let object_expansion = apps when_expander [quote_exp condition; quote_exp body] in
  let core_program = App (App (TyApp (condition, bool_ty), body), bool_term false) in
  verified_result ~fuel label "when" core_program bool_ty object_expansion

type extension_handler =
  fuel:int -> label:string -> expected_type:ty option -> expr -> verified_expansion option

let extension_registry : (string * extension_handler) list ref = ref []

let register_extension name handler =
  if List.mem_assoc name !extension_registry then
    invalid_arg ("surface extension already registered: " ^ name);
  extension_registry := !extension_registry @ [name, handler]

let registered_extension name = List.mem_assoc name !extension_registry

let validate_extension_output ~fuel label result =
  let object_type = Calculus.type_of [] [] result.object_expansion in
  if not (Calculus.type_equal object_type (exp_ty result.result_type)) then
    failwith (label ^ ": extension result is not an Exp at its declared type");
  let core_type = Calculus.type_of [] [] result.core_program in
  if not (Calculus.type_equal core_type result.result_type) then
    failwith (label ^ ": extension core program does not have its declared type");
  let expected = quote_exp result.core_program in
  if not (quotation_alpha_equal (eval_expansion fuel result.object_expansion)
      (eval_expansion fuel expected)) then
    failwith (label ^ ": extension Exp disagrees with its checked core program");
  result

let check_expected_type label expected_type result =
  match expected_type with
  | None -> ()
  | Some expected ->
      (try Calculus.check [] [] result.core_program expected with
       | Calculus.Error message ->
           failwith (label ^ ": extension result does not satisfy expected type: " ^ message));
      if not (Calculus.type_equal result.result_type expected) then
        failwith (label ^ ": extension result declares a type different from the expected type")

let try_expand ?(fuel = 1_000_000) ?expected_type label syntax =
  match syntax with
  | EList (EAtom name :: _) ->
      (match List.assoc_opt name !extension_registry with
       | None -> None
       | Some handler ->
           Option.map (fun result ->
             let result = validate_extension_output ~fuel label result in
             check_expected_type label expected_type result;
             result)
           (handler ~fuel ~label ~expected_type syntax))
  | _ -> None

let rec contains_surface_extension = function
  | EList (EAtom name :: _) when registered_extension name -> true
  | EList forms -> List.exists contains_surface_extension forms
  | _ -> false

let compile_closed_impl fuel label expected_type syntax =
  match try_expand ~fuel ?expected_type label syntax with
  | Some result -> result.core_program, result.result_type, true
  | None ->
      let term, had_nested_expansion = match syntax with
        | EList [EAtom "lam"; EList [_; _];
            EList (EAtom "if" :: _ as if_form)]
          when contains_surface_extension (EList if_form) ->
            let result = expand_if_under_lambda ~fuel ?expected_type label syntax in
            result.core_program, true
        | EList [EAtom "lam"; EList [_; _];
            EList (EAtom "when" :: _ as when_form)]
          when contains_surface_extension (EList when_form) ->
            let result = expand_when_under_lambda ~fuel ?expected_type label syntax in
            result.core_program, true
        | EList [EAtom "app"; fn; arg] ->
            let fn, fn_type, fn_expanded = compile_closed ~fuel label fn in
            let arg, _, arg_expanded = match Calculus.normalize fn_type with
              | Arrow (domain, _) ->
                  (match try_expand ~fuel ~expected_type:domain label arg with
                   | Some result -> result.core_program, result.result_type, true
                   | None -> compile_closed ~fuel label arg)
              | _ -> compile_closed ~fuel label arg
            in
            App (fn, arg), fn_expanded || arg_expanded
        | EList [EAtom "tapp"; fn; arg] ->
            let fn, _, expanded = compile_closed ~fuel label fn in
            TyApp (fn, Parser.ty arg), expanded
        | EList [EAtom "fold"; family; index; payload] ->
            let payload, _, expanded = compile_closed ~fuel label payload in
            Fold (Parser.ty family, Parser.ty index, payload), expanded
        | EList [EAtom "unfold"; family; index; payload] ->
            let payload, _, expanded = compile_closed ~fuel label payload in
            Unfold (Parser.ty family, Parser.ty index, payload), expanded
        | EList [EAtom "fix"; index; fn] ->
            let fn, _, expanded = compile_closed ~fuel label fn in
            Parser.fix_term (Parser.ty index) fn, expanded
        | EList (EAtom ("lam" | "tlam") :: _ as forms)
          when contains_surface_extension (EList forms) ->
            failwith (label ^ ": nested surface expansion under a binder requires an open-context bridge")
        | _ -> Parser.term syntax, false
      in
      let inferred = Calculus.type_of [] [] term in
      (match expected_type with
       | None -> term, inferred, had_nested_expansion
       | Some expected ->
           (try Calculus.check [] [] term expected with
            | Calculus.Error message -> failwith (label ^ ": " ^ message));
           term, expected, had_nested_expansion)

let () =
  register_extension "let"
    (fun ~fuel ~label ~expected_type syntax ->
      try_expand_let ~fuel ?expected_type label syntax);
  register_extension "if"
    (fun ~fuel ~label ~expected_type syntax ->
      Some (expand_if ~fuel ?expected_type label syntax));
  register_extension "when"
    (fun ~fuel ~label ~expected_type:_ syntax -> Some (expand_when ~fuel label syntax));
  compile_closed_runner := compile_closed_impl
