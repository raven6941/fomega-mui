open Syntax
open Typed_exp

exception Expansion_fuel_exhausted of { phase : string; limit : int; consumed : int }
exception Generated_runtime_fuel_exhausted of {
  phase : string; limit : int; consumed : int
}
exception Compilation_limit_exhausted of {
  phase : string; code : string; limit : int; consumed : int; source : string;
}
exception Expected_type_mismatch of ty * ty

type template_budget = { template_limit : int; mutable template_remaining : int }

type compilation_limits = {
  source_bytes : int;
  parser_nodes : int;
  parser_depth : int;
  lexical_resolution_nodes : int;
  expansion_created_nodes : int;
  module_visits : int;
  surface_substitution_nodes : int;
  generated_core_nodes : int;
  output_bytes : int;
  checker_work : int;
  normalization_work : int;
}
type compilation_usage = {
  limits : compilation_limits;
  mutable source_bytes : int;
  mutable parser_nodes : int;
  mutable parser_depth : int;
  mutable lexical_resolution_nodes : int;
  mutable expansion_created_nodes : int;
  mutable module_visits : int;
  mutable surface_substitution_nodes : int;
  mutable generated_core_nodes : int;
  mutable checker_work : int;
  mutable normalization_work : int;
  mutable source : string;
  source_cache : (string, string) Hashtbl.t;
}


type verified_expansion = {
  form : string;
  core_program : term;
  result_type : ty;
  object_expansion : term;
  typed_representation : term option;
}

type contextual_operand_compiler =
  kind_context:Calculus.kctx -> term_context:Calculus.tctx ->
  representation_context:(string * term) list -> resolve_type:(ty -> ty) ->
  expected_type:ty option -> expr -> term * ty * term

type extension_handler =
  fuel:int -> label:string -> expected_type:ty option ->
  kind_context:Calculus.kctx -> term_context:Calculus.tctx ->
  representation_context:(string * term) list -> resolve_type:(ty -> ty) ->
  contextual_operand_compiler -> expr -> verified_expansion option

type surface_extension_handler =
  fuel:int -> label:string -> expected_type:ty option -> expr -> expr option

type session = {
  mutable extension_registry : (string * extension_handler) list;
  mutable surface_extension_registry : (string * surface_extension_handler) list;
  mutable expansion_budget : Calculus.evaluation_budget option;
  mutable template_budget : template_budget option;
  mutable source_origins : Source_origin.t option;
  mutable compilation_usage : compilation_usage option;
  mutable legacy_forms_enabled : bool;
  mutable generated_authoritative : bool;
  mutable compile_closed_runner :
    int -> string -> ty option -> expr -> term * ty * bool;
}

let charge_calculus_work session phase =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let count, limit, code, phase_name = match phase with
        | `Checker -> usage.checker_work, usage.limits.checker_work,
            "E_CHECKER_LIMIT", "checker work"
        | `Normalization -> usage.normalization_work,
            usage.limits.normalization_work, "E_NORMALIZATION_LIMIT",
            "normalization/equality work" in
      let attempted = count + 1 in
      if attempted > limit then
        raise (Compilation_limit_exhausted {
          phase = phase_name; code; limit; consumed = attempted; source = usage.source
        });
      (match phase with
       | `Checker -> usage.checker_work <- attempted
       | `Normalization -> usage.normalization_work <- attempted)

let calculus_meter session = {
  Calculus.charge_checker = (fun () -> charge_calculus_work session `Checker);
  charge_normalization = (fun () -> charge_calculus_work session `Normalization);
}

let type_equal_for_session session =
  Calculus.type_equal ~meter:(calculus_meter session)
let kind_of_for_session session =
  Calculus.kind_of ~meter:(calculus_meter session)
let normalize_for_session session =
  Calculus.normalize ~meter:(calculus_meter session)
let type_of_for_session session ?origin_map =
  Calculus.type_of ~meter:(calculus_meter session) ?origin_map
let check_for_session session ?origin_map =
  Calculus.check ~meter:(calculus_meter session) ?origin_map
let quote_exp_for_session session term =
  quote_exp ~meter:(calculus_meter session) term
let quotation_alpha_equal_for_session session left right =
  quotation_alpha_equal ~meter:(calculus_meter session) left right

let contextual_extension_runner :
  (session -> fuel:int -> expected_type:ty option -> label:string ->
   kind_context:Calculus.kctx -> term_context:Calculus.tctx ->
   representation_context:(string * term) list -> resolve_type:(ty -> ty) ->
   contextual_operand_compiler -> expr -> verified_expansion option) ref =
  ref (fun _ ~fuel:_ ~expected_type:_ ~label:_ ~kind_context:_ ~term_context:_
    ~representation_context:_ ~resolve_type:_ _ _ -> None)

type elaboration_context = {
  session : session;
  label : string;
  fuel : int;
  kind_context : Calculus.kctx;
  term_context : Calculus.tctx;
  representation_context : (string * term) list;
  expected_type : ty option;
  resolve_type : ty -> ty;
}

type contextual_result = {
  form : string;
  core_program : term;
  result_type : ty;
  typed_representation : term option;
  object_expansion : term option;
  used_surface_extension : bool;
}

let new_session ?source_origins ?(resource_source = "<compilation>")
    ?(source_byte_limit = 64 * 1024 * 1024)
    ?(parser_node_limit = 2_000_000)
    ?(parser_depth_limit = 2_048)
    ?(lexical_resolution_limit = 2_000_000)
    ?(expansion_created_node_limit = 2_000_000)
    ?(module_visit_limit = 10_000)
    ?(substitution_limit = 1_000_000) ?(generated_node_limit = 1_000_000)
    ?(output_byte_limit = 16 * 1024 * 1024) ?(checker_work_limit = 50_000_000)
    ?(normalization_work_limit = 50_000_000) () = {
  extension_registry = [];
  surface_extension_registry = [];
  expansion_budget = None;
  template_budget = None;
  source_origins;
  compilation_usage = Some {
    limits = { source_bytes = source_byte_limit; parser_nodes = parser_node_limit;
      parser_depth = parser_depth_limit;
      lexical_resolution_nodes = lexical_resolution_limit;
      expansion_created_nodes = expansion_created_node_limit;
      module_visits = module_visit_limit;
      surface_substitution_nodes = substitution_limit;
      generated_core_nodes = generated_node_limit; output_bytes = output_byte_limit;
      checker_work = checker_work_limit; normalization_work = normalization_work_limit };
    source_bytes = 0; parser_nodes = 0; parser_depth = 0;
    lexical_resolution_nodes = 0;
    expansion_created_nodes = 0;
    module_visits = 0; surface_substitution_nodes = 0;
    generated_core_nodes = 0;
    checker_work = 0; normalization_work = 0; source = resource_source;
    source_cache = Hashtbl.create 16 };
  legacy_forms_enabled = true;
  generated_authoritative = false;
  compile_closed_runner = (fun _ _ _ _ ->
    failwith "surface expansion compiler is not initialized");
}

let register_extension session name handler =
  if List.mem_assoc name session.extension_registry ||
     List.mem_assoc name session.surface_extension_registry then
    invalid_arg ("surface extension already registered: " ^ name);
  session.extension_registry <- session.extension_registry @ [name,
    (fun ~fuel ~label ~expected_type ~kind_context:_ ~term_context:_
       ~representation_context:_ ~resolve_type:_ _compile syntax ->
      handler ~fuel ~label ~expected_type syntax)]

