open Syntax

type definition = { name : string; ty : ty; value : term }
type loaded = { definitions : definition list; main : term option }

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
  let context = ref [] in
  let runtime_values = ref [] in
  let main = ref None in
  let saw_main = ref false in
  let add_definition definition =
    if List.exists (fun existing -> existing.name = definition.name) !definitions then
      fail path ("duplicate declaration " ^ definition.name);
    (try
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
        List.iter add_definition imported.definitions
    | EList [EAtom "def"; EAtom name; declared_type; expression] ->
        let ty = (try Parser.ty declared_type with Failure message -> fail path message) in
        let value = (try Parser.term expression with Failure message -> fail path message) in
        add_definition { name; ty; value }
    | EList [EAtom "main"; expression] ->
        let term = (try Parser.term expression with Failure message -> fail path message) in
        let term = List.fold_left
            (fun term (name, value) -> Calculus.subst_term name value term)
            term !runtime_values in
        main := Some term;
        saw_main := true
    | _ -> fail path "expected import, def, or final main form"
  ) forms;
  { definitions = !definitions; main = !main }

let load_file path =
  let loaded = load_internal [] path in
  match loaded.main with
  | None -> fail path "module has no main expression"
  | Some main ->
      (try
         let ty = Calculus.type_of [] [] main in
         loaded, ty
       with Calculus.Error message -> fail path ("main: " ^ message))
