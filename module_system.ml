open Syntax

type definition = { name : string; ty : ty; value : term }
type type_definition = { type_name : string; kind : kind; body : ty }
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
  let add_type_definition definition =
    if List.exists (fun existing -> existing.type_name = definition.type_name)
        !type_definitions then
      fail path ("duplicate type declaration " ^ definition.type_name);
    if List.exists (fun existing -> existing.name = definition.type_name) !definitions then
      fail path ("type and term declarations share the name " ^ definition.type_name);
    (try
       if Calculus.kind_of [] definition.body <> definition.kind then
         fail path ("type declaration kind mismatch: " ^ definition.type_name)
     with Calculus.Error message -> fail path ("type declaration " ^ definition.type_name ^ ": " ^ message));
    type_definitions := !type_definitions @ [definition]
  in
  let add_definition definition =
    if List.exists (fun existing -> existing.name = definition.name) !definitions then
      fail path ("duplicate declaration " ^ definition.name);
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
  List.iter (fun form ->
    if !saw_main then fail path "main must be the final module form";
    match form with
    | EList [EAtom "import"; EAtom child] ->
        let imported = load_internal (path :: stack) (imported_path path child) in
        List.iter add_type_definition imported.type_definitions;
        List.iter add_definition imported.definitions
    | EList [EAtom "type"; EAtom name; declared_kind; expression] ->
        let kind = (try Parser.kind declared_kind with Failure message -> fail path message) in
        let body = (try Parser.ty expression with Failure message -> fail path message)
          |> expand_type !type_definitions in
        add_type_definition { type_name = name; kind; body }
    | EList [EAtom "def"; EAtom name; declared_type; expression] ->
        let ty = (try Parser.ty declared_type with Failure message -> fail path message)
          |> expand_type !type_definitions in
        let value = (try Parser.term expression with Failure message -> fail path message)
          |> expand_term_types !type_definitions in
        add_definition { name; ty; value }
    | EList [EAtom "main"; expression] ->
        let term = (try Parser.term expression with Failure message -> fail path message)
          |> expand_term_types !type_definitions in
        let term = List.fold_left
            (fun term (name, value) -> Calculus.subst_term name value term)
            term !runtime_values in
        main := Some term;
        saw_main := true
    | _ -> fail path "expected import, type, def, or final main form"
  ) forms;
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