let register_surface_extension session name handler =
  if List.mem_assoc name session.extension_registry ||
     List.mem_assoc name session.surface_extension_registry then
    invalid_arg ("surface extension already registered: " ^ name);
  session.surface_extension_registry <-
    session.surface_extension_registry @ [name, handler]

let registered_extension session name =
  List.mem_assoc name session.extension_registry ||
  List.mem_assoc name session.surface_extension_registry

let register_contextual_extension session name handler =
  if registered_extension session name then
    invalid_arg ("surface extension already registered: " ^ name);
  session.extension_registry <- session.extension_registry @ [name, handler]

let with_expansion_budget ?(template_fuel = 10_000) session fuel action =
  match session.expansion_budget with
  | Some _ -> action ()
  | None ->
      let budget = Calculus.make_evaluation_budget fuel in
      session.expansion_budget <- Some budget;
      session.template_budget <- Some {
        template_limit = template_fuel; template_remaining = template_fuel };
      Fun.protect action ~finally:(fun () ->
        session.expansion_budget <- None;
        session.template_budget <- None)

let eval_expansion ?session ?budget fuel term =
  let budget = Option.value budget ~default:(Calculus.make_evaluation_budget fuel) in
  try
    Calculus.eval_with_budget
      ?meter:(Option.map calculus_meter session) budget term
  with
  | Calculus.Evaluation_fuel_exhausted ->
      raise (Expansion_fuel_exhausted {
        phase = "object-language expansion";
        limit = budget.Calculus.initial;
        consumed = budget.Calculus.initial - budget.Calculus.remaining })

let compile_closed session ?(fuel = 1_000_000) ?expected_type label syntax =
  with_expansion_budget session fuel (fun () ->
    session.compile_closed_runner fuel label expected_type syntax)

let register_object_syntax session ~name ~arguments ~type_parameters
    ~operands:operand_descriptors ~result_type ~handler ~reference ~expand_type:_ ~expand_types =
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
  let rec surface_type = function
    | TVar name -> EAtom name
    | Arrow (domain, codomain) ->
        EList [EAtom "->"; surface_type domain; surface_type codomain]
    | Forall (name, kind, body) ->
        EList [EAtom "forall"; EList [EAtom name; surface_kind kind]; surface_type body]
    | TLam (name, kind, body) ->
        EList [EAtom "tlam"; EList [EAtom name; surface_kind kind]; surface_type body]
    | TApp (fn, argument) -> EList [EAtom "tapp"; surface_type fn; surface_type argument]
    | TMu (family, index) -> EList [EAtom "mu"; surface_type family; surface_type index]
    | Typecase (arr, out, inside, rec_case, ty) ->
        EList [EAtom "Typecase"; surface_type arr; surface_type out;
          surface_type inside; surface_type rec_case; surface_type ty]
    | TMuOp -> EAtom "mu"
    | TTypecase -> EAtom "Typecase"
  and surface_kind = function
    | Star -> EAtom "*"
    | KArrow (domain, codomain) ->
        EList [surface_kind domain; EAtom "->"; surface_kind codomain]
  in
  let rec substitute_surface_type substitutions = function
    | EAtom name ->
        (match List.assoc_opt name substitutions with
         | Some ty -> surface_type ty
         | None -> EAtom name)
    | EList [EAtom ("forall" | "tlam" as form); EList [EAtom binder; kind]; body] ->
        let substitutions = List.remove_assoc binder substitutions in
        EList [EAtom form; EList [EAtom binder; kind];
          substitute_surface_type substitutions body]
    | EList forms -> EList (List.map (substitute_surface_type substitutions) forms)
    | EVar _ as variable -> variable
  in
  let rec substitute_surface_term_types substitutions = function
    | EList [EAtom "lam"; EList [EAtom binder; annotation]; body] ->
        EList [EAtom "lam"; EList [EAtom binder;
          substitute_surface_type substitutions annotation];
          substitute_surface_term_types substitutions body]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        EList [EAtom "let"; EList [EAtom binder;
          substitute_surface_type substitutions annotation;
          substitute_surface_term_types substitutions rhs];
          substitute_surface_term_types substitutions body]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body] ->
        let substitutions = List.remove_assoc binder substitutions in
        EList [EAtom "tlam"; EList [EAtom binder; kind];
          substitute_surface_term_types substitutions body]
    | EList [EAtom "tapp"; fn; ty] ->
        EList [EAtom "tapp"; substitute_surface_term_types substitutions fn;
          substitute_surface_type substitutions ty]
    | EList [EAtom ("fold" | "unfold" as form); family; index; payload] ->
        EList [EAtom form; substitute_surface_type substitutions family;
          substitute_surface_type substitutions index;
          substitute_surface_term_types substitutions payload]
    | EList [EAtom "fix"; ty; fn] ->
        EList [EAtom "fix"; substitute_surface_type substitutions ty;
          substitute_surface_term_types substitutions fn]
    | EList forms -> EList (List.map (substitute_surface_term_types substitutions) forms)
    | expression -> expression
  in
  register_contextual_extension session name (fun ~fuel ~label ~expected_type:_
      ~kind_context ~term_context ~representation_context ~resolve_type compile_operand syntax ->
    match syntax with
    | EList (EAtom head :: operands) when head = name
        && List.length operands = List.length arguments ->
        let substitutions = List.combine arguments operands in
        let type_arguments = List.map (fun (placeholder, binder, kind) ->
          let syntax = try List.assoc placeholder substitutions with Not_found ->
            failwith ("object syntax " ^ name ^ " is missing type argument " ^ placeholder) in
          let ty = (try Parser.ty syntax with Failure message -> failwith
              (label ^ ": invalid type argument " ^ placeholder ^ ": " ^ message))
            |> resolve_type in
          let actual_kind = try kind_of_for_session session kind_context ty with Calculus.Error message ->
            failwith (label ^ ": invalid type argument " ^ placeholder ^ ": " ^ message) in
          if actual_kind <> kind then
            failwith (label ^ ": type argument " ^ placeholder ^ " has kind " ^
              string_of_kind actual_kind ^ ", expected " ^ string_of_kind kind);
          binder, ty
        ) type_parameters in
        let instantiate_type ty = List.fold_left (fun ty (binder, argument) ->
          Calculus.subst_ty binder argument ty) ty type_arguments in
        let result_type = instantiate_type result_type in
        let compiled_arguments = List.map (function
          | Object_expression_operand (placeholder, operand_type) ->
              let operand = try List.assoc placeholder substitutions with Not_found ->
                failwith ("object syntax " ^ name ^ " is missing expression argument " ^ placeholder) in
              let operand_type = instantiate_type operand_type in
              let term, ty, representation = compile_operand ~kind_context ~term_context
                  ~representation_context ~resolve_type
                  ~expected_type:(Some operand_type) operand in
              if not (type_equal_for_session session ty operand_type) then
                failwith (label ^ ": object syntax operand has type " ^
                  string_of_ty ty ^ ", expected " ^ string_of_ty operand_type);
              term, representation
          | Object_binding_operand (binder_placeholder, body_placeholder, domain, codomain) ->
              let binder = try List.assoc binder_placeholder substitutions with Not_found ->
                failwith ("object syntax " ^ name ^ " is missing binding name " ^ binder_placeholder) in
              let binder = match binder with
                | EAtom identifier -> identifier
                | _ -> failwith (label ^ ": binding syntax " ^ name ^ " requires an identifier") in
              let body = try List.assoc body_placeholder substitutions with Not_found ->
                failwith ("object syntax " ^ name ^ " is missing binding body " ^ body_placeholder) in
              let annotation = surface_type (instantiate_type domain) in
              let lambda = EList [EAtom "lam"; EList [EAtom binder; annotation]; body] in
              let binding_type = Arrow (instantiate_type domain, instantiate_type codomain) in
              let term, ty, representation = compile_operand ~kind_context ~term_context
                  ~representation_context ~resolve_type
                  ~expected_type:(Some binding_type) lambda in
              if not (type_equal_for_session session ty binding_type) then
                failwith (label ^ ": object syntax binding has type " ^
                  string_of_ty ty ^ ", expected " ^ string_of_ty binding_type);
              term, representation
        ) operand_descriptors in
        (* Substitute descriptor type variables before inserting caller
           operands, so an identically named type variable in an operand stays
           in its caller scope. *)
        let core_program = match reference with
          | Some reference ->
              let core_syntax = substitute_surface_term_types type_arguments reference
                |> instantiate substitutions |> expand_types in
              let core_program, reference_type, _reference_representation =
                compile_operand ~kind_context ~term_context ~representation_context ~resolve_type
                  ~expected_type:(Some result_type) core_syntax in
              if not (type_equal_for_session session reference_type result_type) then
                failwith (label ^ ": object syntax reference has the wrong result type");
              core_program
          | None ->
              session.generated_authoritative <- true;
              let binder = "__generated_only_placeholder" in
              let placeholder = EList [EAtom "fix"; surface_type result_type;
                EList [EAtom "lam";
                  EList [EAtom binder; surface_type result_type]; EAtom binder]] in
              let core, placeholder_type, _ = compile_operand ~kind_context ~term_context
                ~representation_context ~resolve_type ~expected_type:(Some result_type) placeholder in
              if not (type_equal_for_session session placeholder_type result_type) then
                failwith (label ^ ": failed to construct typed generated-only placeholder");
              core
        in
        let object_handler = List.fold_left (fun handler (_, argument_type) ->
          TyApp (handler, argument_type)) handler type_arguments in
        let object_arguments = List.map (fun (_, represented) ->
          TyLam ("OpenSurfaceV", KArrow (Star, Star), represented)) compiled_arguments in
        let object_expansion =
          List.fold_left (fun fn argument -> App (fn, argument))
            object_handler object_arguments in
        let represented_result = match
            eval_expansion ~session ?budget:session.expansion_budget fuel object_expansion with
          | TyLam (v_name, _, represented) ->
              Calculus.subst_term_ty v_name (TVar "OpenSurfaceV") represented
          | _ -> failwith (label ^ ": object syntax handler did not return a polymorphic Exp")
        in
        Some { form = name; core_program; result_type; object_expansion;
          typed_representation = Some represented_result }
    | _ -> failwith (label ^ ": malformed object syntax invocation for " ^ name))

