open Syntax

type definition = { name : string; ty : ty; value : term; definition_source_path : string }
type type_definition = { type_name : string; kind : kind; body : ty; type_source_path : string }
type runtime_symbol = { runtime_name : string; runtime_type : ty;
  runtime_symbol : string; runtime_source_path : string;
  runtime_literal : string option }
type syntax_definition = {
  syntax_name : string;
  syntax_pattern : expr;
  syntax_template : expr;
  syntax_term_environment : (string * term) list;
  syntax_type_environment : type_definition list;
  syntax_source_path : string;
  syntax_source_span : Parser.span;
  syntax_template_span : Parser.span;
}
type object_syntax_definition = {
  object_syntax_name : string;
  object_syntax_arguments : string list;
  object_syntax_type_parameters : (string * string * kind) list;
  object_syntax_expression_arguments : (string * ty) list;
  object_syntax_operands : object_syntax_operand list;
  object_syntax_argument_types : ty list;
  object_syntax_result_type : ty;
  object_syntax_handler : term;
  object_syntax_reference : expr option;
  object_syntax_source_path : string;
}
type loaded = {
  definitions : definition list;
  type_definitions : type_definition list;
  runtime_symbols : runtime_symbol list;
  syntax_definitions : syntax_definition list;
  object_syntax_definitions : object_syntax_definition list;
  main : term option;
  main_syntax : expr option;
  main_origin : (string * Parser.span) option;
  main_expansion_traces : string list;
  source_origins : Source_origin.t;
}

let close_definitions ?origin_map definitions =
  List.fold_left (fun closed definition ->
    let value = List.fold_left (fun term prior ->
      Calculus.subst_term ?origin_map prior.name prior.value term)
        definition.value closed in
    closed @ [{ definition with value }]) [] definitions

let bind_definitions definitions term =
  let by_name = List.map (fun definition -> definition.name, definition) definitions in
  let rec reachable seen = function
    | [] -> seen
    | name :: pending when List.mem name seen -> reachable seen pending
    | name :: pending ->
        (match List.assoc_opt name by_name with
         | None -> reachable seen pending
         | Some definition ->
             reachable (seen @ [name])
               (Calculus.free_term_vars definition.value @ pending))
  in
  let needed = reachable [] (Calculus.free_term_vars term) in
  let definitions = List.filter (fun definition -> List.mem definition.name needed)
      definitions in
  let term_names = ref [] and type_names = ref [] in
  let rec collect_ty = function
    | TVar name -> type_names := name :: !type_names
    | Arrow (domain, codomain) -> collect_ty domain; collect_ty codomain
    | Forall (name, _, body) | TLam (name, _, body) ->
        type_names := name :: !type_names; collect_ty body
    | TApp (function_ty, argument) -> collect_ty function_ty; collect_ty argument
    | TMu (family, index) -> collect_ty family; collect_ty index
    | Typecase (array, output, inside, recursive, target) ->
        List.iter collect_ty [array; output; inside; recursive; target]
    | TMuOp | TTypecase -> ()
  in
  let rec collect_term = function
    | Var name -> term_names := name :: !term_names
    | Lam (name, ty, body) -> term_names := name :: !term_names; collect_ty ty; collect_term body
    | App (function_term, argument) -> collect_term function_term; collect_term argument
    | TyLam (name, _, body) -> type_names := name :: !type_names; collect_term body
    | TyApp (function_term, argument) -> collect_term function_term; collect_ty argument
    | Fold (family, index, body) | Unfold (family, index, body) ->
        collect_ty family; collect_ty index; collect_term body
  in
  List.iter (fun definition -> collect_ty definition.ty; collect_term definition.value)
    definitions;
  collect_term term;
  let fresh used prefix =
    let rec choose index =
      let candidate = Printf.sprintf "__fomega_%s_%d" prefix index in
      if List.mem candidate !used then choose (index + 1)
      else (used := candidate :: !used; candidate)
    in choose 0
  in
  let thunks = List.map (fun definition ->
    let thunk_name = fresh term_names ("module_thunk_" ^ definition.name) in
    let type_name = fresh type_names "module_thunk_type" in
    let argument_name = fresh term_names "module_thunk_argument" in
    (definition, thunk_name, type_name, argument_name)) definitions in
  let thunk_types = List.map (fun (definition, thunk_name, type_name, _) ->
    definition.name, (thunk_name,
      Forall (type_name, Star, Arrow (TVar type_name, definition.ty)))) thunks in
  (* Generated identity terms use fresh binders so the applications remain
     capture-avoiding even when source names are unusual. *)
  let force name = match List.assoc_opt name thunk_types with
    | None -> Var name
    | Some (thunk_name, _) ->
        let value_type = (List.assoc name by_name).ty in
        let identity = fresh term_names "module_thunk_identity_value" in
        App (TyApp (Var thunk_name, Arrow (value_type, value_type)),
          Lam (identity, value_type, Var identity))
  in
  let rewrite term =
    let rec go bound = function
      | Var name when List.mem name bound -> Var name
      | Var name -> force name
      | Lam (name, ty, body) -> Lam (name, ty, go (name :: bound) body)
      | App (function_term, argument) -> App (go bound function_term, go bound argument)
      | TyLam (name, kind, body) -> TyLam (name, kind, go bound body)
      | TyApp (function_term, ty) -> TyApp (go bound function_term, ty)
      | Fold (family, index, body) -> Fold (family, index, go bound body)
      | Unfold (family, index, body) -> Unfold (family, index, go bound body)
    in go [] term
  in
  let body = rewrite term in
  let result = List.fold_right (fun (definition, thunk_name, type_name, argument_name) body ->
    let value = rewrite definition.value in
    let thunk_type = Forall (type_name, Star, Arrow (TVar type_name, definition.ty)) in
    let thunk_value = TyLam (type_name, Star,
      Lam (argument_name, TVar type_name, value)) in
    App (Lam (thunk_name, thunk_type, body), thunk_value)) thunks body in
  result

exception Module_error of string

let fail path message = raise (Module_error (path ^ ": " ^ message))
let rec debug_expr = function
  | EAtom atom -> atom
  | EVar variable -> variable
  | EList forms -> "(" ^ String.concat " " (List.map debug_expr forms) ^ ")"

let strip_quotes value =
  let length = String.length value in
  if length >= 2 && value.[0] = '"' && value.[length - 1] = '"' then
    String.sub value 1 (length - 2)
  else value

let imported_path parent child =
  let child = strip_quotes child in
  if Filename.is_relative child then Filename.concat (Filename.dirname parent) child
  else child

let canonical_module_path path =
  try Unix.realpath path with
  | Unix.Unix_error _ ->
      if Filename.is_relative path then Filename.concat (Sys.getcwd ()) path else path

let expand_type aliases ty =
  List.fold_left (fun ty alias ->
    Calculus.subst_ty alias.type_name alias.body ty) ty aliases

let rec expand_term_types ?source_origins aliases term =
  let rewritten = match term with
    | Var _ as term -> term
    | Lam (x, ty, body) -> Lam (x, expand_type aliases ty,
        expand_term_types ?source_origins aliases body)
    | App (fn, arg) -> App (expand_term_types ?source_origins aliases fn,
        expand_term_types ?source_origins aliases arg)
    | TyLam (x, k, body) -> TyLam (x, k,
        expand_term_types ?source_origins aliases body)
    | TyApp (fn, ty) -> TyApp (expand_term_types ?source_origins aliases fn,
        expand_type aliases ty)
    | Fold (f, a, body) -> Fold (expand_type aliases f, expand_type aliases a,
        expand_term_types ?source_origins aliases body)
    | Unfold (f, a, body) -> Unfold (expand_type aliases f, expand_type aliases a,
        expand_term_types ?source_origins aliases body)
  in
  Option.iter (fun origins -> ignore (Source_origin.inherit_term origins term rewritten))
    source_origins;
  rewritten

let rec expr_of_kind = function
  | Star -> EAtom "*"
  | KArrow (domain, codomain) ->
      EList [expr_of_kind domain; EAtom "->"; expr_of_kind codomain]

let rec expr_of_ty = function
  | TVar name -> EAtom name
  | Arrow (domain, codomain) -> EList [EAtom "->"; expr_of_ty domain; expr_of_ty codomain]
  | Forall (name, kind, body) ->
      EList [EAtom "forall"; EList [EAtom name; expr_of_kind kind]; expr_of_ty body]
  | TLam (name, kind, body) ->
      EList [EAtom "tlam"; EList [EAtom name; expr_of_kind kind]; expr_of_ty body]
  | TApp (fn, arg) -> EList [EAtom "tapp"; expr_of_ty fn; expr_of_ty arg]
  | TMu (family, index) -> EList [EAtom "mu"; expr_of_ty family; expr_of_ty index]
  | Typecase (arr, out, inside, rec_case, target) ->
      EList (EAtom "Typecase" :: List.map expr_of_ty [arr; out; inside; rec_case; target])
  | TMuOp -> EAtom "mu"
  | TTypecase -> EAtom "Typecase"

let expand_surface_term_types aliases expression =
  let expand = fun syntax -> expr_of_ty (expand_type aliases (Parser.ty syntax)) in
  let rec go = function
    | EList [EAtom "lam"; EList [EAtom name; annotation]; body] ->
        EList [EAtom "lam"; EList [EAtom name; expand annotation]; go body]
    | EList [EAtom "app"; fn; argument] ->
        EList [EAtom "app"; go fn; go argument]
    | EList [EAtom "let"; EList [EAtom name; annotation; rhs]; body] ->
        EList [EAtom "let"; EList [EAtom name; expand annotation; go rhs]; go body]
    | EList [EAtom "tlam"; EList [EAtom name; kind]; body] ->
        EList [EAtom "tlam"; EList [EAtom name; kind]; go body]
    | EList [EAtom "tapp"; fn; annotation] ->
        EList [EAtom "tapp"; go fn; expand annotation]
    | EList [EAtom ("fold" | "unfold" as head); family; index; body] ->
        EList [EAtom head; expand family; expand index; go body]
    | EList [EAtom "fix"; annotation; fn] ->
        EList [EAtom "fix"; expand annotation; go fn]
    | EList [EAtom "if"; condition; yes; no] ->
        EList [EAtom "if"; go condition; go yes; go no]
    | EList [EAtom "when"; condition; body] ->
        EList [EAtom "when"; go condition; go body]
    | EList forms -> EList (List.map go forms)
    | atom -> atom
  in
  go expression

