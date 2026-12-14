open Syntax

let expect condition message = if not condition then failwith message

let () =
  let session = Surface_expansion.create_session () in
  let rewrites = ref 0 in
  ignore (Test_extension.register_choose ~on_rewrite:(fun expected_type ->
    incr rewrites;
    if expected_type = None then
      failwith "module extension did not receive its expected type") session);
  let loaded, _ = Module_system.load_file ~session
      "examples/modules/contextual-extension.fw" in
  expect (!rewrites = 1)
    "registered surface extension did not run in a module definition";
  let main_syntax = Option.get loaded.Module_system.main_syntax
    |> fun syntax -> List.fold_left (fun syntax definition ->
         Module_system.substitute_surface_term
           ~source_origins:loaded.Module_system.source_origins
           definition.Module_system.name definition.value syntax)
         syntax (Module_system.close_definitions
           ~origin_map:loaded.Module_system.source_origins
           loaded.Module_system.definitions) in
  let resolve_type = Module_system.expand_type loaded.Module_system.type_definitions in
  let main = Surface_expansion.compile_contextual session
      ~resolve_type "contextual-module-main" main_syntax in
  expect (!rewrites = 2)
    "the same registered surface extension did not run in module main";
  expect (Calculus.type_equal main.Surface_expansion.result_type Typed_exp.bool_ty)
    "module main with contextual extension has the wrong type";
  expect (Surface_expansion.execute_object_boolean ~fuel:1_000_000
      main.Surface_expansion.result_type
      (Option.get main.Surface_expansion.object_expansion) =
      Some (Typed_exp.bool_term false))
    "module main's object-language result disagrees with the expected branch";
  print_endline
    "Registered choose rewrite passed in a module definition and module main with alias-resolved annotations."