let verify_object_evaluation ?session ~fuel label core_program result_type object_expansion =
  let quote term = match session with
    | Some session -> quote_exp_for_session session term
    | None -> quote_exp term in
  let same left right = match session with
    | Some session -> quotation_alpha_equal_for_session session left right
    | None -> quotation_alpha_equal left right in
  let identity_type_operator = TLam ("Decoded", Star, TVar "Decoded") in
  let object_evaluation =
    TyApp (App (TyApp (weak_head, result_type), object_expansion),
      identity_type_operator)
    |> Calculus.eval_weak_head_with_fuel
         ?meter:(Option.map calculus_meter session) fuel
    |> eval_expansion ?session fuel
  in
  let host_evaluation =
    try Calculus.eval_weak_head_with_fuel
        ?meter:(Option.map calculus_meter session) fuel core_program with
  | Calculus.Evaluation_fuel_exhausted ->
      raise (Expansion_fuel_exhausted {
        phase = "object-language expansion"; limit = fuel; consumed = fuel })
  in
  let expected = quote host_evaluation
      |> fun exp -> TyApp (exp, identity_type_operator)
      |> eval_expansion ?session fuel in
  if not (same object_evaluation expected) then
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
   This checked decoder intentionally covers only closed Church Booleans; other
   generated result types are reported as encoded Exp observations. *)
let execute_object_boolean ?session ~fuel result_type object_expansion =
  try
  let type_equal = match session with
    | Some session -> type_equal_for_session session
    | None -> (fun left right -> Calculus.type_equal left right) in
  let quote term = match session with
    | Some session -> quote_exp_for_session session term
    | None -> quote_exp term in
  let quotation_equal left right = match session with
    | Some session -> quotation_alpha_equal_for_session session left right
    | None -> quotation_alpha_equal left right in
  if not (type_equal result_type bool_ty) then None
  else
    let identity_type_operator = TLam ("Decoded", Star, TVar "Decoded") in
    let evaluated_representation =
      TyApp (App (TyApp (weak_head, result_type), object_expansion),
        identity_type_operator)
      |> Calculus.eval_weak_head_with_fuel
           ?meter:(Option.map calculus_meter session) fuel
      |> eval_expansion ?session fuel
    in
    let represented_boolean value =
      quote (bool_term value)
      |> fun expression -> TyApp (expression, identity_type_operator)
      |> eval_expansion ?session fuel
    in
    if quotation_equal evaluated_representation (represented_boolean true)
    then Some (bool_term true)
    else if quotation_equal evaluated_representation (represented_boolean false)
    then Some (bool_term false)
    else failwith "object-language Boolean result was not a closed Church Boolean"
  with Calculus.Evaluation_fuel_exhausted ->
    raise (Generated_runtime_fuel_exhausted {
      phase = "generated artifact evaluation"; limit = fuel; consumed = fuel })

(* Return the object-language weak-head observation as a typed Exp artifact.
   This deliberately does not decode the represented result into the host AST. *)
let execute_object_expansion ?session ~fuel result_type object_expansion =
  try
  let budget = Option.bind session (fun s -> s.expansion_budget) in
  TyApp (App (TyApp (weak_head, result_type), object_expansion),
    TLam ("Decoded", Star, TVar "Decoded"))
    |> Calculus.eval_weak_head_with_fuel
         ?meter:(Option.map calculus_meter session) fuel
    |> eval_expansion ?session ?budget fuel
  with Calculus.Evaluation_fuel_exhausted ->
    raise (Generated_runtime_fuel_exhausted {
      phase = "generated artifact evaluation"; limit = fuel; consumed = fuel })

(* Reference-backed expansions are compared with the host's known lowering.
   Generated-only expansions keep the checked Exp authoritative: canonical
   Bool results use the decoder above, and other types use the observation
   path below. *)
