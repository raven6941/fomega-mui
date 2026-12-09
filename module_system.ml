open Syntax

type definition = { name : string; ty : ty; value : term; definition_source_path : string }
type type_definition = { type_name : string; kind : kind; body : ty; type_source_path : string }
type loaded = {
  definitions : definition list;
  type_definitions : type_definition list;
  main : term option;
}

exception Module_error of string

let fail path message = raise (Module_error (path ^ ": " ^ message))

let read_file path =
  try
    let ic = open_in path in
    let contents = really_input_string ic (in_channel_length ic) in
    close_in ic;
    contents
  with Sys_error message -> raise (Module_error message)

let strip_quotes value =
  let length = String.length value in
  if length >= 2 && value.[0] = '"' && value.[length - 1] = '"' then
    String.sub value 1 (length - 2)
  else value

let imported_path parent child =
  let child = strip_quotes child in
  if Filename.is_relative child then Filename.concat (Filename.dirname parent) child
  else child

let expand_type aliases ty =
  List.fold_left (fun ty alias ->
    Calculus.subst_ty alias.type_name alias.body ty) ty aliases

let rec expand_term_types aliases = function
  | Var _ as term -> term
  | Lam (x, ty, body) -> Lam (x, expand_type aliases ty, expand_term_types aliases body)
  | App (fn, arg) -> App (expand_term_types aliases fn, expand_term_types aliases arg)
  | TyLam (x, k, body) -> TyLam (x, k, expand_term_types aliases body)
  | TyApp (fn, ty) -> TyApp (expand_term_types aliases fn, expand_type aliases ty)
  | Fold (f, a, body) -> Fold (expand_type aliases f, expand_type aliases a,
      expand_term_types aliases body)
  | Unfold (f, a, body) -> Unfold (expand_type aliases f, expand_type aliases a,
      expand_term_types aliases body)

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

let rec expr_of_term = function
  | Var name -> EAtom name
  | Lam (name, annotation, body) ->
      EList [EAtom "lam"; EList [EAtom name; expr_of_ty annotation]; expr_of_term body]
  | App (fn, arg) -> EList [EAtom "app"; expr_of_term fn; expr_of_term arg]
  | TyLam (name, kind, body) ->
      EList [EAtom "tlam"; EList [EAtom name; expr_of_kind kind]; expr_of_term body]
  | TyApp (fn, arg) -> EList [EAtom "tapp"; expr_of_term fn; expr_of_ty arg]
  | Fold (family, index, body) ->
      EList [EAtom "fold"; expr_of_ty family; expr_of_ty index; expr_of_term body]
  | Unfold (family, index, body) ->
      EList [EAtom "unfold"; expr_of_ty family; expr_of_ty index; expr_of_term body]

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

let rec load_internal stack path =
  if List.mem path stack then fail path "cyclic module import";
  let syntax =
    try Parser.parse (read_file path) with
    | Parser.Parse_error message -> fail path message
    | Failure message -> fail path message
  in
  let forms = match syntax with
    | EList (EAtom "module" :: forms) -> forms
    | _ -> fail path "expected (module ... )"
  in
  let definitions = ref [] in
  let type_definitions = ref [] in
  let context = ref [] in
  let runtime_values = ref [] in
  let main = ref None in
  let saw_main = ref false in
  let add_type_definition ?(deduplicate_import = false) (definition : type_definition) =
    match List.find_opt (fun existing -> existing.type_name = definition.type_name)
        !type_definitions with
    | Some (existing : type_definition)
      when deduplicate_import && existing.type_source_path = definition.type_source_path
        && existing.kind = definition.kind
        && Calculus.type_equal existing.body definition.body -> ()
    | Some _ -> fail path ("duplicate type declaration " ^ definition.type_name)
    | None ->
        if List.exists (fun existing -> existing.name = definition.type_name) !definitions then
          fail path ("type and term declarations share the name " ^ definition.type_name);
        (try
           if Calculus.kind_of [] definition.body <> definition.kind then
             fail path ("type declaration kind mismatch: " ^ definition.type_name)
         with Calculus.Error message -> fail path ("type declaration " ^ definition.type_name ^ ": " ^ message));
        type_definitions := !type_definitions @ [definition]
  in
  let add_definition ?(deduplicate_import = false) (definition : definition) =
    match List.find_opt (fun existing -> existing.name = definition.name) !definitions with
    | Some (existing : definition)
      when deduplicate_import && existing.definition_source_path = definition.definition_source_path
        && Calculus.type_equal existing.ty definition.ty
        && existing.value = definition.value -> ()
    | Some _ -> fail path ("duplicate declaration " ^ definition.name)
    | None ->
        (try
           if List.exists (fun existing -> existing.type_name = definition.name)
               !type_definitions then
             fail path ("type and term declarations share the name " ^ definition.name);
           if Calculus.kind_of [] definition.ty <> Star then
             fail path ("declaration type is not proper: " ^ definition.name);
           Calculus.check [] !context definition.value definition.ty
         with Calculus.Error message -> fail path ("declaration " ^ definition.name ^ ": " ^ message));
        let expanded_value = List.fold_left
            (fun term (name, value) -> Calculus.subst_term name value term)
            definition.value !runtime_values in
        let expanded = { definition with value = expanded_value } in
        definitions := !definitions @ [expanded];
        context := (definition.name, definition.ty) :: !context;
        runtime_values := !runtime_values @ [definition.name, expanded_value]
  in
  let rec process_form form =
    if !saw_main then fail path "main must be the final module form";
    match form with
    | EList [EAtom "import"; EAtom child] ->
        let imported = load_internal (path :: stack) (imported_path path child) in
        List.iter (add_type_definition ~deduplicate_import:true) imported.type_definitions;
        List.iter (add_definition ~deduplicate_import:true) imported.definitions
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
        let value = (try Parser.term expression with Failure message -> fail path message)
          |> expand_term_types !type_definitions in
        let definition : definition = { name; ty; value; definition_source_path = path } in
        add_definition definition
    | EList [EAtom "main"; expression] ->
        let term = (try Parser.term expression with Failure message -> fail path message)
          |> expand_term_types !type_definitions in
        let term = List.fold_left
            (fun term (name, value) -> Calculus.subst_term name value term)
            term !runtime_values in
        main := Some term;
        saw_main := true
    | EList (EAtom "data" :: EAtom name :: EList parameters :: constructors) ->
        List.iter process_form (expand_data_form path name parameters constructors)
    | _ -> fail path "expected import, type, data, def, or final main form"
  in
  List.iter process_form forms;
  { definitions = !definitions; type_definitions = !type_definitions; main = !main }

let load_file path =
  let loaded = load_internal [] path in
  match loaded.main with
  | None -> fail path "module has no main expression"
  | Some main ->
      (try
         let ty = Calculus.type_of [] [] main in
         loaded, ty
       with Calculus.Error message -> fail path ("main: " ^ message))