let rec expr_of_term ?session ?(source = "<module>") term =
  Option.iter (fun session ->
    Surface_expansion.charge_surface_substitution session ~source 1) session;
  match term with
  | Var name -> EAtom name
  | Lam (name, annotation, body) ->
      EList [EAtom "lam"; EList [EAtom name; expr_of_ty annotation];
        expr_of_term ?session ~source body]
  | App (fn, arg) -> EList [EAtom "app";
      expr_of_term ?session ~source fn; expr_of_term ?session ~source arg]
  | TyLam (name, kind, body) ->
      EList [EAtom "tlam"; EList [EAtom name; expr_of_kind kind];
        expr_of_term ?session ~source body]
  | TyApp (fn, arg) -> EList [EAtom "tapp";
      expr_of_term ?session ~source fn; expr_of_ty arg]
  | Fold (family, index, body) ->
      EList [EAtom "fold"; expr_of_ty family; expr_of_ty index;
        expr_of_term ?session ~source body]
  | Unfold (family, index, body) ->
      EList [EAtom "unfold"; expr_of_ty family; expr_of_ty index;
        expr_of_term ?session ~source body]

let substitute_surface_term ?source_origins ?session ?(source = "<module>") name value =
  let inherit_origin original rewritten =
    Option.iter (fun origins -> ignore
      (Source_origin.inherit_expr origins original rewritten)) source_origins;
    rewritten
  in
  let rec substitute expression =
    Option.iter (fun session ->
      Surface_expansion.charge_surface_substitution session ~source 1) session;
    let rewritten = match expression with
    | EAtom atom when atom = name -> expr_of_term ?session ~source value
    | EAtom _ as expression -> expression
    | EVar _ as expression -> expression
    | EList [EAtom "fresh"; _] as expression -> expression
    | EList [EAtom "lam"; EList [EAtom binder; annotation]; body] ->
        let body = if binder = name then body else substitute body in
        EList [EAtom "lam"; EList [EAtom binder; annotation]; body]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body] ->
        EList [EAtom "tlam"; EList [EAtom binder; kind]; substitute body]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        let body = if binder = name then body else substitute body in
        EList [EAtom "let"; EList [EAtom binder; annotation; substitute rhs]; body]
    | EList [EAtom "app"; fn; arg] ->
        EList [EAtom "app"; substitute fn; substitute arg]
    | EList [EAtom "tapp"; fn; ty] -> EList [EAtom "tapp"; substitute fn; ty]
    | EList [EAtom "fold"; family; index; body] ->
        EList [EAtom "fold"; family; index; substitute body]
    | EList [EAtom "unfold"; family; index; body] ->
        EList [EAtom "unfold"; family; index; substitute body]
    | EList [EAtom "fix"; ty; fn] -> EList [EAtom "fix"; ty; substitute fn]
    | EList [EAtom "if"; condition; yes; no] ->
        EList [EAtom "if"; substitute condition; substitute yes; substitute no]
    | EList [EAtom "when"; condition; body] ->
        EList [EAtom "when"; substitute condition; substitute body]
    | EList forms ->
        (match forms with
         | EAtom head :: operands -> EList (EAtom head :: List.map substitute operands)
         | _ -> EList (List.map substitute forms))
    in
    inherit_origin expression rewritten
  in
  substitute

let expand_syntax ?source_span ?source_origins ?session ?template_budget path definitions source =
  let fuel = ref 10_000 in
  let next_fresh = ref 0 in
  let reserved = ref [] in
  let rec collect_atoms = function
    | EAtom atom | EVar atom -> reserved := atom :: !reserved
    | EList forms -> List.iter collect_atoms forms
  in
  collect_atoms source;
  List.iter (fun rule ->
    collect_atoms rule.syntax_pattern;
    collect_atoms rule.syntax_template
  ) definitions;
  let fresh_identifier hint =
    let rec choose () =
      let index = !next_fresh in
      incr next_fresh;
      let candidate = "__syntax_" ^ hint ^ "_" ^ string_of_int index in
      if List.mem candidate !reserved then choose ()
      else (reserved := candidate :: !reserved; candidate)
    in
    choose ()
  in
  let is_placeholder variable =
    String.length variable > 1 && variable.[0] = '$'
  in
  let rec rename_type name replacement = function
    | EAtom variable when variable = name -> EAtom replacement
    | EList [EAtom "forall"; EList [EAtom binder; kind]; body]
      when binder = name -> EList [EAtom "forall"; EList [EAtom binder; kind]; body]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body]
      when binder = name -> EList [EAtom "tlam"; EList [EAtom binder; kind]; body]
    | EList forms -> EList (List.map (rename_type name replacement) forms)
    | atom -> atom
  in
  let rec rename_term_type name replacement = function
    | EList [EAtom "lam"; EList [EAtom binder; annotation]; body] ->
        EList [EAtom "lam"; EList [EAtom binder; rename_type name replacement annotation];
          rename_term_type name replacement body]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        EList [EAtom "let";
          EList [EAtom binder; rename_type name replacement annotation;
            rename_term_type name replacement rhs];
          rename_term_type name replacement body]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body] when binder = name ->
        EList [EAtom "tlam"; EList [EAtom binder; kind]; body]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body] ->
        EList [EAtom "tlam"; EList [EAtom binder; kind];
          rename_term_type name replacement body]
    | EList [EAtom "tapp"; fn; argument] ->
        EList [EAtom "tapp"; rename_term_type name replacement fn;
          rename_type name replacement argument]
    | EList [EAtom ("fold" | "unfold" as head); family; index; body] ->
        EList [EAtom head; rename_type name replacement family;
          rename_type name replacement index; rename_term_type name replacement body]
    | EList [EAtom "fix"; annotation; fn] ->
        EList [EAtom "fix"; rename_type name replacement annotation;
          rename_term_type name replacement fn]
    | EList forms -> EList (List.map (rename_term_type name replacement) forms)
    | atom -> atom
  in
  let rec rename_term name replacement = function
    | EAtom variable when variable = name -> EAtom replacement
    | EList [EAtom "lam"; EList [EAtom binder; _]; _] as expression
      when binder = name -> expression
    | EList [EAtom "lam"; EList [EAtom binder; annotation]; body] ->
        EList [EAtom "lam"; EList [EAtom binder; annotation];
          rename_term name replacement body]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body]
      when binder = name ->
        EList [EAtom "let"; EList [EAtom binder; annotation;
          rename_term name replacement rhs]; body]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        EList [EAtom "let"; EList [EAtom binder; annotation;
          rename_term name replacement rhs]; rename_term name replacement body]
    | EList [EAtom head; fn; arg] when head = "app" ->
        EList [EAtom head; rename_term name replacement fn;
          rename_term name replacement arg]
    | EList [EAtom "tlam"; binder; body] ->
        EList [EAtom "tlam"; binder; rename_term name replacement body]
    | EList [EAtom "tapp"; fn; annotation] ->
        EList [EAtom "tapp"; rename_term name replacement fn; annotation]
    | EList [EAtom ("fold" | "unfold" as head); family; index; body] ->
        EList [EAtom head; family; index; rename_term name replacement body]
    | EList [EAtom "fix"; annotation; fn] ->
        EList [EAtom "fix"; annotation; rename_term name replacement fn]
    | EList forms -> EList (List.map (rename_term name replacement) forms)
    | atom -> atom
  in
  let rec hygienize_type = function
    | EList [EAtom ("forall" | "tlam" as head);
        EList [EAtom binder; kind]; body] ->
        let fresh = fresh_identifier binder in
        EList [EAtom head; EList [EAtom fresh; kind];
          hygienize_type (rename_type binder fresh body)]
    | EList forms -> EList (List.map hygienize_type forms)
    | atom -> atom
  in
  let reject_implicit_binding binder =
    if is_placeholder binder then
      fail path ("syntax template binder " ^ binder ^
        " must use the explicit (bind " ^ binder ^ ") descriptor")
  in
  let rec hygienize_template = function
    | EList [EAtom "lam"; EList [EAtom binder; annotation]; body] ->
        reject_implicit_binding binder;
        let fresh = fresh_identifier binder in
        EList [EAtom "lam"; EList [EAtom fresh; hygienize_type annotation];
          hygienize_template (rename_term binder fresh body)]
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        reject_implicit_binding binder;
        let fresh = fresh_identifier binder in
        EList [EAtom "let"; EList [EAtom fresh; hygienize_type annotation;
          hygienize_template rhs];
          hygienize_template (rename_term binder fresh body)]
    | EList [EAtom "tlam"; EList [EAtom binder; kind]; body] ->
        reject_implicit_binding binder;
        let fresh = fresh_identifier binder in
        EList [EAtom "tlam"; EList [EAtom fresh; kind];
          hygienize_template (rename_term_type binder fresh body)]
    | EList [EAtom "tapp"; fn; annotation] ->
        EList [EAtom "tapp"; hygienize_template fn; hygienize_type annotation]
    | EList [EAtom ("fold" | "unfold" as head); family; index; body] ->
        EList [EAtom head; hygienize_type family; hygienize_type index;
          hygienize_template body]
    | EList [EAtom "fix"; annotation; fn] ->
        EList [EAtom "fix"; hygienize_type annotation; hygienize_template fn]
    | EList forms -> EList (List.map hygienize_template forms)
    | atom -> atom
  in
  let trace_suffix trace = match trace with
    | [] -> ""
    | _ ->
        let definition_sites = List.filter_map (fun name ->
          match List.find_opt (fun rule -> rule.syntax_name = name) definitions with
          | None -> None
          | Some rule ->
              let span = rule.syntax_source_span in
              Some (Printf.sprintf "%s defined at %s:%d:%d" name
                rule.syntax_source_path span.Parser.start_pos.Parser.line
                span.Parser.start_pos.Parser.column)
        ) trace in
        let use_sites = List.filter_map (fun (index, name) ->
          match List.find_opt (fun rule -> rule.syntax_name = name) definitions with
          | None -> None
          | Some _rule ->
              let use_path, use_span =
                if index = 0 then path, source_span
                else
                  let parent_name = List.nth trace (index - 1) in
                  match List.find_opt (fun parent -> parent.syntax_name = parent_name)
                      definitions with
                  | Some parent -> parent.syntax_source_path,
                      Some parent.syntax_template_span
                  | None -> path, source_span
              in
              Option.map (fun use_span ->
                Printf.sprintf "%s used at %s:%d:%d" name use_path
                  use_span.Parser.start_pos.Parser.line use_span.Parser.start_pos.Parser.column
              ) use_span
        ) (List.mapi (fun index name -> index, name) trace) in
        " (expansion trace: " ^ String.concat " -> " trace ^
        (match definition_sites with
         | [] -> ")"
         | _ -> "; definitions: " ^ String.concat " -> " definition_sites ^
             (match use_sites with
              | [] -> ")"
              | _ -> "; use sites: " ^ String.concat " -> " use_sites ^ ")"))
  in
  let parser_location source span =
    Source_origin.make_location ~source
      ~start_line:span.Parser.start_pos.Parser.line
      ~start_column:span.Parser.start_pos.Parser.column
      ~end_line:span.Parser.end_pos.Parser.line
      ~end_column:span.Parser.end_pos.Parser.column
  in
  let add_origin_from_children expression fallback =
    Option.iter (fun origins ->
      Source_origin.fill_missing_expr_origins origins fallback expression)
      source_origins
  in
  let expansion_traces = ref [] in
  let rec syntax_node_count = function
    | EAtom _ | EVar _ -> 1
    | EList forms -> 1 + List.fold_left (fun total form ->
        total + syntax_node_count form) 0 forms
  in
  let spend trace name =
    match template_budget with
    | Some budget ->
        if budget.Surface_expansion.template_remaining <= 0 then
          raise (Surface_expansion.Expansion_fuel_exhausted {
            phase = "syntax template expansion";
            limit = budget.Surface_expansion.template_limit;
            consumed = budget.Surface_expansion.template_limit -
              budget.Surface_expansion.template_remaining });
        budget.Surface_expansion.template_remaining <-
          budget.Surface_expansion.template_remaining - 1
    | None ->
        decr fuel;
        if !fuel < 0 then fail path ("syntax expansion fuel exhausted near " ^ name ^
          trace_suffix trace)
  in
  let rec match_pattern bindings pattern input =
    match pattern with
    | EAtom variable when String.length variable > 1 && variable.[0] = '$' ->
        (match List.assoc_opt variable !bindings with
         | Some previous when previous <> input -> false
         | Some _ -> true
         | None -> bindings := (variable, input) :: !bindings; true)
    | EAtom _ -> pattern = input
    | EVar _ -> pattern = input
    | EList patterns ->
        (match input with
         | EList inputs when List.length patterns = List.length inputs ->
             List.for_all2 (match_pattern bindings) patterns inputs
         | _ -> false)
  in
  let instantiate trace rule call_expression bindings =
    let name = rule.syntax_name in
    let call_origin = match source_origins with
      | None -> None
      | Some origins -> Source_origin.find_expr origins call_expression
    in
    let frame = {
      Source_origin.syntax_name = name;
      definition = Some (parser_location rule.syntax_source_path
        rule.syntax_template_span);
      use_site = Option.map (fun origin -> origin.Source_origin.location) call_origin;
    } in
    let expansion_chain = Option.fold ~none:[] ~some:(fun origin ->
      origin.Source_origin.expansions) call_origin @ [frame] in
    let transfer_origins original rewritten =
      Option.iter (fun origins -> ignore
        (Source_origin.transfer_expr_origins origins original rewritten))
        source_origins;
      rewritten
    in
    let template = match source_origins with
      | None -> rule.syntax_template
      | Some origins -> Source_origin.clone_expr_with_expansions origins
          expansion_chain rule.syntax_template
    in
    let expanded_template = expand_surface_term_types rule.syntax_type_environment template in
    let template = transfer_origins template expanded_template in
    let hygienic_template = hygienize_template template in
    let template = transfer_origins template hygienic_template in
    let template = List.fold_left (fun template (term_name, value) ->
      let substituted = substitute_surface_term ?source_origins ?session ~source:path
          term_name value template in
      transfer_origins template substituted)
        template rule.syntax_term_environment in
    let fresh_bindings = ref [] in
    let rec go = function
      | EAtom variable when String.length variable > 1 && variable.[0] = '$' ->
          (match List.assoc_opt variable bindings with
           | Some value ->
               (match source_origins with
                | None -> value
                | Some origins -> Source_origin.clone_expr_with_expansions origins
                    expansion_chain value)
           | None -> fail path ("syntax " ^ name ^ " template uses unbound " ^ variable ^
               trace_suffix (trace @ [name])))
      | EList [EAtom "bind"; EAtom variable] when is_placeholder variable ->
          (match List.assoc_opt variable bindings with
           | Some (EAtom _ as identifier) ->
               (match source_origins with
                | None -> identifier
                | Some origins -> Source_origin.clone_expr_with_expansions origins
                    expansion_chain identifier)
           | Some _ -> fail path ("syntax " ^ name ^ " bind target " ^ variable ^
               " must be an identifier" ^ trace_suffix (trace @ [name]))
           | None -> fail path ("syntax " ^ name ^ " template binds unbound " ^ variable ^
               trace_suffix (trace @ [name])))
      | EList [EAtom "fresh"; EAtom hint] ->
          let identifier = match List.assoc_opt hint !fresh_bindings with
            | Some identifier -> identifier
            | None ->
                let identifier = fresh_identifier hint in
                fresh_bindings := (hint, identifier) :: !fresh_bindings;
                identifier
          in
          EAtom identifier
      | EList forms -> EList (List.map go forms)
      | expression -> expression
    in
    let instantiated = go template in
    Option.iter (fun compilation_session ->
      Surface_expansion.charge_expansion_created_nodes compilation_session
        ~source:path (syntax_node_count instantiated)) session;
    transfer_origins template instantiated
  in
  let rec expand trace expression =
    match expression with
    | EList (EAtom name :: _ as forms) ->
        (match List.find_opt (fun rule -> rule.syntax_name = name) definitions with
         | Some rule ->
             spend trace name;
             let bindings = ref [] in
             if not (match_pattern bindings rule.syntax_pattern expression) then
               fail path ("syntax " ^ name ^ " does not match " ^ debug_expr expression ^
                 trace_suffix (trace @ [name]));
             expansion_traces := !expansion_traces @ [trace @ [name]];
             let instantiated = instantiate trace rule expression !bindings in
             let call_origin = match source_origins with
               | Some origins -> Source_origin.find_expr origins expression
               | None -> None
             in
             add_origin_from_children instantiated call_origin;
             expand (trace @ [name]) instantiated
         | None ->
             let expanded = EList (List.map (expand trace) forms) in
             Option.iter (fun origins -> ignore
               (Source_origin.transfer_expr_origins origins expression expanded)) source_origins;
             expanded)
    | EList forms ->
        let expanded = EList (List.map (expand trace) forms) in
        Option.iter (fun origins -> ignore
          (Source_origin.transfer_expr_origins origins expression expanded)) source_origins;
        expanded
    | atom -> atom
  in
    let expanded = expand [] source in
    let fallback = match source_origins with
      | Some origins -> Source_origin.find_expr origins source
      | None -> None
    in
    add_origin_from_children expanded fallback;
  let trace_text trace =
    let suffix = trace_suffix trace in
    String.sub suffix 2 (String.length suffix - 3)
  in
  expanded, List.map trace_text !expansion_traces