let expand_let session ?(fuel = 1_000_000) ?expected_type:_ label syntax =
  let binder, annotation, rhs_syntax, body_syntax =
    match syntax with
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        binder, annotation, rhs, body
    | _ -> failwith (label ^ ": expected a let binding")
  in
  let a = Parser.ty annotation in
  let rhs, rhs_ty, _ = compile_closed session ~fuel ~expected_type:a label rhs_syntax in
  if not (type_equal_for_session session a rhs_ty) then
    failwith (label ^ ": annotation disagrees with rhs type");
  let check_host_application_body () =
    let body = parse_term session body_syntax in
    ignore (type_of_for_session session ?origin_map:session.source_origins [] []
      (App (Lam (binder, a, body), rhs)))
  in
  let b, continuation, core_body = match body_syntax with
    | EAtom name when name = binder ->
        a, TyLam ("V", kstarfun,
          Lam ("let-bound", pexp_ty (TVar "V") a, Var "let-bound")),
        Var binder
    | EList [EAtom "app"; EAtom fn; arg_syntax] when fn = binder ->
        (match normalize_for_session session rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let arg, arg_actual, _ = compile_closed session ~fuel ~expected_type:arg_ty label arg_syntax in
             if not (type_equal_for_session session arg_ty arg_actual) then
               failwith (label ^ ": let body argument has the wrong type");
             let arg_repr = quote_exp_for_session session arg in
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
        (match normalize_for_session session rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let y_ty = Parser.ty y_annotation in
             if not (type_equal_for_session session y_ty arg_ty) then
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
  let rhs_repr = quote_exp_for_session session rhs in
  let object_syntax =
    apps (TyApp (TyApp (make_let_syntax, a), b)) [rhs_repr; continuation]
  in
  let object_expansion =
    App (TyApp (TyApp (expand_let_syntax, a), b), object_syntax)
  in
  let object_type = type_of_for_session session ?origin_map:session.source_origins [] [] object_expansion in
  if not (type_equal_for_session session object_type (exp_ty b)) then
    failwith (label ^ ": object-language macro changed the result type");
  let expected_repr = quote_exp_for_session session host_expansion in
  if not (quotation_alpha_equal_for_session session
      (eval_expansion ~session ?budget:session.expansion_budget fuel object_expansion)
      (eval_expansion ~session ?budget:session.expansion_budget fuel expected_repr)) then
    failwith (label ^ ": object-language expansion disagrees with host desugaring");
  let actual_type = type_of_for_session session ?origin_map:session.source_origins [] [] host_expansion in
  if not (type_equal_for_session session actual_type b) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form = "let"; core_program = host_expansion; result_type = b; object_expansion;
    typed_representation = None }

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
  let object_type = type_of_for_session session ?origin_map:session.source_origins [] [] object_expansion in
  if not (type_equal_for_session session object_type (exp_ty result_type)) then
    failwith (label ^ ": object-language expansion changed its result type");
  let expected = quote_exp_for_session session core_program in
  let actual_result = eval_expansion ~session ?budget:session.expansion_budget fuel object_expansion in
  let expected_result = eval_expansion ~session ?budget:session.expansion_budget fuel expected in
  if not session.generated_authoritative &&
     not (quotation_alpha_equal_for_session session actual_result expected_result) then
    failwith (label ^ ": object-language expansion disagrees with explicit core");
  let core_type = type_of_for_session session ?origin_map:session.source_origins [] [] core_program in
  if not (type_equal_for_session session core_type result_type) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form; core_program; result_type; object_expansion; typed_representation = None }

let expand_if session ?(fuel = 1_000_000) ?expected_type label syntax =
  let condition_syntax, yes_syntax, no_syntax = match syntax with
    | EList [EAtom "if"; condition; yes; no] -> condition, yes, no
    | _ -> failwith (label ^ ": expected an if form")
  in
  let condition, condition_type, _ = compile_closed session ~fuel label condition_syntax in
  let compile_branch branch = compile_closed session ~fuel ?expected_type label branch in
  let yes, result_type, _ = compile_branch yes_syntax in
  let no, no_type, _ = compile_branch no_syntax in
  if not (type_equal_for_session session condition_type bool_ty) then
    failwith (label ^ ": if condition must have type Bool");
  if not (type_equal_for_session session result_type no_type) then
    failwith (label ^ ": if branches must have the same type");
  let syntax_node =
    apps (TyApp (make_if_syntax, result_type))
      [quote_exp_for_session session condition; quote_exp_for_session session yes; quote_exp_for_session session no]
  in
  let object_expansion = App (TyApp (expand_if_syntax, result_type), syntax_node) in
  let core_program = App (App (TyApp (condition, result_type), yes), no) in
  verified_result session ~fuel label "if" core_program result_type object_expansion

let rec resolve_core_types resolve_type origin_map term =
  let recur = resolve_core_types resolve_type origin_map in
  let rewritten = match term with
    | Var _ as term -> term
    | Lam (name, ty, body) -> Lam (name, resolve_type ty, recur body)
    | App (fn, arg) -> App (recur fn, recur arg)
    | TyLam (name, kind, body) -> TyLam (name, kind, recur body)
    | TyApp (fn, ty) -> TyApp (recur fn, resolve_type ty)
    | Fold (family, index, body) -> Fold (resolve_type family,
        resolve_type index, recur body)
    | Unfold (family, index, body) -> Unfold (resolve_type family,
        resolve_type index, recur body)
  in
  Option.iter (fun origins -> ignore (Source_origin.inherit_term origins term rewritten))
    origin_map;
  rewritten

(* A single contextual traversal builds both core and its typed PExp
   representation.  The explicit context carries the lexical environments,
   expected type, module type resolver, source map, and session resource state
   needed by every recursive case. *)
