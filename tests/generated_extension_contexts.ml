let expect condition message = if not condition then failwith message

type generated_context = {
  name : string;
  definition_source : string;
  main_source : string;
  expected : bool;
}

let apply_term_binder binder annotation body argument =
  "(app (lam (" ^ binder ^ " " ^ annotation ^ ") " ^ body ^ ") " ^ argument ^ ")"

let apply_type_binder type_name kind term_name fallback_name annotation body
    type_argument first_argument second_argument =
  "(app (app (tapp (tlam (" ^ type_name ^ " " ^ kind ^ ") (lam (" ^ term_name ^ " " ^
  annotation ^ ") (lam (" ^ fallback_name ^ " " ^ annotation ^ ") " ^ body ^ "))) " ^
  type_argument ^ ") " ^ first_argument ^ ") " ^ second_argument ^ ")"

let extension yes no = "(choose true " ^ yes ^ " " ^ no ^ ")"

let contexts = [
  {
    name = "nested-term-shadowing";
    definition_source =
      apply_term_binder "shadow" "Flag"
        (apply_term_binder "shadow" "Flag"
          (extension "shadow" "false") "false") "true";
    main_source = extension "selected" "false";
    expected = false;
  };
  {
    name = "type-binder-application-and-nested-extension";
    definition_source =
      apply_term_binder "argument" "Flag" (extension "argument" "false") "true";
    main_source =
      apply_type_binder "A" "*" "argument" "fallback" "A"
        (extension "argument" (extension "fallback" "fallback"))
        "Flag" "selected" "false";
    expected = true;
  };
  {
    name = "type-abstraction-and-term-application";
    definition_source = "(tapp (tlam (A *) " ^ extension "true" "false" ^ ") Flag)";
    main_source =
      apply_term_binder "outer" "Flag" (extension "outer" "false") "selected";
    expected = true;
  };
  {
    name = "unseen-prefer-no-under-term-and-type-binders";
    definition_source =
      "(app (tapp (tlam (A *) (lam (argument A) " ^
      "(app (lam (flag Flag) (prefer-no true flag false)) true))) Flag) false)";
    main_source =
      "(app (tapp (tlam (A *) (lam (argument A) " ^
      "(app (lam (flag Flag) (choose true (prefer-no false flag true) false)) " ^
      "false))) Flag) false)";
    expected = false;
  };
]

let module_source context =
  "(module\n" ^
  "  (import \"builtin:typed-exp\")\n" ^
  "  (type Flag * Bool)\n" ^
  "  (def selected Flag " ^ context.definition_source ^ ")\n" ^
  "  (main " ^ context.main_source ^ "))\n"

let with_temp_module context action =
  let path = Filename.temp_file "generated-extension-context-" ".fw" in
  let output = open_out_bin path in
  output_string output (module_source context);
  close_out output;
  Fun.protect (fun () -> action path) ~finally:(fun () -> Sys.remove path)

let () =
  let rewrite_count = ref 0 in
  let prefer_no_rewrite_count = ref 0 in
  List.iter (fun context ->
    with_temp_module context (fun path ->
      let session = Surface_expansion.create_session () in
      ignore (Test_extension.register_choose ~on_rewrite:(fun _ -> incr rewrite_count) session);
      Surface_expansion.register_surface_extension session "prefer-no"
        (fun ~fuel:_ ~label:_ ~expected_type:_ -> function
          | Syntax.EList [Syntax.EAtom "prefer-no"; condition; yes; no] ->
              incr prefer_no_rewrite_count;
              Some (Syntax.EList [Syntax.EAtom "choose"; condition; no; yes])
          | _ -> None);
      let loaded, _ = Module_system.load_file ~session path in
      expect (List.exists (fun definition -> definition.Module_system.name = "selected")
          loaded.Module_system.definitions)
        (context.name ^ ": generated definition was not loaded");
      let main_syntax = Option.get loaded.Module_system.main_syntax
        |> fun syntax -> List.fold_left (fun syntax definition ->
             Module_system.substitute_surface_term
               ~source_origins:loaded.Module_system.source_origins
               definition.Module_system.name definition.value syntax)
             syntax (Module_system.close_definitions
               ~origin_map:loaded.Module_system.source_origins
               loaded.Module_system.definitions) in
      let resolve_type = Module_system.expand_type loaded.Module_system.type_definitions in
      let main = Surface_expansion.compile_contextual session ~resolve_type
          (context.name ^ ":main") main_syntax in
      expect main.Surface_expansion.used_surface_extension
        (context.name ^ ": generated main bypassed the registered extension");
      expect (Calculus.type_equal main.Surface_expansion.result_type Typed_exp.bool_ty)
        (context.name ^ ": generated main has the wrong type");
      let result = Calculus.eval_with_fuel 100_000 main.Surface_expansion.core_program in
      expect (result = Typed_exp.bool_term context.expected)
        (context.name ^ ": independently specified observation disagrees with core result")))
    contexts;
  expect (!rewrite_count >= 7)
    "bounded context generator did not exercise extension calls in definitions and main";
  expect (!prefer_no_rewrite_count >= 2)
    "unseen prefer-no extension did not compose in its definition and main";
  Printf.printf "Generated extension contexts passed: %d modules, %d choose and %d unseen prefer-no rewrites across term/type binders and applications.\n"
    (List.length contexts) !rewrite_count !prefer_no_rewrite_count