let expand_data_form path name parameter_forms constructor_forms =
  let parameters = List.map (function
    | EList [EAtom parameter; declared_kind] ->
        let kind = (try Parser.kind declared_kind with Failure message -> fail path message) in
        if kind <> Star then fail path "data parameters currently must have kind *";
        parameter, kind
    | _ -> fail path "data parameters must have the form (name kind)") parameter_forms in
  let parameter_names = List.map fst parameters in
  if List.length (List.sort_uniq String.compare parameter_names) <> List.length parameter_names then
    fail path "duplicate data parameter";
  if List.mem name parameter_names then
    fail path "data parameter cannot shadow its type constructor";
  let constructors = List.map (function
    | EList (EAtom constructor :: field_forms) ->
        let fields = List.map (fun field ->
          try Parser.ty field with Failure message -> fail path message) field_forms in
        constructor, fields
    | _ -> fail path "constructors must be (Name field-type ...)") constructor_forms in
  if constructors = [] then fail path "data declaration must have at least one constructor";
  let parameters_ty = List.map (fun (parameter, _) -> TVar parameter) parameters in
  let result_ty = List.fold_left (fun applied parameter -> TApp (applied, parameter))
      (TVar name) parameters_ty in
  let forbidden_type_names = (name :: parameter_names) @
      List.concat_map (fun (_, fields) -> List.concat_map Calculus.free_ty_vars fields)
        constructors in
  let rec fresh_type_name index =
    let candidate = "__data_result" ^ if index = 0 then "" else string_of_int index in
    if List.mem candidate forbidden_type_names then fresh_type_name (index + 1)
    else candidate
  in
  let result_name = fresh_type_name 0 in
  let result = TVar result_name in
  let handler_ty fields = List.fold_right (fun field rest -> Arrow (field, rest)) fields result in
  let body = Forall (result_name, Star,
      List.fold_right (fun (_, fields) rest -> Arrow (handler_ty fields, rest))
        constructors result) in
  let body = List.fold_right (fun (parameter, kind) body -> TLam (parameter, kind, body))
      parameters body in
  let generated_type = EList [EAtom "type"; EAtom name;
      expr_of_kind (List.fold_right (fun (_, kind) rest -> KArrow (kind, rest)) parameters Star);
      expr_of_ty body] in
  let generated_definitions = List.map (fun (constructor, fields) ->
    let field_names = List.mapi (fun index _ -> "__data_field" ^ string_of_int index) fields in
    let handlers = List.mapi (fun index _ -> "__data_handler" ^ string_of_int index) constructors in
    let selected_handler = List.nth handlers
        (let rec find index = function
          | [] -> failwith "internal data constructor lookup failed"
          | (candidate, _) :: rest -> if candidate = constructor then index else find (index + 1) rest
         in find 0 constructors) in
    let value = List.fold_left (fun fn field -> App (fn, Var field))
        (Var selected_handler) field_names in
    let value = List.fold_right (fun (handler, (_, handler_fields)) body ->
        let handler_type = List.fold_right (fun field rest -> Arrow (field, rest))
            handler_fields result in
        Lam (handler, handler_type, body)) (List.combine handlers constructors) value in
    let value = TyLam (result_name, Star, value) in
    let value = List.fold_right (fun (field, field_ty) body -> Lam (field, field_ty, body))
        (List.combine field_names fields) value in
    let value = List.fold_right (fun (parameter, kind) body -> TyLam (parameter, kind, body))
        parameters value in
    let constructor_type = List.fold_right (fun field rest -> Arrow (field, rest)) fields result_ty
      |> fun ty -> List.fold_right (fun (parameter, kind) rest -> Forall (parameter, kind, rest))
          parameters ty in
    EList [EAtom "def"; EAtom constructor; expr_of_ty constructor_type; expr_of_term value]
  ) constructors in
  generated_type :: generated_definitions

(* A first recursive-data experiment.  It intentionally supports only the
   common one-parameter shape and an explicit (rec A) field marker. *)