let elaborate_in_context session ?(fuel = 1_000_000) ?expected_type
    ?(representation = true)
    ?(kind_context = []) ?(term_context = []) ?(representation_context = [])
    ?(resolve_type = Fun.id) label syntax =
  let context = { session; label; fuel; kind_context; term_context;
    representation_context; expected_type; resolve_type } in
  let v = TVar "OpenSurfaceV" in
  let fresh_index = ref 0 in
  let fresh_object_name context =
    let forbidden = List.map fst context.term_context @
      List.concat_map Calculus.free_term_vars
        (List.map snd context.representation_context) in
    let rec choose () =
      let candidate = "__surface" ^ string_of_int !fresh_index in
      incr fresh_index;
      if List.mem candidate forbidden then choose () else candidate
    in choose ()
  in
  let resolve_surface_type context syntax =
    context.resolve_type (Parser.ty syntax)
  in
  let check_expected context inferred =
    match context.expected_type with
    | Some expected when not (type_equal_for_session session inferred expected) ->
        raise (Expected_type_mismatch (inferred, expected))
    | Some _ -> inferred
    | None -> inferred
  in
  let attach_origin context syntax term =
    Option.iter (fun origins ->
      Option.iter (fun origin -> Source_origin.set_term origins term origin)
        (Source_origin.find_expr origins syntax)) context.session.source_origins;
    term
  in
  let rec compile context syntax =
    let kctx = context.kind_context in
    let terms = context.term_context in
    let repr_env = context.representation_context in
    let child ?(kind_context = kctx) ?(term_context = terms)
        ?(representation_context = repr_env) ?(expected_type = None) () =
      { context with kind_context; term_context; representation_context;
        expected_type }
    in
    let resolve ty_syntax = resolve_surface_type context ty_syntax in
    let finish core inferred representation used_surface_extension =
      let result_type = check_expected context inferred in
      attach_origin context syntax core,
      result_type,
      representation,
      used_surface_extension
    in
    try match syntax with
    | EList (EAtom name :: _) when List.mem_assoc name context.session.extension_registry ->
        let compile_operand ~kind_context ~term_context ~representation_context
            ~resolve_type ~expected_type operand =
          let core, ty, represented, _ = compile
              { (child ~kind_context ~term_context ~representation_context
                 ~expected_type ()) with resolve_type } operand in
          core, ty, represented
        in
        (match !contextual_extension_runner context.session ~fuel:context.fuel
              ~expected_type:context.expected_type ~label:context.label
              ~kind_context:kctx ~term_context:terms ~representation_context:repr_env
              ~resolve_type:context.resolve_type compile_operand syntax with
         | Some result ->
             finish result.core_program result.result_type
               (Option.value result.typed_representation ~default:
                 (quote_pexp_in_context ~meter:(calculus_meter session) ~kind_context:kctx v terms repr_env
                   result.core_program)) true
         | None -> failwith (context.label ^ ": registered syntax handler declined " ^ name))
    | EList [EAtom "tlam"; EList [EAtom name; kind_syntax]; body] ->
        let kind = Parser.kind kind_syntax in
        let expected_body = match context.expected_type with
          | Some expected ->
              (match normalize_for_session session expected with
               | Forall (expected_name, expected_kind, expected_body)
                 when expected_kind = kind ->
                   Some (Calculus.subst_ty expected_name (TVar name) expected_body)
               | _ -> None)
          | None -> None
        in
        let body_core, body_ty, body_repr, body_expanded =
          compile (child ~kind_context:((name, kind) :: kctx)
            ~expected_type:expected_body ()) body in
        let result_ty = Forall (name, kind, body_ty) in
        let core = TyLam (name, kind, body_core) in
        let represented_body = TyLam (name, kind, body_repr) in
        let represented = make_tabs v result_ty
            (is_all_term result_ty) (strip_all_term result_ty)
            (under_all_term result_ty) represented_body in
        finish core result_ty represented body_expanded
    | EAtom name when List.mem_assoc name terms ->
        let variable_ty = List.assoc name terms in
        let result_ty = check_expected context variable_ty in
        (match List.assoc_opt name repr_env with
         | Some represented_value ->
             finish (Var name) result_ty represented_value false
         | None -> failwith (context.label ^
             ": missing open representation for variable " ^ name))
    | EList [EAtom "lam"; EList [EAtom name; annotation]; body] ->
        let argument_ty = resolve annotation in
        if kind_of_for_session session kctx argument_ty <> Star then
          failwith (context.label ^ ": lambda parameter type must have kind *");
        let expected_body = match context.expected_type with
          | Some expected ->
              (match normalize_for_session session expected with
               | Arrow (domain, codomain)
                 when type_equal_for_session session argument_ty domain -> Some codomain
               | Arrow _ -> failwith (context.label ^
                   ": lambda annotation disagrees with expected function domain")
               | _ -> None)
          | None -> None
        in
        let inner_terms = (name, argument_ty) :: terms in
        let object_name = fresh_object_name { context with term_context = inner_terms } in
        let body_core, body_ty, body_repr, body_expanded =
          compile (child ~term_context:inner_terms
            ~representation_context:((name, Var object_name) :: repr_env)
            ~expected_type:expected_body ()) body in
        let core = Lam (name, argument_ty, body_core) in
        let represented = make_abs v argument_ty body_ty
            (Lam (object_name, pexp_ty v argument_ty, body_repr)) in
        finish core (Arrow (argument_ty, body_ty)) represented body_expanded
    | EList [EAtom "if"; condition; yes; no] when context.session.legacy_forms_enabled ->
        let condition_core, condition_ty, condition_repr, condition_expanded =
          compile (child ()) condition in
        let yes_core, yes_ty, yes_repr, yes_expanded =
          compile (child ~expected_type:context.expected_type ()) yes in
        let no_core, no_ty, no_repr, no_expanded =
          (try compile (child ~expected_type:(Some yes_ty) ()) no with
           | Expected_type_mismatch _ -> failwith
               (context.label ^ ": if branches must have the same type")) in
        if not (type_equal_for_session session condition_ty bool_ty) then
          failwith (context.label ^
            ": if condition: expected a Bool expression (if condition must have type Bool)");
        if not (type_equal_for_session session yes_ty no_ty) then
          failwith (context.label ^ ": if branches must have the same type");
        let core = App (App (TyApp (condition_core, yes_ty), yes_core), no_core) in
        let represented = apps (tyapps if_pexp [yes_ty; v])
            [condition_repr; yes_repr; no_repr] in
        finish core yes_ty represented
          true
    | EList [EAtom "when"; condition; body] when context.session.legacy_forms_enabled ->
        let condition_core, condition_ty, condition_repr, condition_expanded =
          compile (child ()) condition in
        let body_core, body_ty, body_repr, body_expanded =
          compile (child ()) body in
        if not (type_equal_for_session session condition_ty bool_ty) then
          failwith (context.label ^
            ": when condition: expected a Bool expression (when condition must have type Bool)");
        if not (type_equal_for_session session body_ty bool_ty) then
          failwith (context.label ^
            ": when body: expected a Bool expression (when body must have type Bool)");
        let core = App (App (TyApp (condition_core, bool_ty), body_core), bool_term false) in
        let represented = apps (tyapps when_pexp [v]) [condition_repr; body_repr] in
        finish core bool_ty represented true
    | EList [EAtom "let"; EList [EAtom name; annotation; rhs]; body]
      when context.session.legacy_forms_enabled ->
        let binding_ty = resolve annotation in
        if kind_of_for_session session kctx binding_ty <> Star then
          failwith (context.label ^ ": let annotation must have kind *");
        let rhs_core, rhs_ty, rhs_repr, _rhs_expanded =
          (try compile (child ~expected_type:(Some binding_ty) ()) rhs with
           | Expected_type_mismatch _ -> failwith
               (context.label ^ ": let annotation disagrees with rhs type")) in
        if not (type_equal_for_session session binding_ty rhs_ty) then
          failwith (context.label ^ ": let annotation disagrees with rhs type");
        let inner_terms = (name, binding_ty) :: terms in
        let object_name = fresh_object_name { context with term_context = inner_terms } in
        let body_core, body_ty, body_repr, _body_expanded =
          compile (child ~term_context:inner_terms
            ~representation_context:((name, Var object_name) :: repr_env)
            ~expected_type:context.expected_type ()) body in
        let core = App (Lam (name, binding_ty, body_core), rhs_core) in
        let continuation = Lam (object_name, pexp_ty v binding_ty, body_repr) in
        let represented = apps (tyapps let_pexp [binding_ty; body_ty; v])
            [rhs_repr; continuation] in
        finish core body_ty represented true
    | EList [EAtom "app"; fn; arg] ->
        let fn_core, fn_ty, fn_repr, fn_expanded =
          compile (child ()) fn in
        (match normalize_for_session session fn_ty with
         | Arrow (domain, codomain) ->
             let arg_core, arg_ty, arg_repr, arg_expanded =
               (try compile (child ~expected_type:(Some domain) ()) arg with
                | Expected_type_mismatch (actual, expected) ->
                    failwith (context.label ^ ": function argument type mismatch: " ^
                      string_of_ty (normalize_for_session session actual) ^ " vs " ^
                      string_of_ty (normalize_for_session session expected))) in
             if not (type_equal_for_session session domain arg_ty) then
               failwith (context.label ^ ": application argument has type " ^
                 string_of_ty arg_ty ^ ", expected " ^ string_of_ty domain);
             finish (App (fn_core, arg_core)) codomain
               (make_app v domain codomain fn_repr arg_repr)
               (fn_expanded || arg_expanded)
         | _ -> failwith (context.label ^ ": application expects a function"))
    | EList [EAtom "tapp"; fn; argument_ty_syntax] ->
        let argument_ty = resolve argument_ty_syntax in
        let fn_core, fn_ty, fn_repr, fn_expanded = compile (child ()) fn in
        (match normalize_for_session session fn_ty with
         | Forall (name, kind, body_ty) ->
             if kind_of_for_session session kctx argument_ty <> kind then
               failwith (context.label ^
                 ": type application argument has the wrong kind for quantified binder");
             let result_ty = Calculus.subst_ty name argument_ty body_ty in
             let core = TyApp (fn_core, argument_ty) in
             let represented = make_tapp v fn_ty result_ty
                 (is_all_term fn_ty) (inst_term fn_ty argument_ty) fn_repr in
             finish core result_ty represented fn_expanded
         | _ -> failwith (context.label ^ ": type application function is not polymorphic"))
    | EList [EAtom "fold"; family_syntax; index_syntax; payload] ->
        let family = resolve family_syntax and index = resolve index_syntax in
        if kind_of_for_session session kctx family <> kmuop ||
           kind_of_for_session session kctx index <> Star then
          failwith (context.label ^ ": fold expects a recursive family and a type index");
        let expected_payload = mu_unfolded family index in
        let payload_core, payload_ty, payload_repr, payload_expanded =
          (try compile (child ~expected_type:(Some expected_payload) ()) payload with
           | Expected_type_mismatch _ -> failwith
               (context.label ^ ": fold payload type mismatch")) in
        if not (type_equal_for_session session payload_ty expected_payload) then
          failwith (context.label ^ ": fold payload has the wrong unfolded type");
        finish (Fold (family, index, payload_core)) (TMu (family, index))
          (make_fold v family index payload_repr) payload_expanded
    | EList [EAtom "unfold"; family_syntax; index_syntax; payload] ->
        let family = resolve family_syntax and index = resolve index_syntax in
        if kind_of_for_session session kctx family <> kmuop ||
           kind_of_for_session session kctx index <> Star then
          failwith (context.label ^ ": unfold expects a recursive family and a type index");
        let payload_core, payload_ty, payload_repr, payload_expanded =
          (try compile (child ~expected_type:(Some (TMu (family, index))) ()) payload with
           | Expected_type_mismatch _ -> failwith
               (context.label ^ ": unfold expects a value of the corresponding recursive type")) in
        if not (type_equal_for_session session payload_ty (TMu (family, index))) then
          failwith (context.label ^ ": unfold expects a value of the corresponding recursive type");
        finish (Unfold (family, index, payload_core))
          (mu_unfolded family index) (make_unfold v family index payload_repr)
          payload_expanded
    | EList [EAtom "fix"; annotation; fn] ->
        let recursive_type = resolve annotation in
        if kind_of_for_session session kctx recursive_type <> Star then
          failwith (context.label ^ ": fix annotation must have kind *");
        let function_type = Arrow (recursive_type, recursive_type) in
        let fn_core, fn_ty, _fn_repr, fn_expanded =
          (try compile (child ~expected_type:(Some function_type) ()) fn with
           | Expected_type_mismatch _ -> failwith
               (context.label ^ ": fix function has the wrong type")) in
        if not (type_equal_for_session session fn_ty function_type) then
          failwith (context.label ^ ": fix function has the wrong type");
        let core = Parser.fix_term recursive_type fn_core in
        let represented = quote_pexp_in_context ~meter:(calculus_meter session) ~kind_context:kctx v
            terms repr_env core in
        finish core recursive_type represented fn_expanded
    | _ ->
        let rewritten = match syntax with
          | EList (EAtom name :: _) ->
              (match List.assoc_opt name context.session.surface_extension_registry with
               | Some handler ->
                   (match handler ~fuel:context.fuel ~label:context.label
                       ~expected_type:context.expected_type syntax with
                    | Some rewritten ->
                        if rewritten = syntax then
                          failwith (context.label ^ ": surface extension " ^ name ^
                            " returned its input unchanged");
                        Option.iter (fun origins -> ignore
                          (Source_origin.transfer_expr_origins origins syntax rewritten))
                          context.session.source_origins;
                        let core, ty, representation, _nested_extension =
                          compile context rewritten in
                        Some (core, ty, representation)
                    | None ->
                        failwith (context.label ^ ": surface extension " ^ name ^
                          " declined this invocation"))
               | None -> None)
          | _ -> None
        in
        (match rewritten with
         | Some (core, ty, representation) -> core, ty, representation, true
         | None ->
        if contains_surface_extension context.session syntax then
        let compile_operand ~kind_context ~term_context ~representation_context
            ~resolve_type ~expected_type operand =
          let core, ty, represented, _ =
            compile { (child ~kind_context ~term_context ~representation_context
              ~expected_type ()) with resolve_type } operand in
          core, ty, represented
        in
        (match !contextual_extension_runner context.session ~fuel:context.fuel
              ~expected_type:context.expected_type ~label:context.label
              ~kind_context:kctx ~term_context:terms ~representation_context:repr_env
              ~resolve_type:context.resolve_type
              compile_operand syntax with
           | Some result ->
               let representation = match result.typed_representation with
                 | Some represented -> represented
                 | None -> quote_pexp_in_context ~meter:(calculus_meter session) ~kind_context:kctx v
                     terms repr_env result.core_program in
               finish result.core_program result.result_type representation true
           | None -> failwith (context.label ^
               ": unsupported contextual surface extension"))
        else
          let core = try parse_term context.session syntax with
            | Parser.Parse_error _ | Failure _ ->
                failwith (context.label ^ ": unsupported surface form")
          in
          let core = resolve_core_types context.resolve_type context.session.source_origins core in
          let result_ty = match context.expected_type with
            | None -> type_of_for_session session ?origin_map:context.session.source_origins kctx terms core
            | Some expected ->
                check_for_session session ?origin_map:context.session.source_origins kctx terms core expected;
                expected
          in
          finish core result_ty
            (quote_pexp_in_context ~meter:(calculus_meter session) ~kind_context:kctx v terms repr_env core) false)
    with Calculus.Error message ->
      (match context.session.source_origins with
       | Some origins ->
           (match Source_origin.find_expr origins syntax with
            | Some origin -> raise (Calculus.Located_error (origin, message))
            | None -> raise (Calculus.Error message))
       | None -> raise (Calculus.Error message))
  in
  let root_core, root_ty, root_repr, used_surface_extension =
    try compile context syntax with
    | Expected_type_mismatch (inferred, expected) ->
        failwith (label ^ ": inferred type " ^
          string_of_ty (normalize_for_session session inferred) ^ ", expected " ^
          string_of_ty (normalize_for_session session expected))
  in
  check_for_session session ?origin_map:session.source_origins kind_context term_context
    root_core root_ty;
  let object_expansion = if representation then
      Some (TyLam ("OpenSurfaceV", kstarfun, root_repr)) else None in
  Option.iter (fun _ ->
    check_for_session session ?origin_map:session.source_origins
      (("OpenSurfaceV", kstarfun) :: kind_context) term_context
      root_repr (pexp_ty v root_ty);
    check_for_session session ?origin_map:session.source_origins kind_context term_context
      (Option.get object_expansion) (exp_ty root_ty)) object_expansion;
  { form = "contextual"; core_program = root_core; result_type = root_ty;
    typed_representation = (if representation then Some root_repr else None);
    object_expansion; used_surface_extension }

