open Syntax

let compile_surface session ~fuel filename syntax =
  Surface_expansion.with_expansion_budget session fuel (fun () ->
    match Surface_expansion.try_expand session ~fuel filename syntax with
    | Some result -> result.Surface_expansion.core_program,
        result.Surface_expansion.result_type, Some result.Surface_expansion.form,
        Some result.Surface_expansion.object_expansion
    | None ->
        let result = Surface_expansion.compile_contextual session ~fuel filename syntax in
        result.Surface_expansion.core_program,
        result.Surface_expansion.result_type,
        (if result.Surface_expansion.used_surface_extension
         then Some result.Surface_expansion.form else None),
        (if result.Surface_expansion.used_surface_extension
         then result.Surface_expansion.object_expansion else None))

let run ?fuel ?expansion_fuel ?(weak_head = false) ?(trace_expansion = false)
    ?(legacy_forms_enabled = true) ~evaluate filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let located = Parser.parse_located input in
  let source_origins = Source_origin.create () in
  let syntax = Parser.erase_locations ~origin_map:source_origins ~source:filename located in
  let expansion_session = Surface_expansion.create_session
      ~source_origins ~legacy_forms_enabled () in
  let source_label span = Printf.sprintf "%s:%d:%d" filename
      span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column in
  let root_label = source_label located.Parser.span in
  let compile_at label syntax =
    let syntax = Parser.resolve_lexical_ids
        ?origin_map:expansion_session.Surface_expansion.source_origins syntax in
    try compile_surface expansion_session
        ~fuel:(Option.value expansion_fuel ~default:1_000_000) label syntax
    with
    | Calculus.Error message | Failure message -> failwith (label ^ ": " ^ message)
    | Calculus.Located_error (origin, message) ->
        failwith (Source_origin.string_of_origin origin ^ ": " ^ message)
    | Surface_expansion.Expansion_fuel_exhausted { phase; limit; consumed } ->
        failwith (Printf.sprintf "%s: %s fuel exhausted after %d/%d units"
          label phase consumed limit)
  in
  let t, ty, expansion_form, object_expansion =
    Surface_expansion.with_expansion_budget
      ~template_fuel:(Option.value expansion_fuel ~default:10_000)
      expansion_session
      (Option.value expansion_fuel ~default:1_000_000) (fun () -> match syntax with
    | EList (EAtom "module" :: _) ->
        let loaded, ty = Module_system.load_file ~session:expansion_session filename in
        expansion_session.Surface_expansion.source_origins <-
          Some loaded.Module_system.source_origins;
        List.iter (fun extension ->
          let reference = List.fold_left (fun expression definition ->
            Module_system.substitute_surface_term
              ~source_origins:loaded.Module_system.source_origins
              definition.Module_system.name
              definition.Module_system.value expression)
              extension.Module_system.object_syntax_reference
              loaded.Module_system.definitions in
          Surface_expansion.register_object_syntax expansion_session
            ~name:extension.Module_system.object_syntax_name
            ~arguments:extension.Module_system.object_syntax_arguments
            ~type_parameters:extension.Module_system.object_syntax_type_parameters
            ~operands:extension.Module_system.object_syntax_operands
            ~result_type:extension.Module_system.object_syntax_result_type
            ~handler:extension.Module_system.object_syntax_handler
            ~reference
            ~expand_type:(Module_system.expand_type loaded.Module_system.type_definitions)
            ~expand_types:(Module_system.expand_surface_term_types
              loaded.Module_system.type_definitions)
        ) loaded.Module_system.object_syntax_definitions;
        (match loaded.Module_system.main, ty, loaded.Module_system.main_syntax with
         | _, _, Some main_syntax ->
             let label = match loaded.Module_system.main_origin with
               | Some (path, span) -> Printf.sprintf "%s:%d:%d" path
                   span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column
               | None -> filename
             in
             let result = Surface_expansion.compile_contextual expansion_session
                 ~fuel:(Option.value expansion_fuel ~default:1_000_000)
                 ~resolve_type:(Module_system.expand_type loaded.Module_system.type_definitions)
                 label main_syntax in
             result.Surface_expansion.core_program,
             result.Surface_expansion.result_type,
             (if result.Surface_expansion.used_surface_extension
              then Some result.Surface_expansion.form else None),
             (if result.Surface_expansion.used_surface_extension
              then result.Surface_expansion.object_expansion else None)
         | Some main, Some ty, None -> main, ty, None, None
         | _ -> failwith "module has no compilable main expression")
    | _ ->
      compile_at root_label syntax)
  in
  let ty = Calculus.normalize ty in
  Printf.printf "%s : %s\n" (string_of_term t) (string_of_ty ty);
  if trace_expansion then
    Option.iter (fun form ->
      Printf.printf "Fωμi %s expander: verified typed Exp result against host lowering\n" form)
      expansion_form;
  let object_boolean_result = match object_expansion with
    | Some expansion when evaluate ->
        Surface_expansion.execute_object_boolean
          ~fuel:(Option.value expansion_fuel ~default:1_000_000) ty expansion
    | _ -> None
  in
  if trace_expansion && object_boolean_result <> None then
    Printf.printf "Fωμi object evaluator: decoded Boolean result\n";
  if evaluate then
    let value = match object_boolean_result with
      | Some result -> result
      | None -> match weak_head, fuel with
        | true, Some budget -> Calculus.eval_weak_head_with_fuel budget t
        | true, None -> Calculus.eval_weak_head t
        | false, Some budget -> Calculus.eval_with_fuel budget t
        | false, None -> Calculus.eval t
    in Printf.printf "=> %s\n" (string_of_term value)