let expand_recursive_data_form path name parameter_forms constructor_forms =
  let parameter = match parameter_forms with
    | [EList [EAtom parameter; declared_kind]] ->
        let kind = (try Parser.kind declared_kind with Failure message -> fail path message) in
        if kind <> Star then fail path "recursive data parameter must have kind *";
        parameter
    | _ -> fail path "recursive data currently requires exactly one parameter (A *)"
  in
  if parameter = name then fail path "data parameter cannot shadow its type constructor";
  let result_ty = TApp (TVar name, TVar parameter) in
  let rec fresh_internal base index =
    let candidate = base ^ if index = 0 then "" else string_of_int index in
    if candidate = parameter || candidate = name then fresh_internal base (index + 1)
    else candidate
  in
  let result_name = fresh_internal "__data_result" 0 in
  let recursive_name = fresh_internal "__ListRec" 0 in
  let constructors = List.map (function
    | EList (EAtom constructor :: field_forms) ->
        let fields = List.map (function
          | EList [EAtom "rec"; EAtom recursive_parameter]
            when recursive_parameter = parameter -> `Recursive
          | EList [EAtom "rec"; _] -> fail path "recursive field must be written (rec A) using the declared parameter"
          | expression -> `Ordinary (try Parser.ty expression with Failure message -> fail path message)
        ) field_forms in
        constructor, fields
    | _ -> fail path "constructors must be (Name field-type ...)"
  ) constructor_forms in
  if constructors = [] then fail path "data declaration must have at least one constructor";
  let recursive_type = TApp (TVar name, TVar parameter) in
  (* Recursive occurrences in the layer are abstracted over a type operator;
     constructors below instantiate that operator with the generated μ type. *)
  let family = TLam (recursive_name, KArrow (Star, Star),
      TLam (parameter, Star,
        Forall (result_name, Star,
          List.fold_right (fun (_, fields) rest ->
            let mapped = List.map (function
              | `Recursive -> TApp (TVar recursive_name, TVar parameter)
              | `Ordinary ty -> ty) fields in
            Arrow (List.fold_right (fun field_ty rest -> Arrow (field_ty, rest)) mapped
              (TVar result_name), rest)) constructors (TVar result_name)))) in
  let generated_type = EList [EAtom "type"; EAtom name;
      EList [EAtom "*"; EAtom "->"; EAtom "*"];
      expr_of_ty (TLam (parameter, Star, TMu (family, TVar parameter)))] in
  let generated_constructors = List.map (fun (constructor, fields) ->
    let field_names = List.mapi (fun i _ -> "__data_field" ^ string_of_int i) fields in
    let field_tys = List.map (function `Recursive -> recursive_type | `Ordinary ty -> ty) fields in
    let handlers = List.mapi (fun i _ -> "__data_handler" ^ string_of_int i) constructors in
    let selected = List.nth handlers (let rec find i = function
      | [] -> failwith "internal recursive constructor lookup failed"
      | (candidate, _) :: rest -> if candidate = constructor then i else find (i + 1) rest
    in find 0 constructors) in
    let payload = List.fold_left (fun fn field -> App (fn, Var field)) (Var selected) field_names in
    let payload = List.fold_right (fun (handler, (_ctor, ctor_fields)) body ->
      let handler_fields = List.map (function
        | `Recursive -> recursive_type
        | `Ordinary ty -> ty) ctor_fields in
      let handler_ty = List.fold_right (fun ty rest -> Arrow (ty, rest)) handler_fields
          (TVar result_name) in
      Lam (handler, handler_ty, body)
    ) (List.combine handlers constructors) payload in
    let payload = TyLam (result_name, Star, payload) in
    let value = Fold (family, TVar parameter, payload) in
    let value = List.fold_right (fun (field, ty) body -> Lam (field, ty, body))
        (List.combine field_names field_tys) value in
    let value = TyLam (parameter, Star, value) in
    let constructor_ty = List.fold_right (fun ty rest -> Arrow (ty, rest)) field_tys result_ty
        |> fun ty -> Forall (parameter, Star, ty) in
    EList [EAtom "def"; EAtom constructor; expr_of_ty constructor_ty; expr_of_term value]
  ) constructors in
  let handlers_ty = List.fold_right (fun (_, fields) rest ->
    let field_tys = List.map (function `Recursive -> recursive_type | `Ordinary ty -> ty) fields in
    Arrow (List.fold_right (fun ty rest -> Arrow (ty, rest)) field_tys (TVar result_name), rest)
  ) constructors (TVar result_name) in
  let case_name = "case" ^ name in
  let case_ty = Forall (parameter, Star, Forall (result_name, Star,
      Arrow (result_ty, handlers_ty))) in
  let list_var = "__data_value" in
  let handler_vars = List.mapi (fun i _ -> "__data_case" ^ string_of_int i) constructors in
  let unfolded = Unfold (family, TVar parameter, Var list_var) in
  let applied = List.fold_left (fun fn handler -> App (fn, Var handler))
      (TyApp (unfolded, TVar result_name)) handler_vars in
  let case_body = List.fold_right (fun (handler, (_, fields)) body ->
    let field_tys = List.map (function `Recursive -> recursive_type | `Ordinary ty -> ty) fields in
    let handler_ty = List.fold_right (fun ty rest -> Arrow (ty, rest)) field_tys
        (TVar result_name) in
    Lam (handler, handler_ty, body)
  ) (List.combine handler_vars constructors) applied in
  let case_body = Lam (list_var, result_ty, case_body) in
  let case_body = TyLam (result_name, Star, case_body) |> fun body -> TyLam (parameter, Star, body) in
  let generated_case = EList [EAtom "def"; EAtom case_name; expr_of_ty case_ty;
      expr_of_term case_body] in
  generated_type :: generated_constructors @ [generated_case]