let expand_open_surface_under_lambda session ?(fuel = 1_000_000) ?expected_type label syntax =
  (match syntax with
   | EList (EAtom ("lam" | "tlam") :: _) -> ()
   | _ -> failwith (label ^ ": open surface expansion requires a binder"));
  let result = elaborate_in_context session ~fuel ?expected_type label syntax in
  if result.used_surface_extension then
    (match result.object_expansion with
     | Some object_expansion -> ignore (verified_result session ~fuel label
         "open-surface" result.core_program result.result_type object_expansion)
     | None -> failwith (label ^ ": extension has no checked representation"));
  result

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
  if not (type_equal_for_session session condition_type bool_ty) then
    failwith (label ^ ": when condition must have type Bool");
  if not (type_equal_for_session session body_type bool_ty) then
    failwith (label ^ ": when body must have type Bool");
  let object_expansion = apps when_expander [quote_exp_for_session session condition; quote_exp_for_session session body] in
  let core_program = App (App (TyApp (condition, bool_ty), body), bool_term false) in
  verified_result session ~fuel label "when" core_program bool_ty object_expansion

let validate_extension_output session ~fuel label
    (result : verified_expansion) : verified_expansion =
  let object_type = type_of_for_session session ?origin_map:session.source_origins [] [] result.object_expansion in
  if not (type_equal_for_session session object_type (exp_ty result.result_type)) then
    failwith (label ^ ": extension result is not an Exp at its declared type");
  let core_type = type_of_for_session session ?origin_map:session.source_origins [] [] result.core_program in
  if not (type_equal_for_session session core_type result.result_type) then
    failwith (label ^ ": extension core program does not have its declared type");
  let expected = quote_exp_for_session session result.core_program in
  if not (quotation_alpha_equal_for_session session
      (eval_expansion ~session ?budget:session.expansion_budget fuel result.object_expansion)
      (eval_expansion ~session ?budget:session.expansion_budget fuel expected)) then
    failwith (label ^ ": extension Exp disagrees with its checked core program");
  result