let run_is_abs filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let t = Parser.term (Parser.parse input) in
  ignore (Calculus.type_of [] [] t);
  Printf.printf "%b\n" (Metaprogram.is_abstraction t)

let run_quote_roundtrip filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let t = Parser.term (Parser.parse input) in
  let rebuilt = Quotation.round_trip t in
  Printf.printf "%s : %s\n" (string_of_term rebuilt)
    (string_of_ty (Calculus.normalize (Calculus.type_of [] [] rebuilt)))

let () =
  try match Array.to_list Sys.argv with
    | [_; filename] -> run ~evaluate:true filename
    | [_; "--weak-head"; filename] ->
        run ~weak_head:true ~evaluate:true filename
    | [_; "--weak-head"; "--fuel"; amount; filename] ->
        let fuel = int_of_string amount in
        if fuel < 0 then failwith "evaluation fuel must be nonnegative";
        run ~fuel ~weak_head:true ~evaluate:true filename
    | [_; "--fuel"; amount; "--weak-head"; filename] ->
        let fuel = int_of_string amount in
        if fuel < 0 then failwith "evaluation fuel must be nonnegative";
        run ~fuel ~weak_head:true ~evaluate:true filename
    | [_; "--fuel"; amount; filename] ->
        let fuel = int_of_string amount in
        if fuel < 0 then failwith "evaluation fuel must be nonnegative";
        run ~fuel ~evaluate:true filename
    | [_; "--expansion-fuel"; amount; filename] ->
        let expansion_fuel = int_of_string amount in
        if expansion_fuel < 0 then failwith "expansion fuel must be nonnegative";
        run ~expansion_fuel ~evaluate:true filename
    | [_; "--expansion-fuel"; amount; "--check"; filename] ->
        let expansion_fuel = int_of_string amount in
        if expansion_fuel < 0 then failwith "expansion fuel must be nonnegative";
        run ~expansion_fuel ~evaluate:false filename
    | [_; "--expansion-fuel"; amount; "--trace-expansion"; filename] ->
        let expansion_fuel = int_of_string amount in
        if expansion_fuel < 0 then failwith "expansion fuel must be nonnegative";
        run ~expansion_fuel ~trace_expansion:true ~evaluate:true filename
    | [_; "--expansion-fuel"; amount; "--trace-expansion"; "--check"; filename] ->
        let expansion_fuel = int_of_string amount in
        if expansion_fuel < 0 then failwith "expansion fuel must be nonnegative";
        run ~expansion_fuel ~trace_expansion:true ~evaluate:false filename
    | [_; "--check"; filename] -> run ~evaluate:false filename
    | [_; "--trace-expansion"; filename] ->
        run ~trace_expansion:true ~evaluate:true filename
    | [_; "--trace-expansion"; "--check"; filename] ->
        run ~trace_expansion:true ~evaluate:false filename
    | [_; "--no-legacy-forms"; filename] ->
        run ~legacy_forms_enabled:false ~evaluate:true filename
    | [_; "--no-legacy-forms"; "--trace-expansion"; filename] ->
        run ~legacy_forms_enabled:false ~trace_expansion:true ~evaluate:true filename
    | [_; "--no-legacy-forms"; "--check"; filename] ->
        run ~legacy_forms_enabled:false ~evaluate:false filename
    | [_; "--no-legacy-forms"; "--trace-expansion"; "--check"; filename] ->
        run ~legacy_forms_enabled:false ~trace_expansion:true ~evaluate:false filename
    | [_; "--is-abstraction"; filename] -> run_is_abs filename
    | [_; "--quote-roundtrip"; filename] -> run_quote_roundtrip filename
    | _ -> Printf.printf "typed calculus bootstrap (Fωμi core)\nusage: %s [--check|--trace-expansion|--no-legacy-forms [--trace-expansion] [--check]|--is-abstraction|--quote-roundtrip|--fuel STEPS|--expansion-fuel STEPS|--weak-head [--fuel STEPS]] FILE\n" Sys.argv.(0)
  with
  | Parser.Parse_error message -> prerr_endline ("error: " ^ message); exit 1
  | Module_system.Module_error message -> prerr_endline ("error: " ^ message); exit 1
  | Calculus.Evaluation_fuel_exhausted ->
      prerr_endline "error: evaluation fuel exhausted"; exit 1
  | Surface_expansion.Expansion_fuel_exhausted { phase; limit; consumed } ->
      prerr_endline (Printf.sprintf
        "error: %s fuel exhausted after %d/%d units" phase consumed limit);
      exit 1
  | Calculus.Error message | Failure message -> prerr_endline ("error: " ^ message); exit 1