let rec load_internal stack path source_origins expansion_session =
  let path = canonical_module_path path in
  Surface_expansion.set_resource_source expansion_session path;
  if List.mem path stack then fail path "cyclic module import";
  Surface_expansion.charge_module_visit expansion_session ~source:path;
  let located =
    try
      let contents = Surface_expansion.read_source_file expansion_session path in
      Parser.parse_located
        ~charge_node:(fun () -> Surface_expansion.charge_parser_node expansion_session ~source:path)
        ~check_depth:(fun depth -> Surface_expansion.check_parser_depth expansion_session ~source:path depth)
        contents
    with
    | Parser.Parse_error message -> fail path message
    | Failure message -> fail path message
    | Sys_error message -> fail path message
  in
  let syntax = Parser.erase_locations ~origin_map:source_origins ~source:path
      ~charge_node:(fun () -> Surface_expansion.charge_parser_node expansion_session ~source:path)
      located in
  let forms = match syntax with
    | EList (EAtom "module" :: forms) -> forms
    | _ -> fail path "expected (module ... )"
  in
  let definitions = ref [] in
  let type_definitions = ref [] in
  let runtime_symbols = ref [] in
  let runtime_v1_imported = ref false in
  let index_v1_imported = ref false in
  let args_v1_imported = ref false in
  let syntax_definitions = ref [] in
  let object_syntax_definitions = ref [] in
  let lexical_binding_forms () =
    List.filter_map (fun definition ->
      match List.filter_map (function
        | Object_binding_operand (binder, body, _, _) -> Some (binder, body)
        | Object_expression_operand _ -> None) definition.object_syntax_operands with
      | [] -> None
      | [binder, body] ->
          let index placeholder =
            let rec find at = function
              | [] -> fail path ("unknown binding placeholder " ^ placeholder)
              | head :: _ when head = placeholder -> at
              | _ :: rest -> find (at + 1) rest
            in find 0 definition.object_syntax_arguments
          in
          Some (definition.object_syntax_name, (index binder, index body))
      | _ -> fail path ("syntax " ^ definition.object_syntax_name ^
          " currently supports one scoped binding descriptor"))
      !object_syntax_definitions
  in
  let context = ref [] in
  let closed_runtime_values () =
    close_definitions ~origin_map:source_origins !definitions
    |> List.map (fun definition -> definition.name, definition.value)
  in
  let main = ref None in
  let main_syntax = ref None in
  let main_origin = ref None in
  let main_expansion_traces = ref [] in
  let current_main_origin = ref None in
  let current_form_span = ref None in
  let current_form_located = ref None in
  let saw_main = ref false in
  let add_type_definition ?(deduplicate_import = false) (definition : type_definition) =
    match List.find_opt (fun existing -> existing.type_name = definition.type_name)
        !type_definitions with
    | Some (existing : type_definition)
      when deduplicate_import && existing.type_source_path = definition.type_source_path
        && existing.kind = definition.kind
        && Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session) existing.body definition.body -> ()
    | Some _ -> fail path ("duplicate type declaration " ^ definition.type_name)
    | None ->
        if List.exists (fun existing -> existing.name = definition.type_name) !definitions ||
           List.exists (fun existing -> existing.runtime_name = definition.type_name) !runtime_symbols then
          fail path ("type and term declarations share the name " ^ definition.type_name);
        (try
           if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session) [] definition.body <> definition.kind then
             fail path ("type declaration kind mismatch: " ^ definition.type_name)
         with Calculus.Error message -> fail path ("type declaration " ^ definition.type_name ^ ": " ^ message));
        type_definitions := !type_definitions @ [definition]
  in
  let add_definition ?(deduplicate_import = false) ?(already_closed = false)
      (definition : definition) =
    match List.find_opt (fun existing -> existing.name = definition.name) !definitions with
    | Some (existing : definition)
      when deduplicate_import && existing.definition_source_path = definition.definition_source_path
        && Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session) existing.ty definition.ty
        && existing.value = definition.value -> ()
    | Some _ -> fail path ("duplicate declaration " ^ definition.name)
    | None ->
        if List.exists (fun existing -> existing.runtime_name = definition.name)
            !runtime_symbols then fail path ("duplicate declaration " ^ definition.name);
        (try
           if List.exists (fun existing -> existing.type_name = definition.name)
               !type_definitions then
             fail path ("type and term declarations share the name " ^ definition.name);
           if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session) [] definition.ty <> Star then
             fail path ("declaration type is not proper: " ^ definition.name);
           Calculus.check ~meter:(Surface_expansion.calculus_meter expansion_session) ~origin_map:source_origins []
             (if already_closed && Calculus.free_term_vars definition.value = []
              then [] else !context) definition.value definition.ty
         with
         | Calculus.Located_error (origin, message) ->
             raise (Module_error (Source_origin.string_of_origin origin ^
               ": declaration " ^ definition.name ^ ": " ^ message))
         | Calculus.Error message ->
             fail path ("declaration " ^ definition.name ^ ": " ^ message));
        definitions := !definitions @ [definition];
        context := (definition.name, definition.ty) :: !context
  in
  let add_runtime_symbol ?(deduplicate_import = false) (symbol : runtime_symbol) =
    match List.find_opt (fun existing -> existing.runtime_name = symbol.runtime_name)
        !runtime_symbols with
    | Some existing
      when deduplicate_import && existing.runtime_symbol = symbol.runtime_symbol &&
        existing.runtime_literal = symbol.runtime_literal &&
        Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
          existing.runtime_type symbol.runtime_type -> ()
    | Some _ -> fail path ("duplicate runtime symbol " ^ symbol.runtime_name)
    | None ->
        if List.exists (fun existing -> existing.name = symbol.runtime_name) !definitions ||
           List.exists (fun existing -> existing.type_name = symbol.runtime_name) !type_definitions then
          fail path ("runtime symbol collides with declaration " ^ symbol.runtime_name);
        if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session)
            [] symbol.runtime_type <> Star then
          fail path ("runtime symbol type is not proper: " ^ symbol.runtime_name);
        runtime_symbols := !runtime_symbols @ [symbol];
        context := (symbol.runtime_name, symbol.runtime_type) :: !context
  in
  let import_syntax_definitions imported =
    List.iter (fun syntax ->
      if List.exists (fun existing ->
          existing.object_syntax_name = syntax.syntax_name)
          !object_syntax_definitions then
        fail path ("duplicate syntax declaration " ^ syntax.syntax_name);
      match List.find_opt (fun existing -> existing.syntax_name = syntax.syntax_name)
          !syntax_definitions with
      | Some existing when existing.syntax_source_path = syntax.syntax_source_path
        && existing.syntax_pattern = syntax.syntax_pattern
        && existing.syntax_template = syntax.syntax_template
        && existing.syntax_term_environment = syntax.syntax_term_environment
        && existing.syntax_type_environment = syntax.syntax_type_environment -> ()
      | Some _ -> fail path ("duplicate syntax declaration " ^ syntax.syntax_name)
      | None -> syntax_definitions := !syntax_definitions @ [syntax]
    ) imported
  in
  let import_object_syntax_definitions imported =
    List.iter (fun syntax ->
      if List.exists (fun existing -> existing.syntax_name = syntax.object_syntax_name)
          !syntax_definitions then
        fail path ("duplicate syntax declaration " ^ syntax.object_syntax_name);
      match List.find_opt (fun existing ->
          existing.object_syntax_name = syntax.object_syntax_name)
          !object_syntax_definitions with
      | Some existing
        when existing.object_syntax_source_path = syntax.object_syntax_source_path
          && existing.object_syntax_arguments = syntax.object_syntax_arguments
          && existing.object_syntax_type_parameters = syntax.object_syntax_type_parameters
          && existing.object_syntax_expression_arguments = syntax.object_syntax_expression_arguments
          && existing.object_syntax_operands = syntax.object_syntax_operands
          && existing.object_syntax_argument_types = syntax.object_syntax_argument_types
          && existing.object_syntax_result_type = syntax.object_syntax_result_type
          && existing.object_syntax_handler = syntax.object_syntax_handler
          && existing.object_syntax_reference = syntax.object_syntax_reference -> ()
      | Some _ -> fail path
          ("duplicate object syntax declaration " ^ syntax.object_syntax_name)
      | None -> object_syntax_definitions := !object_syntax_definitions @ [syntax]
    ) imported
  in
  let import_typed_exp_prelude () =
    let source = "<builtin:typed-exp>" in
    let bool_definition : type_definition = {
      type_name = "Bool"; kind = Star; body = Typed_exp.bool_ty;
      type_source_path = source;
    } in
    let exp_definition : type_definition = {
      type_name = "Exp"; kind = KArrow (Star, Star);
      body = TLam ("ExpAPI_A", Star,
        Typed_exp.exp_ty (TVar "ExpAPI_A"));
      type_source_path = source;
    } in
    let make_definition name value = {
      name; ty = Calculus.type_of ~meter:(Surface_expansion.calculus_meter expansion_session) ~origin_map:source_origins [] [] value; value;
      definition_source_path = source;
    } in
    List.iter (add_type_definition ~deduplicate_import:true)
      [bool_definition; exp_definition];
    List.iter (add_definition ~deduplicate_import:true)
      [make_definition "true" (Typed_exp.bool_term true);
       make_definition "false" (Typed_exp.bool_term false);
       make_definition "trueExp" (Typed_exp.quote_exp
         ~meter:(Surface_expansion.calculus_meter expansion_session)
         (Typed_exp.bool_term true));
       make_definition "falseExp" (Typed_exp.quote_exp
         ~meter:(Surface_expansion.calculus_meter expansion_session)
         (Typed_exp.bool_term false));
       make_definition "ifExp" Typed_exp.if_exp;
       make_definition "letExp" Typed_exp.let_exp_function]
  in
  let import_typed_exp_v1 () =
    import_typed_exp_prelude ();
    let source = "<builtin:typed-exp/v1>" in
    let type_definition name kind body : type_definition =
      { type_name = name; kind; body; type_source_path = source }
    in
    let make_definition name value = {
      name; ty = Calculus.type_of ~meter:(Surface_expansion.calculus_meter expansion_session) ~origin_map:source_origins [] [] value; value;
      definition_source_path = source;
    } in
    List.iter (add_type_definition ~deduplicate_import:true)
      [ type_definition "PExpF"
          (KArrow (KArrow (Star, Star),
            KArrow (KArrow (Star, Star), KArrow (Star, Star))))
          (TLam ("PExpAPI_V", KArrow (Star, Star),
            Typed_exp.pexp_f (TVar "PExpAPI_V")));
        type_definition "PExp" (KArrow (KArrow (Star, Star), KArrow (Star, Star)))
          (TLam ("PExpAPI_V", KArrow (Star, Star),
            TLam ("PExpAPI_A", Star,
              Typed_exp.pexp_ty (TVar "PExpAPI_V") (TVar "PExpAPI_A"))));
        type_definition "Eq" (KArrow (Star, KArrow (Star, Star)))
          (TLam ("PExpAPI_A", Star,
            TLam ("PExpAPI_B", Star,
              Typed_exp.eq_ty (TVar "PExpAPI_A") (TVar "PExpAPI_B"))));
        type_definition "IsAll" (KArrow (Star, Star))
          (TLam ("PExpAPI_A", Star, Typed_exp.is_all_ty (TVar "PExpAPI_A")));
        type_definition "StripAll" (KArrow (Star, Star))
          (TLam ("PExpAPI_A", Star, Typed_exp.strip_all_ty (TVar "PExpAPI_A")));
        type_definition "UnderAll" (KArrow (Star, Star))
          (TLam ("PExpAPI_A", Star, Typed_exp.under_all_ty (TVar "PExpAPI_A")));
        type_definition "Inst" (KArrow (Star, KArrow (Star, Star)))
          (TLam ("PExpAPI_A", Star,
            TLam ("PExpAPI_B", Star,
              Typed_exp.inst_ty (TVar "PExpAPI_A") (TVar "PExpAPI_B"))))];
    List.iter (add_definition ~deduplicate_import:true)
      [ make_definition "reflExp" (TyLam ("A", Star, Typed_exp.refl (TVar "A")));
        make_definition "varNode" Typed_exp.var_constructor;
        make_definition "absNode" Typed_exp.abs_constructor;
        make_definition "appNode" Typed_exp.app_constructor;
        make_definition "tabsNode" Typed_exp.tabs_constructor;
        make_definition "tappNode" Typed_exp.tapp_constructor;
        make_definition "foldNode" Typed_exp.fold_constructor;
        make_definition "unfoldNode" Typed_exp.unfold_constructor;
        make_definition "matchExp" Typed_exp.match_exp;
        make_definition "typedApplyExp" Typed_exp.typed_apply_exp;
        make_definition "identityExp"
          (TyLam ("A", Star,
            Typed_exp.closed_identity_repr (Arrow (TVar "A", TVar "A"))));
        make_definition "isAbsExp" Typed_exp.is_abs;
        make_definition "sizeExp" Typed_exp.size_exp ];
  in
  let import_runtime_v1 () =
    let runtime_source_path = "<builtin:runtime/v1>" in
    let unit_type = expand_type !type_definitions (TVar "Unit") in
    let expected_unit_type = Forall ("UnitR", Star,
      Arrow (TVar "UnitR", TVar "UnitR")) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        unit_type expected_unit_type) then
      fail path "builtin:runtime/v1 requires `Unit` to use the Church unit encoding";
    let bool_type = expand_type !type_definitions (TVar "Bool") in
    let expected_bool_type = Forall ("BoolR", Star,
      Arrow (TVar "BoolR", Arrow (TVar "BoolR", TVar "BoolR"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        bool_type expected_bool_type) then
      fail path "builtin:runtime/v1 requires `Bool` to use the Church boolean encoding";
    let io_type = expand_type !type_definitions (TVar "IO") in
    let expected_io_type = TLam ("IOA", Star,
      Forall ("IOR", Star,
        Arrow (Arrow (TVar "IOA", TVar "IOR"), TVar "IOR"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        io_type expected_io_type) then
      fail path "builtin:runtime/v1 requires `IO` to use the CPS continuation encoding";
    let byte_type = expand_type !type_definitions (TVar "Byte") in
    let expected_byte_type = Forall ("ByteR", Star,
      Arrow (Arrow (TVar "ByteR", TVar "ByteR"),
        Arrow (TVar "ByteR", TVar "ByteR"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        byte_type expected_byte_type) then
      fail path "builtin:runtime/v1 requires `Byte` to use the Church natural encoding";
    let string_type = expand_type !type_definitions (TVar "String") in
    let expected_string_type = Forall ("StringR", Star,
      Arrow (Arrow (byte_type,
          Arrow (TVar "StringR", TVar "StringR")),
        Arrow (TVar "StringR", TVar "StringR"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        string_type expected_string_type) then
      fail path "builtin:runtime/v1 requires `String` to use the Church list-of-Byte encoding";
    let declared_type = Arrow (TVar "Bool", TApp (TVar "IO", TVar "Unit"))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "writeBool"; runtime_type = declared_type;
      runtime_symbol = "stdout.bool/v1"; runtime_source_path;
      runtime_literal = None;
    };
    runtime_v1_imported := true;
    let write_string_type = Arrow (TVar "String",
      TApp (TVar "IO", TVar "Unit")) |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "writeString"; runtime_type = write_string_type;
      runtime_symbol = "stdout.utf8/v1"; runtime_source_path;
      runtime_literal = None;
    }
  in
  let import_filesystem_v1 () =
    let runtime_source_path = "<builtin:filesystem/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:filesystem/v1 requires `builtin:runtime/v1` to be imported first";
    let string_type = expand_type !type_definitions (TVar "String") in
    let error_type = expand_type !type_definitions (TVar "Error") in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        error_type string_type) then
      fail path "builtin:filesystem/v1 requires `Error` to use the String encoding";
    let result_type = expand_type !type_definitions (TVar "Result") in
    let expected_result_type = TLam ("Err", Star,
      TLam ("Ok", Star,
        Forall ("R", Star,
          Arrow (Arrow (TVar "Err", TVar "R"),
            Arrow (Arrow (TVar "Ok", TVar "R"), TVar "R"))))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        result_type expected_result_type) then
      fail path "builtin:filesystem/v1 requires `Result` to use the Church sum encoding";
    let read_file_type = Arrow (TVar "String",
      TApp (TVar "IO",
        TApp (TApp (TVar "Result", TVar "Error"), TVar "String")))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "readFile"; runtime_type = read_file_type;
      runtime_symbol = "filesystem.read-utf8/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let canonicalize_path_type = Arrow (TVar "String",
      TApp (TVar "IO",
        TApp (TApp (TVar "Result", TVar "Error"), TVar "String")))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "canonicalizePath"; runtime_type = canonicalize_path_type;
      runtime_symbol = "filesystem.canonicalize-path/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let path_equal_type = Arrow (TVar "String",
      Arrow (TVar "String", TVar "Bool"))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "pathEqualNative"; runtime_type = path_equal_type;
      runtime_symbol = "filesystem.path-equal/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let write_file_type = Arrow (TVar "String",
      Arrow (TVar "String",
        TApp (TVar "IO",
          TApp (TApp (TVar "Result", TVar "Error"), TVar "Unit"))))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "writeFile"; runtime_type = write_file_type;
      runtime_symbol = "filesystem.write-utf8/v1"; runtime_source_path;
      runtime_literal = None;
    }
  in
  let import_args_v1 () =
    let runtime_source_path = "<builtin:args/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:args/v1 requires `builtin:runtime/v1` to be imported first";
    let string_type = expand_type !type_definitions (TVar "String") in
    let error_type = expand_type !type_definitions (TVar "Error") in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        error_type string_type) then
      fail path "builtin:args/v1 requires `Error` to use the String encoding";
    let result_type = expand_type !type_definitions (TVar "Result") in
    let expected_result_type = TLam ("Err", Star,
      TLam ("Ok", Star,
        Forall ("R", Star,
          Arrow (Arrow (TVar "Err", TVar "R"),
            Arrow (Arrow (TVar "Ok", TVar "R"), TVar "R"))))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        result_type expected_result_type) then
      fail path "builtin:args/v1 requires `Result` to use the Church sum encoding";
    let args_list_type = expand_type !type_definitions (TVar "Args") in
    let expected_args_list_type = Forall ("ArgsResult", Star,
      Arrow (Arrow (string_type,
          Arrow (TVar "ArgsResult", TVar "ArgsResult")),
        Arrow (TVar "ArgsResult", TVar "ArgsResult"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        args_list_type expected_args_list_type) then
      fail path ("builtin:args/v1 requires `Args` to use the Church String-list encoding; got " ^
        Syntax.string_of_ty (Calculus.normalize
          ~meter:(Surface_expansion.calculus_meter expansion_session) args_list_type));
    let args_type = TApp (TVar "IO",
      TApp (TApp (TVar "Result", TVar "Error"),
        TVar "Args"))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "getArgs"; runtime_type = args_type;
      runtime_symbol = "args.utf8-list/v1"; runtime_source_path;
      runtime_literal = None;
    };
    args_v1_imported := true
  in
  let import_process_v1 () =
    let runtime_source_path = "<builtin:process/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:process/v1 requires `builtin:runtime/v1` to be imported first";
    if not !args_v1_imported then
      fail path "builtin:process/v1 requires `builtin:args/v1` to be imported first";
    let string_type = expand_type !type_definitions (TVar "String") in
    let error_type = expand_type !type_definitions (TVar "Error") in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        error_type string_type) then
      fail path "builtin:process/v1 requires `Error` to use the String encoding";
    let result_type = expand_type !type_definitions (TVar "Result") in
    let expected_result_type = TLam ("Err", Star,
      TLam ("Ok", Star,
        Forall ("R", Star,
          Arrow (Arrow (TVar "Err", TVar "R"),
            Arrow (Arrow (TVar "Ok", TVar "R"), TVar "R"))))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        result_type expected_result_type) then
      fail path "builtin:process/v1 requires `Result` to use the Church sum encoding";
    let args_type = expand_type !type_definitions (TVar "Args") in
    let expected_args_type = Forall ("ArgsResult", Star,
      Arrow (Arrow (string_type,
          Arrow (TVar "ArgsResult", TVar "ArgsResult")),
        Arrow (TVar "ArgsResult", TVar "ArgsResult"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        args_type expected_args_type) then
      fail path "builtin:process/v1 requires `Args` to use the Church String-list encoding";
    let process_type = Arrow (TVar "String",
      Arrow (TVar "Args",
        TApp (TVar "IO",
          TApp (TApp (TVar "Result", TVar "Error"), TVar "Unit"))))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "runProcess"; runtime_type = process_type;
      runtime_symbol = "process.direct/v1"; runtime_source_path;
      runtime_literal = None;
    }
  in
  let import_bytes_v1 () =
    let runtime_source_path = "<builtin:bytes/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:bytes/v1 requires `builtin:runtime/v1` to be imported first";
    let state_type = TVar "ByteFoldState" in
    let fold_type = Forall ("ByteFoldState", Star,
      Arrow (TVar "String",
        Arrow (Arrow (state_type, Arrow (TVar "Byte", state_type)),
          Arrow (state_type, state_type))))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "foldBytesLeft"; runtime_type = fold_type;
      runtime_symbol = "bytes.string-fold-left/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let byte_equal_type = Arrow (TVar "Byte", Arrow (TVar "Byte", TVar "Bool"))
      |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "byteEqualNative"; runtime_type = byte_equal_type;
      runtime_symbol = "bytes.byte-equal/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let string_equal_type = Arrow (TVar "String",
      Arrow (TVar "String", TVar "Bool")) |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "stringEqualNative"; runtime_type = string_equal_type;
      runtime_symbol = "bytes.string-equal/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let string_starts_with_type = Arrow (TVar "String",
      Arrow (TVar "String", TVar "Bool")) |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "stringStartsWithNative";
      runtime_type = string_starts_with_type;
      runtime_symbol = "bytes.string-starts-with/v1"; runtime_source_path;
      runtime_literal = None;
    };
    let contains_byte_type = Arrow (TVar "String",
      Arrow (TVar "Byte", TVar "Bool")) |> expand_type !type_definitions in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "stringContainsByteNative"; runtime_type = contains_byte_type;
      runtime_symbol = "bytes.string-contains-byte/v1"; runtime_source_path;
      runtime_literal = None;
    }
  in
  let import_index_v1 () =
    let runtime_source_path = "<builtin:index/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:index/v1 requires `builtin:runtime/v1` to be imported first";
    let index_type = expand_type !type_definitions (TVar "Index") in
    let expected_index_type = Forall ("IndexN", Star,
      Arrow (Arrow (TVar "IndexN", TVar "IndexN"),
        Arrow (TVar "IndexN", TVar "IndexN"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        index_type expected_index_type) then
      fail path "builtin:index/v1 requires `Index` to use the Church natural encoding";
    let bool_type = expand_type !type_definitions (TVar "Bool") in
    let expected_bool_type = Forall ("IndexBoolC", Star,
      Arrow (TVar "IndexBoolC",
        Arrow (TVar "IndexBoolC", TVar "IndexBoolC"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        bool_type expected_bool_type) then
      fail path "builtin:index/v1 requires `Bool` to use the Church boolean encoding";
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "indexZero"; runtime_type = index_type;
      runtime_symbol = "index.zero/v1"; runtime_source_path;
      runtime_literal = None;
    };
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "indexLimit"; runtime_type = index_type;
      runtime_symbol = "index.limit/v1"; runtime_source_path;
      runtime_literal = None;
    };
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "indexSucc"; runtime_type = Arrow (index_type, index_type);
      runtime_symbol = "index.succ/v1"; runtime_source_path;
      runtime_literal = None;
    };
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "indexEqual";
      runtime_type = Arrow (index_type, Arrow (index_type, bool_type));
      runtime_symbol = "index.equal/v1"; runtime_source_path;
      runtime_literal = None;
    };
    index_v1_imported := true
  in
  let import_text_v1 () =
    let runtime_source_path = "<builtin:text/v1>" in
    if not !runtime_v1_imported then
      fail path "builtin:text/v1 requires `builtin:runtime/v1` to be imported first";
    if not !index_v1_imported then
      fail path "builtin:text/v1 requires `builtin:index/v1` to be imported first";
    let string_type = expand_type !type_definitions (TVar "String") in
    let byte_type = expand_type !type_definitions (TVar "Byte") in
    let expected_string_type = Forall ("TextR", Star,
      Arrow (Arrow (byte_type, Arrow (TVar "TextR", TVar "TextR")),
        Arrow (TVar "TextR", TVar "TextR"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        string_type expected_string_type) then
      fail path "builtin:text/v1 requires `String` to use the Church list-of-Byte encoding";
    let index_type = expand_type !type_definitions (TVar "Index") in
    let expected_index_type = Forall ("TextN", Star,
      Arrow (Arrow (TVar "TextN", TVar "TextN"),
        Arrow (TVar "TextN", TVar "TextN"))) in
    if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session)
        index_type expected_index_type) then
      fail path "builtin:text/v1 requires `Index` to use the Church natural encoding";
    let slice_type = Arrow (string_type,
      Arrow (index_type, Arrow (index_type, string_type))) in
    add_runtime_symbol ~deduplicate_import:true {
      runtime_name = "sliceString"; runtime_type = slice_type;
      runtime_symbol = "text.utf8-slice/v1"; runtime_source_path;
      runtime_literal = None;
    }
  in
  let next_runtime_string = ref 0 in
  let max_string_literal_bytes = 1_048_576 in
  let literal_failure expression message =
    match Source_origin.find_expr source_origins expression with
    | Some origin -> raise (Calculus.Located_error (origin, message))
    | None -> fail path message
  in
  let valid_utf8 value =
    let length = String.length value in
    let byte index = Char.code value.[index] in
    let continuation index = index < length && byte index land 0xc0 = 0x80 in
    let between index low high = index < length &&
      byte index >= low && byte index <= high in
    let rec scan index =
      if index = length then true
      else
        let first = byte index in
        if first <= 0x7f then scan (index + 1)
        else if first >= 0xc2 && first <= 0xdf && continuation (index + 1) then
          scan (index + 2)
        else if first = 0xe0 && between (index + 1) 0xa0 0xbf &&
            continuation (index + 2) then scan (index + 3)
        else if first >= 0xe1 && first <= 0xec && continuation (index + 1) &&
            continuation (index + 2) then scan (index + 3)
        else if first = 0xed && between (index + 1) 0x80 0x9f &&
            continuation (index + 2) then scan (index + 3)
        else if first >= 0xee && first <= 0xef && continuation (index + 1) &&
            continuation (index + 2) then scan (index + 3)
        else if first = 0xf0 && between (index + 1) 0x90 0xbf &&
            continuation (index + 2) && continuation (index + 3) then
          scan (index + 4)
        else if first >= 0xf1 && first <= 0xf3 && continuation (index + 1) &&
            continuation (index + 2) && continuation (index + 3) then
          scan (index + 4)
        else if first = 0xf4 && between (index + 1) 0x80 0x8f &&
            continuation (index + 2) && continuation (index + 3) then
          scan (index + 4)
        else false
    in
    scan 0
  in
  let lower_runtime_string_literals expression =
    let reserved_names = ref [] in
    let rec reserve = function
      | EAtom name when not (Parser.is_string_literal name) ->
          reserved_names := name :: !reserved_names
      | EVar name -> reserved_names := name :: !reserved_names
      | EList forms -> List.iter reserve forms
      | EAtom _ -> ()
    in
    reserve expression;
    let rec lower expression = match expression with
    | EAtom literal when Parser.is_string_literal literal ->
        if not !runtime_v1_imported then
          literal_failure expression "string literals require import of builtin:runtime/v1";
        let value = try Parser.decode_string_literal literal with Failure message ->
          literal_failure expression message in
        if String.length value > max_string_literal_bytes then
          literal_failure expression
            (Printf.sprintf "string literal exceeds %d byte limit"
              max_string_literal_bytes);
        if not (valid_utf8 value) then
          literal_failure expression "string literal is not valid UTF-8";
        let rec fresh_name () =
          let index = !next_runtime_string in
          incr next_runtime_string;
          let name = Printf.sprintf "__fomega_string_%s_%d"
              (Digest.to_hex (Digest.string path)) index in
          if List.mem name !reserved_names || List.mem_assoc name !context ||
             List.exists (fun symbol -> symbol.runtime_name = name) !runtime_symbols
          then fresh_name () else name
        in
        let runtime_name = fresh_name () in
        add_runtime_symbol {
          runtime_name;
          runtime_type = expand_type !type_definitions (TVar "String");
          runtime_symbol = "literal.utf8/v1";
          runtime_source_path = path;
          runtime_literal = Some value;
        };
        reserved_names := runtime_name :: !reserved_names;
        Source_origin.inherit_expr source_origins expression (EAtom runtime_name)
    | EList forms ->
        let lowered = EList (List.map lower forms) in
        Source_origin.inherit_expr source_origins expression lowered
    | expression -> expression
    in
    lower expression
  in
  let rec process_form form =
    if !saw_main then fail path "main must be the final module form";
    match form with
    | EList [EAtom "import"; EAtom child] ->
        if strip_quotes child = "builtin:typed-exp" then import_typed_exp_prelude ()
        else if strip_quotes child = "builtin:typed-exp/v1" then import_typed_exp_v1 ()
        else if strip_quotes child = "builtin:runtime/v1" then import_runtime_v1 ()
        else if strip_quotes child = "builtin:filesystem/v1" then import_filesystem_v1 ()
        else if strip_quotes child = "builtin:args/v1" then import_args_v1 ()
        else if strip_quotes child = "builtin:process/v1" then import_process_v1 ()
        else if strip_quotes child = "builtin:bytes/v1" then import_bytes_v1 ()
        else if strip_quotes child = "builtin:index/v1" then import_index_v1 ()
        else if strip_quotes child = "builtin:text/v1" then import_text_v1 ()
        else (
          let imported = load_internal (path :: stack) (imported_path path child)
              source_origins expansion_session in
          List.iter (add_type_definition ~deduplicate_import:true) imported.type_definitions;
          List.iter (add_runtime_symbol ~deduplicate_import:true) imported.runtime_symbols;
          if List.exists (fun symbol -> symbol.runtime_symbol = "stdout.bool/v1")
              imported.runtime_symbols then runtime_v1_imported := true;
          if List.exists (fun symbol -> symbol.runtime_symbol = "args.utf8-list/v1")
              imported.runtime_symbols then args_v1_imported := true;
          if List.exists (fun symbol -> symbol.runtime_symbol = "index.zero/v1")
              imported.runtime_symbols then index_v1_imported := true;
          List.iter (add_definition ~deduplicate_import:true) imported.definitions;
          import_syntax_definitions imported.syntax_definitions;
          import_object_syntax_definitions imported.object_syntax_definitions)
    | EList [EAtom "type"; EAtom name; declared_kind; expression] ->
        let kind = (try Parser.kind declared_kind with Failure message -> fail path message) in
        let body = (try Parser.ty expression with Failure message -> fail path message)
          |> expand_type !type_definitions in
        let definition : type_definition =
          { type_name = name; kind; body; type_source_path = path } in
        add_type_definition definition
    | EList [EAtom "def"; EAtom name; declared_type; expression] ->
        let ty = (try Parser.ty declared_type with Failure message -> fail path message)
          |> expand_type !type_definitions in
        let expression, _expansion_traces =
          try expand_syntax ~source_origins ~session:expansion_session
              ?template_budget:expansion_session.Surface_expansion.template_budget
              path !syntax_definitions expression with
          | (Failure message | Module_error message) -> fail path message
        in
        let expression = lower_runtime_string_literals expression in
        let expression = expand_surface_term_types !type_definitions expression in
        let rec needs_typed_surface_representation = function
          | EList (EAtom ("let" | "if" | "when") :: _) -> true
          | EList forms -> List.exists needs_typed_surface_representation forms
          | _ -> false
        in
        let representation = needs_typed_surface_representation expression ||
          Surface_expansion.contains_surface_extension expansion_session expression in
        let expression = if representation then
            List.fold_left (fun expression definition ->
              substitute_surface_term ~source_origins ~session:expansion_session
                ~source:path definition.name definition.value expression)
              expression (close_definitions ~origin_map:source_origins !definitions)
          else expression in
        let expression = Parser.resolve_lexical_ids ~origin_map:source_origins
            ~binding_forms:(lexical_binding_forms ())
            ~global_terms:(List.map fst !context)
            ~charge_node:(fun () -> Surface_expansion.charge_lexical_resolution_node
              expansion_session ~source:path) expression in
        let label = match !current_form_span with
          | Some span -> Printf.sprintf "%s:%d:%d" path
              span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column
          | None -> path in
        let value =
          try
            if representation then
              let result = Surface_expansion.compile_contextual expansion_session
                ~expected_type:ty ~representation:true label expression in
              result.Surface_expansion.core_program
            else
              Parser.term_with_origins source_origins expression
              |> expand_term_types ~source_origins !type_definitions
          with
          | Calculus.Located_error (origin, message) ->
              raise (Module_error (Source_origin.string_of_origin origin ^
                ": declaration " ^ name ^ ": " ^ message))
          | Calculus.Error message ->
              fail path ("declaration " ^ name ^ ": " ^ message)
          | Failure message ->
              fail path ("declaration " ^ name ^ ": " ^ message)
        in
        let definition : definition = { name; ty; value; definition_source_path = path } in
        add_definition ~already_closed:true definition
    | EList [EAtom "syntax"; EAtom name; pattern; template] ->
        if List.exists (fun existing ->
            existing.object_syntax_name = name) !object_syntax_definitions then
          fail path ("duplicate syntax declaration " ^ name);
        (match pattern with
         | EList (EAtom head :: _) when head = name -> ()
         | _ -> fail path ("syntax " ^ name ^ " pattern must begin with its name"));
        (match List.find_opt (fun existing -> existing.syntax_name = name)
            !syntax_definitions with
         | Some _ -> fail path ("duplicate syntax declaration " ^ name)
         | None ->
             let template_span = match !current_form_located with
               | Some { Parser.node = Parser.LList [_head; _name; _pattern; template]; _ } ->
                   template.Parser.span
               | _ -> Option.value !current_form_span ~default:located.Parser.span
             in
             syntax_definitions := !syntax_definitions @
               [{ syntax_name = name; syntax_pattern = pattern;
                  syntax_template = template;
                  syntax_term_environment = closed_runtime_values ();
                  syntax_type_environment = !type_definitions;
                  syntax_source_path = path;
                  syntax_source_span = Option.value !current_form_span ~default:located.Parser.span;
                  syntax_template_span = template_span }])
    | EList [EAtom "syntax-object"; EAtom name; pattern;
        EAtom handler_name; reference] ->
        if List.exists (fun existing -> existing.syntax_name = name)
            !syntax_definitions then
          fail path ("duplicate syntax declaration " ^ name);
        let arguments = match pattern with
          | EList (EAtom head :: variables)
            when head = name && List.length variables = 2 ->
              let variables = List.map (function
                | EAtom variable when String.length variable > 1
                    && variable.[0] = '$' -> variable
                | _ -> fail path
                    ("object syntax " ^ name ^ " requires two $argument placeholders"))
                  variables in
              (match variables with
               | [first; second] when first <> second -> variables
               | _ -> fail path
                   ("object syntax " ^ name ^ " requires two distinct arguments"))
          | _ -> fail path
              ("object syntax " ^ name ^ " pattern must be (" ^ name ^ " $arg1 $arg2)")
        in
        if List.mem name ["let"; "if"; "when"] then
          fail path ("object syntax cannot replace reserved form " ^ name);
        let handler = match List.find_opt (fun definition ->
            definition.name = handler_name)
            (close_definitions ~origin_map:source_origins !definitions) with
          | Some definition -> definition
          | None -> fail path ("unknown object syntax handler " ^ handler_name)
        in
        let exp_bool = Typed_exp.exp_ty Typed_exp.bool_ty in
        let handler_type = Arrow (exp_bool, Arrow (exp_bool, exp_bool)) in
        if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session) handler.ty handler_type) then
          fail path ("object syntax handler " ^ handler_name ^
            " must have type (Exp Bool) -> (Exp Bool) -> (Exp Bool)");
        let argument_types = [Typed_exp.bool_ty; Typed_exp.bool_ty] in
        let result_type = Typed_exp.bool_ty in
        let source = { object_syntax_name = name; object_syntax_arguments = arguments;
          object_syntax_type_parameters = [];
          object_syntax_expression_arguments = List.combine arguments argument_types;
          object_syntax_operands = List.map2 (fun placeholder ty ->
            Object_expression_operand (placeholder, ty)) arguments argument_types;
          object_syntax_argument_types = argument_types;
          object_syntax_result_type = result_type;
          object_syntax_handler = handler.value; object_syntax_reference = Some reference;
          object_syntax_source_path = path } in
        (match List.find_opt (fun existing ->
            existing.object_syntax_name = name) !object_syntax_definitions with
         | Some _ -> fail path ("duplicate object syntax declaration " ^ name)
         | None -> object_syntax_definitions := !object_syntax_definitions @ [source])
    | EList [EAtom "syntax-object/v1"; EAtom name; pattern;
        EList descriptors; result_syntax; EAtom handler_name; reference] ->
        if List.exists (fun existing -> existing.syntax_name = name)
            !syntax_definitions then
          fail path ("duplicate syntax declaration " ^ name);
        if List.exists (fun existing -> existing.object_syntax_name = name)
            !object_syntax_definitions then
          fail path ("duplicate object syntax declaration " ^ name);
        let arguments = match pattern with
          | EList (EAtom head :: variables) when head = name ->
              List.map (function
                | EAtom variable when String.length variable > 1
                    && variable.[0] = '$' -> variable
                | _ -> fail path ("object syntax " ^ name ^
                    " requires $argument placeholders")) variables
          | _ -> fail path ("object syntax " ^ name ^
              " pattern must begin with its name")
        in
        let saw_expression = ref false in
        let type_parameters = ref [] in
        let expression_arguments = ref [] in
        let kind_context = ref [] in
        let binding_count = ref 0 in
        let descriptors = List.map (function
          | EList [EAtom "type"; EAtom placeholder; EAtom ":"; kind_syntax]
              when String.length placeholder > 1 && placeholder.[0] = '$' ->
              if !saw_expression then
                fail path ("syntax-object/v1 " ^ name ^
                  " requires type descriptors before expression descriptors");
              let kind = (try Parser.kind kind_syntax with Failure message -> fail path message) in
              let binder = String.sub placeholder 1 (String.length placeholder - 1) in
              if List.mem_assoc binder !kind_context then
                fail path ("syntax-object/v1 " ^ name ^ " has duplicate type parameter " ^ binder);
              type_parameters := !type_parameters @ [placeholder, binder, kind];
              kind_context := !kind_context @ [binder, kind];
              `Type (placeholder, binder, kind)
          | EList [EAtom "expr"; EAtom placeholder; EAtom ":"; type_syntax]
              when String.length placeholder > 1 && placeholder.[0] = '$' ->
              saw_expression := true;
              let ty = (try Parser.ty type_syntax with Failure message -> fail path message)
                |> expand_type !type_definitions in
              (try if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session) !kind_context ty <> Star then
                 fail path ("object syntax operand type " ^ placeholder ^
                   " is not of kind *")
               with Calculus.Error message -> fail path message);
              expression_arguments := !expression_arguments @ [placeholder, ty];
              `Expr (placeholder, ty)
          | EList [EAtom "bind"; EAtom binder; EAtom body; EAtom ":";
              domain_syntax; EAtom "=>"; codomain_syntax]
              when String.length binder > 1 && binder.[0] = '$' &&
                   String.length body > 1 && body.[0] = '$' ->
              saw_expression := true;
              incr binding_count;
              let parse_binding_type role syntax =
                let ty = (try Parser.ty syntax with Failure message -> fail path message)
                  |> expand_type !type_definitions in
                (try if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session) !kind_context ty <> Star then
                   fail path ("object syntax binding " ^ role ^ " type must have kind *")
                 with Calculus.Error message -> fail path message);
                ty
              in
              let domain = parse_binding_type "domain" domain_syntax in
              let codomain = parse_binding_type "codomain" codomain_syntax in
              `Bind (binder, body, domain, codomain)
          | _ -> fail path ("syntax-object/v1 " ^ name ^
              " accepts type, expr, and (bind $name $body : A => B) descriptors")) descriptors
        in
        let descriptor_names = List.map (function
          | `Type (placeholder, _, _) | `Expr (placeholder, _) -> [placeholder]
          | `Bind (binder, body, _, _) -> [binder; body]) descriptors
          |> List.concat in
        if !binding_count > 1 then
          fail path ("syntax-object/v1 " ^ name ^
            " currently supports one scoped binding descriptor");
        if List.length arguments <> List.length descriptor_names then
          fail path ("syntax-object/v1 " ^ name ^
            " pattern and descriptor arities differ");
        if List.length (List.sort_uniq String.compare arguments) <> List.length arguments
            || List.length (List.sort_uniq String.compare descriptor_names) <>
              List.length descriptor_names then
          fail path ("syntax-object/v1 " ^ name ^ " has duplicate placeholders");
        if arguments <> descriptor_names then
          fail path ("syntax-object/v1 " ^ name ^
            " descriptor placeholders must match the pattern in order");
        let result_type = (try Parser.ty result_syntax with Failure message -> fail path message)
          |> expand_type !type_definitions in
        (try if Calculus.kind_of ~meter:(Surface_expansion.calculus_meter expansion_session) !kind_context result_type <> Star then
           fail path ("object syntax result type is not of kind *")
         with Calculus.Error message -> fail path message);
        let handler = match List.find_opt (fun definition ->
            definition.name = handler_name)
            (close_definitions ~origin_map:source_origins !definitions) with
          | Some definition -> definition
          | None -> fail path ("unknown object syntax handler " ^ handler_name)
        in
        let exp_type ty = Typed_exp.exp_ty ty in
        let operands = List.filter_map (function
          | `Expr (placeholder, ty) ->
              Some (Object_expression_operand (placeholder, ty))
          | `Bind (binder, body, domain, codomain) ->
              Some (Object_binding_operand
                (binder, body, domain, codomain))
          | `Type _ -> None) descriptors in
        let handler_type = List.fold_right (fun descriptor rest -> match descriptor with
            | `Type (_, binder, kind) -> Forall (binder, kind, rest)
            | `Expr (_, operand_type) -> Arrow (exp_type operand_type, rest)
            | `Bind (_, _, domain, codomain) ->
                Arrow (exp_type (Arrow (domain, codomain)), rest))
            descriptors (exp_type result_type) in
        if not (Calculus.type_equal ~meter:(Surface_expansion.calculus_meter expansion_session) handler.ty handler_type) then
          fail path ("object syntax handler " ^ handler_name ^
            " does not match this declaration's typed Exp signature");
        let source = { object_syntax_name = name; object_syntax_arguments = arguments;
          object_syntax_type_parameters = !type_parameters;
          object_syntax_expression_arguments = !expression_arguments;
          object_syntax_operands = operands;
          object_syntax_argument_types = List.map snd !expression_arguments;
          object_syntax_result_type = result_type;
          object_syntax_handler = handler.value;
          object_syntax_reference = (match reference with
            | EList [EAtom "generated-only"] -> None
            | _ -> Some reference);
          object_syntax_source_path = path } in
        object_syntax_definitions := !object_syntax_definitions @ [source]
    | EList [EAtom "main"; expression] ->
        let expression, expansion_traces =
          let source_span = Option.map snd !current_main_origin in
          try expand_syntax ?source_span ~source_origins ~session:expansion_session
              ?template_budget:expansion_session.Surface_expansion.template_budget
              path !syntax_definitions expression with
          | (Failure message | Module_error message) ->
              let prefix = match !current_main_origin with
                | Some (source, span) -> Printf.sprintf "%s:%d:%d: " source
                    span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column
                | None -> path ^ ": "
              in
              let path_prefix = path ^ ": " in
              let message =
                if String.length message >= String.length path_prefix
                    && String.sub message 0 (String.length path_prefix) = path_prefix
                then String.sub message (String.length path_prefix)
                    (String.length message - String.length path_prefix)
                else message
              in failwith (prefix ^ message)
        in
        main_expansion_traces := expansion_traces;
        let expression = lower_runtime_string_literals expression in
        let expression = Parser.resolve_lexical_ids ~origin_map:source_origins
            ~binding_forms:(lexical_binding_forms ())
            ~global_terms:(List.map fst !context)
            ~charge_node:(fun () -> Surface_expansion.charge_lexical_resolution_node
              expansion_session ~source:path) expression in
        main_syntax := Some expression;
        (match try Some (Parser.term_with_origins source_origins expression)
          with Failure _ -> None with
         | None -> ()
         | Some term ->
             let term = expand_term_types ~source_origins !type_definitions term in
             main := Some term);
        saw_main := true
    | EList (EAtom "data" :: EAtom name :: EList parameters :: constructors) ->
        let recursive = List.exists (function
          | EList (_ :: fields) -> List.exists (function
              | EList (EAtom "rec" :: _) -> true
              | _ -> false) fields
          | _ -> false) constructors in
        let generated = if recursive
          then expand_recursive_data_form path name parameters constructors
          else expand_data_form path name parameters constructors in
        List.iter process_form generated
    | _ -> fail path
        "expected import, type, data, def, syntax, syntax-object, or final main form"
  in
  let located_forms = match located.Parser.node with
    | Parser.LList (_ :: forms) -> forms
    | _ -> []
  in
  List.iter2 (fun form located_form ->
    Surface_expansion.set_resource_source expansion_session path;
    current_form_span := Some located_form.Parser.span;
    current_form_located := Some located_form;
    (match form, located_form.Parser.node with
     | EList [EAtom "main"; _], Parser.LList [_head; body] ->
         let origin = Some (path, body.Parser.span) in
         main_origin := origin;
         current_main_origin := origin
     | _ -> current_main_origin := None);
    try process_form form with
    | Module_error message ->
        let span = located_form.Parser.span in
        failwith (Printf.sprintf "%s:%d:%d: %s" path
          span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column message)
  ) forms located_forms;
  { definitions = !definitions; type_definitions = !type_definitions;
    runtime_symbols = !runtime_symbols;
    syntax_definitions = !syntax_definitions;
    object_syntax_definitions = !object_syntax_definitions;
    main = !main; main_syntax = !main_syntax; main_origin = !main_origin;
    main_expansion_traces = !main_expansion_traces;
    source_origins }