let check_expected_type session ?origin_map label expected_type
    (result : verified_expansion) =
  match expected_type with
  | None -> ()
  | Some expected ->
      (try check_for_session session ?origin_map [] [] result.core_program expected with
       | Calculus.Error message ->
           failwith (label ^ ": extension result does not satisfy expected type: " ^ message));
      if not (type_equal_for_session session result.result_type expected) then
        failwith (label ^ ": extension result declares a type different from the expected type")

let try_expand session ?(fuel = 1_000_000) ?expected_type label syntax
    : verified_expansion option =
  let compile_operand ~kind_context ~term_context ~representation_context
      ~resolve_type ~expected_type syntax =
    let result = elaborate_in_context session ~fuel ?expected_type ~kind_context
        ~term_context ~representation_context ~resolve_type label syntax in
    match result.typed_representation with
    | Some represented -> result.core_program, result.result_type, represented
    | None -> failwith (label ^ ": extension operand has no typed representation")
  in
  match syntax with
  | EList (EAtom name :: _) ->
      (match List.assoc_opt name session.extension_registry with
       | None -> None
       | Some handler ->
           Option.map (fun result ->
             let result = validate_extension_output session ~fuel label result in
             check_expected_type session ?origin_map:session.source_origins label expected_type result;
             result)
           (handler ~fuel ~label ~expected_type ~kind_context:[] ~term_context:[]
             ~representation_context:[] ~resolve_type:Fun.id compile_operand syntax))
  | _ -> None

let () = contextual_extension_runner := (fun session ~fuel ~expected_type ~label
    ~kind_context ~term_context ~representation_context ~resolve_type compile_operand syntax ->
    match syntax with
    | EList (EAtom name :: _) ->
        (match List.assoc_opt name session.extension_registry with
         | None -> None
         | Some handler ->
             handler ~fuel ~label ~expected_type ~kind_context ~term_context
               ~representation_context ~resolve_type
               compile_operand syntax)
    | _ -> None)

let compile_closed_impl session fuel label expected_type syntax =
  match try_expand session ~fuel ?expected_type label syntax with
  | Some result -> result.core_program, result.result_type, true
  | None ->
      let result = elaborate_in_context session ~fuel ?expected_type label syntax in
      if result.used_surface_extension then
        (match result.object_expansion with
         | Some object_expansion -> ignore (verified_result session ~fuel label
             result.form result.core_program result.result_type object_expansion)
         | None -> failwith (label ^ ": extension has no checked representation"));
      result.core_program, result.result_type, result.used_surface_extension

let compile_contextual session ?(fuel = 1_000_000) ?expected_type
    ?(representation = true)
    ?(kind_context = []) ?(term_context = []) ?(representation_context = [])
    ?(resolve_type = Fun.id) label syntax =
  with_expansion_budget session fuel (fun () ->
    let result = elaborate_in_context session ~fuel ?expected_type ~representation ~kind_context
        ~term_context ~representation_context ~resolve_type label syntax in
    let result = match syntax with
      | EList (EAtom ("let" | "if" | "when" as form) :: _) ->
          { result with form }
      | EList (EAtom form :: _)
        when List.mem_assoc form session.surface_extension_registry ->
          { result with form }
      | EList (EAtom form :: _)
        when List.mem_assoc form session.extension_registry ->
          { result with form }
      | _ when result.used_surface_extension -> { result with form = "nested" }
      | _ -> result
    in
    if result.used_surface_extension then
      (match result.object_expansion with
       | Some object_expansion -> ignore (verified_result session ~fuel label result.form
           result.core_program result.result_type object_expansion)
       | None -> failwith (label ^ ": extension has no checked representation"));
    result)

let create_session ?source_origins ?resource_source ?source_byte_limit ?parser_node_limit ?module_visit_limit ?lexical_resolution_limit ?expansion_created_node_limit
    ?parser_depth_limit
    ?substitution_limit ?generated_node_limit ?output_byte_limit
    ?checker_work_limit ?normalization_work_limit
    ?(legacy_forms_enabled=true) () =
  let session = new_session ?source_origins ?resource_source ?source_byte_limit ?parser_node_limit ?parser_depth_limit ?module_visit_limit ?lexical_resolution_limit ?expansion_created_node_limit
      ?substitution_limit ?generated_node_limit ?output_byte_limit
      ?checker_work_limit ?normalization_work_limit () in
  session.legacy_forms_enabled <- legacy_forms_enabled;
  session.compile_closed_runner <- compile_closed_impl session;
  session

let canonical_source_key path =
  try Unix.realpath path with Unix.Unix_error _ ->
    if Filename.is_relative path then Filename.concat (Sys.getcwd ()) path else path

let set_resource_source session path =
  match session.compilation_usage with
  | None -> ()
  | Some usage -> usage.source <- canonical_source_key path

let read_source_file session path =
  let source = canonical_source_key path in
  match session.compilation_usage with
  | None ->
      let channel = open_in_bin path in
      Fun.protect (fun () -> really_input_string channel (in_channel_length channel))
        ~finally:(fun () -> close_in_noerr channel)
  | Some usage ->
      (match Hashtbl.find_opt usage.source_cache source with
       | Some contents -> contents
       | None ->
           let available = usage.limits.source_bytes - usage.source_bytes in
           let channel = open_in_bin path in
           let contents = Buffer.create (min 4096 (max 1 available)) in
           let rec read () =
             let still_allowed = available - Buffer.length contents in
             let chunk_size = if still_allowed >= 4096 then 4096
               else still_allowed + 1 in
             let chunk = Bytes.create chunk_size in
             let count = input channel chunk 0 chunk_size in
             if count = 0 then ()
             else (
               Buffer.add_subbytes contents chunk 0 count;
               if Buffer.length contents > available then
                 raise (Compilation_limit_exhausted {
                   phase = "source bytes"; code = "E_SOURCE_BYTES_LIMIT";
                   limit = usage.limits.source_bytes;
                   consumed = usage.source_bytes + Buffer.length contents; source
                 });
               read ()
             )
           in
           let contents = Fun.protect
               (fun () -> read (); Buffer.contents contents)
               ~finally:(fun () -> close_in_noerr channel) in
           usage.source_bytes <- usage.source_bytes + String.length contents;
           Hashtbl.add usage.source_cache source contents;
           contents)

let charge_module_visit session ~source =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let attempted = usage.module_visits + 1 in
      if attempted > usage.limits.module_visits then
        raise (Compilation_limit_exhausted {
          phase = "module visits"; code = "E_MODULE_VISITS_LIMIT";
          limit = usage.limits.module_visits; consumed = attempted;
          source = canonical_source_key source })
      else usage.module_visits <- attempted

let charge_parser_node session ~source =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let attempted = usage.parser_nodes + 1 in
      if attempted > usage.limits.parser_nodes then
        raise (Compilation_limit_exhausted {
          phase = "parser nodes"; code = "E_PARSER_NODES_LIMIT";
          limit = usage.limits.parser_nodes; consumed = attempted;
          source = canonical_source_key source })
      else usage.parser_nodes <- attempted

let charge_lexical_resolution_node session ~source =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let attempted = usage.lexical_resolution_nodes + 1 in
      if attempted > usage.limits.lexical_resolution_nodes then
        raise (Compilation_limit_exhausted {
          phase = "lexical resolution"; code = "E_LEXICAL_RESOLUTION_LIMIT";
          limit = usage.limits.lexical_resolution_nodes; consumed = attempted;
          source = canonical_source_key source })
      else usage.lexical_resolution_nodes <- attempted

let charge_expansion_created_nodes session ~source nodes =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let attempted = usage.expansion_created_nodes + nodes in
      if attempted > usage.limits.expansion_created_nodes then
        raise (Compilation_limit_exhausted {
          phase = "template expansion output";
          code = "E_EXPANSION_CREATED_NODES_LIMIT";
          limit = usage.limits.expansion_created_nodes; consumed = attempted;
          source = canonical_source_key source })
      else usage.expansion_created_nodes <- attempted

let check_parser_depth session ~source depth =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      usage.parser_depth <- max usage.parser_depth depth;
      if depth > usage.limits.parser_depth then
        raise (Compilation_limit_exhausted {
          phase = "parser stack depth"; code = "E_PARSER_DEPTH_LIMIT";
          limit = usage.limits.parser_depth; consumed = depth;
          source = canonical_source_key source })

let charge_surface_substitution session ~source nodes =
  match session.compilation_usage with
  | None -> ()
  | Some usage ->
      let attempted = usage.surface_substitution_nodes + nodes in
      if attempted > usage.limits.surface_substitution_nodes then
        raise (Compilation_limit_exhausted {
          phase = "surface substitution nodes"; code = "E_SUBSTITUTION_LIMIT";
          limit = usage.limits.surface_substitution_nodes; consumed = attempted;
          source = canonical_source_key source })
      else usage.surface_substitution_nodes <- attempted

let charge_generated_core_size session ~source program result_type =
  let charge () =
    match session.compilation_usage with
    | None -> ()
    | Some usage ->
        let attempted = usage.generated_core_nodes + 1 in
        if attempted > usage.limits.generated_core_nodes then
          raise (Compilation_limit_exhausted {
            phase = "generated core nodes"; code = "E_GENERATED_NODES_LIMIT";
            limit = usage.limits.generated_core_nodes; consumed = attempted;
            source = canonical_source_key source })
        else usage.generated_core_nodes <- attempted
  in
  let rec count_kind = function
    | Star -> charge ()
    | KArrow (left, right) -> charge (); count_kind left; count_kind right
  and count_type = function
    | TVar _ | TMuOp | TTypecase -> charge ()
    | Arrow (left, right) | TApp (left, right) | TMu (left, right) ->
        charge (); count_type left; count_type right
    | Forall (_, binder_kind, body) | TLam (_, binder_kind, body) ->
        charge (); count_kind binder_kind; count_type body
    | Typecase (a, b, c, d, e) ->
        charge (); List.iter count_type [a; b; c; d; e]
  and count_term = function
    | Var _ -> charge ()
    | Lam (_, annotation, body) -> charge (); count_type annotation; count_term body
    | App (fn, argument) -> charge (); count_term fn; count_term argument
    | TyLam (_, binder_kind, body) -> charge (); count_kind binder_kind; count_term body
    | TyApp (fn, argument) -> charge (); count_term fn; count_type argument
    | Fold (family, index, body) | Unfold (family, index, body) ->
        charge (); count_type family; count_type index; count_term body
  in
  count_term program;
  count_type result_type

let check_output_bytes session ~source bytes =
  match session.compilation_usage with
  | None -> ()
  | Some usage when bytes > usage.limits.output_bytes ->
      raise (Compilation_limit_exhausted {
        phase = "output bytes"; code = "E_OUTPUT_BYTES_LIMIT";
        limit = usage.limits.output_bytes; consumed = bytes;
        source = canonical_source_key source })
  | Some _ -> ()

let compilation_usage_snapshot session =
  match session.compilation_usage with
  | None -> []
  | Some usage -> [
      "source_bytes", usage.source_bytes;
      "parser_nodes", usage.parser_nodes;
      "parser_depth", usage.parser_depth;
      "lexical_resolution_nodes", usage.lexical_resolution_nodes;
      "expansion_created_nodes", usage.expansion_created_nodes;
      "module_visits", usage.module_visits;
      "surface_substitution_nodes", usage.surface_substitution_nodes;
      "generated_core_nodes", usage.generated_core_nodes;
      "checker_work", usage.checker_work;
      "normalization_work", usage.normalization_work ]