let load_file ?session path =
  let source_origins = Source_origin.create () in
  let expansion_session = match session with
    | Some session -> session
    | None -> Surface_expansion.create_session ~source_origins ()
  in
  expansion_session.Surface_expansion.source_origins <- Some source_origins;
  Surface_expansion.set_resource_source expansion_session path;
  let loaded = load_internal [] path source_origins expansion_session in
  match loaded.main with
  | None -> loaded, None
  | Some main ->
      (try
         Surface_expansion.set_resource_source expansion_session path;
         let runtime_context = List.map (fun definition ->
           definition.name, definition.ty) loaded.definitions @
           List.map (fun symbol -> symbol.runtime_name, symbol.runtime_type)
             loaded.runtime_symbols in
         let ty = Calculus.type_of ~meter:(Surface_expansion.calculus_meter expansion_session)
             ~origin_map:source_origins [] runtime_context main in
         loaded, Some ty
       with
       | Calculus.Located_error (origin, message) ->
         raise (Module_error (Source_origin.string_of_origin origin ^
           ": main: " ^ message))
       | Calculus.Error message ->
         let location = match loaded.main_origin with
           | Some (source, span) -> Printf.sprintf "%s:%d:%d: " source
               span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column
           | None -> path ^ ": "
         in
         let traces = match loaded.main_expansion_traces with
           | [] -> ""
           | traces -> " (" ^ String.concat "; " traces ^ ")"
         in raise (Module_error (location ^ "main: " ^ message ^ traces)))
