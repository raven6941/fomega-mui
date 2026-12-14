open Syntax

exception Usage_error of string
exception Help_requested

let json_output = ref false

let json_string value =
  let buffer = Buffer.create (String.length value + 2) in
  Buffer.add_char buffer '"';
  String.iter (function
    | '"' -> Buffer.add_string buffer "\\\""
    | '\\' -> Buffer.add_string buffer "\\\\"
    | '\n' -> Buffer.add_string buffer "\\n"
    | '\r' -> Buffer.add_string buffer "\\r"
    | '\t' -> Buffer.add_string buffer "\\t"
    | c when Char.code c < 0x20 ->
        Buffer.add_string buffer (Printf.sprintf "\\u%04x" (Char.code c))
    | c -> Buffer.add_char buffer c
  ) value;
  Buffer.add_char buffer '"';
  Buffer.contents buffer

let json_object fields =
  "{" ^ String.concat "," (List.map (fun (key, value) ->
    json_string key ^ ":" ^ value) fields) ^ "}"

let resource_usage_json session =
  let fields = Surface_expansion.compilation_usage_snapshot session in
  json_object (List.map (fun (name, count) -> name, string_of_int count) fields)

let emit_stdout session ~source text =
  Surface_expansion.check_output_bytes session ~source (String.length text);
  print_string text

let emit_error ?(code = "E_ERROR") message =
  if !json_output then
    prerr_endline (json_object ["status", json_string "error";
      "code", json_string code; "message", json_string message])
  else prerr_endline ("error: " ^ message)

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

type native_output = Emit_c of string | Build_executable of string

let run ?fuel ?expansion_fuel ?(weak_head = false) ?(trace_expansion = false)
    ?source_byte_limit ?parser_node_limit ?parser_depth_limit ?module_visit_limit ?lexical_resolution_limit ?expansion_created_node_limit ?substitution_limit
    ?generated_node_limit ?output_byte_limit
    ?checker_work_limit ?normalization_work_limit
    ?(legacy_forms_enabled = true) ?(emit_core = false) ?native_output
    ~evaluate filename =
  let source_origins = Source_origin.create () in
  let runtime_symbols = ref [] in
  let expansion_session = Surface_expansion.create_session
      ~resource_source:filename ?source_byte_limit ?module_visit_limit ?substitution_limit
      ?parser_node_limit
      ?parser_depth_limit
      ?lexical_resolution_limit
      ?expansion_created_node_limit
      ?generated_node_limit ?output_byte_limit
      ?checker_work_limit ?normalization_work_limit
      ~source_origins ~legacy_forms_enabled () in
  let input = Surface_expansion.read_source_file expansion_session filename in
  let located = Parser.parse_located
      ~charge_node:(fun () -> Surface_expansion.charge_parser_node expansion_session ~source:filename)
      ~check_depth:(fun depth -> Surface_expansion.check_parser_depth expansion_session ~source:filename depth)
      input in
  let syntax = Parser.erase_locations ~origin_map:source_origins ~source:filename
      ~charge_node:(fun () -> Surface_expansion.charge_parser_node expansion_session ~source:filename)
      located in
  let source_label span = Printf.sprintf "%s:%d:%d" filename
      span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column in
  let root_label = source_label located.Parser.span in
  let compile_at label syntax =
    let syntax = Parser.resolve_lexical_ids
        ?origin_map:expansion_session.Surface_expansion.source_origins
        ~charge_node:(fun () -> Surface_expansion.charge_lexical_resolution_node
          expansion_session ~source:filename) syntax in
    try compile_surface expansion_session
        ~fuel:(Option.value expansion_fuel ~default:1_000_000) label syntax
    with
    | Calculus.Error message -> raise (Calculus.Error (label ^ ": " ^ message))
    | Failure message -> failwith (label ^ ": " ^ message)
    | Calculus.Located_error (origin, message) ->
        raise (Calculus.Error (Source_origin.string_of_origin origin ^ ": " ^ message))
    | Surface_expansion.Expansion_fuel_exhausted { phase; limit; consumed } ->
        if !json_output then
          raise (Surface_expansion.Expansion_fuel_exhausted { phase; limit; consumed })
        else failwith (Printf.sprintf "%s: %s fuel exhausted after %d/%d units"
          label phase consumed limit)
  in
  let bind_module_main loaded ty term =
    let term = Module_system.bind_definitions loaded.Module_system.definitions term in
    let runtime_context = List.map (fun symbol ->
      symbol.Module_system.runtime_name, symbol.runtime_type)
        loaded.Module_system.runtime_symbols in
    Calculus.check ~meter:(Surface_expansion.calculus_meter expansion_session)
      ~origin_map:loaded.Module_system.source_origins [] runtime_context term ty;
    term
  in
  let rec needs_contextual_main = function
    | EList (EAtom ("let" | "if" | "when") :: _) -> true
    | EList forms -> List.exists needs_contextual_main forms
    | _ -> false
  in
  let t, ty, expansion_form, object_expansion =
    Surface_expansion.with_expansion_budget
      ~template_fuel:(Option.value expansion_fuel ~default:10_000)
      expansion_session
      (Option.value expansion_fuel ~default:1_000_000) (fun () -> match syntax with
    | EList (EAtom "module" :: _) ->
        let loaded, ty = Module_system.load_file ~session:expansion_session filename in
        runtime_symbols := loaded.Module_system.runtime_symbols;
        expansion_session.Surface_expansion.source_origins <-
          Some loaded.Module_system.source_origins;
        List.iter (fun extension ->
          let reference = Option.map (fun reference -> List.fold_left (fun expression definition ->
            Module_system.substitute_surface_term
              ~source_origins:loaded.Module_system.source_origins
              ~session:expansion_session
              ~source:extension.Module_system.object_syntax_source_path
              definition.Module_system.name
              definition.Module_system.value expression)
              reference (Module_system.close_definitions
                ~origin_map:loaded.Module_system.source_origins
                loaded.Module_system.definitions))
              extension.Module_system.object_syntax_reference in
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
         | Some main, Some ty, Some _ when loaded.Module_system.runtime_symbols <> [] ->
             bind_module_main loaded ty main, ty, None, None
         | Some main, Some ty, Some main_syntax
           when not (needs_contextual_main main_syntax ||
             Surface_expansion.contains_surface_extension expansion_session main_syntax) ->
             bind_module_main loaded ty main, ty, None, None
         | _, _, Some main_syntax ->
             let label = match loaded.Module_system.main_origin with
               | Some (path, span) -> Printf.sprintf "%s:%d:%d" path
                   span.Parser.start_pos.Parser.line span.Parser.start_pos.Parser.column
               | None -> filename
             in
             let main_syntax = List.fold_left (fun expression definition ->
               Module_system.substitute_surface_term
                 ~source_origins:loaded.Module_system.source_origins
                 ~session:expansion_session ~source:filename
                 definition.Module_system.name definition.value expression)
                 main_syntax
                 (Module_system.close_definitions
                   ~origin_map:loaded.Module_system.source_origins
                   loaded.Module_system.definitions) in
             let result = Surface_expansion.compile_contextual expansion_session
                 ~fuel:(Option.value expansion_fuel ~default:1_000_000)
                 ~term_context:(List.map (fun symbol ->
                   symbol.Module_system.runtime_name, symbol.runtime_type)
                   loaded.Module_system.runtime_symbols)
                 ~resolve_type:(Module_system.expand_type loaded.Module_system.type_definitions)
                 label main_syntax in
             bind_module_main loaded result.Surface_expansion.result_type
               result.Surface_expansion.core_program,
             result.Surface_expansion.result_type,
             (if result.Surface_expansion.used_surface_extension
              then Some result.Surface_expansion.form else None),
             (if result.Surface_expansion.used_surface_extension
              then result.Surface_expansion.object_expansion else None)
         | Some main, Some ty, None ->
             bind_module_main loaded ty main, ty, None, None
         | _ -> failwith "module has no compilable main expression")
    | _ ->
      compile_at root_label syntax)
  in
  let ty = Calculus.normalize ~meter:(Surface_expansion.calculus_meter expansion_session) ty in
  let generated_authoritative = expansion_session.Surface_expansion.generated_authoritative in
  if emit_core && generated_authoritative then
    failwith "--emit-core is unavailable when the checked artifact is a typed Exp rather than a host core AST";
  if emit_core && !runtime_symbols <> [] then
    failwith "--emit-core cannot emit an open core term with runtime primitives";
  let reportable_program = if generated_authoritative then
      Option.value object_expansion ~default:t else t in
  Surface_expansion.charge_generated_core_size expansion_session
    ~source:filename reportable_program ty;
  let program_text = if generated_authoritative then
      (match object_expansion with
       | Some expansion -> string_of_term expansion
       | None -> failwith "generated-only compilation lost its typed Exp artifact")
    else string_of_term t in
  let type_text = string_of_ty ty in
  let native_c = match native_output with
    | None -> None
    | Some _ ->
        if generated_authoritative then
          failwith "native compilation of generated-only typed Exp artifacts is not supported yet";
        let entrypoint = if Calculus.type_equal ty Native_c.boolean_type then
            Native_c.Boolean
          else if Calculus.type_equal ty Native_c.io_unit_type then Native_c.IO_unit
          else failwith "native entrypoint must return Church Bool or IO Unit" in
        Some (Native_c.emit_c
          ~fuel:(Int64.of_int (Option.value fuel ~default:1_000_000))
          ~runtime_symbols:(List.map (fun symbol ->
            symbol.Module_system.runtime_name, symbol.runtime_symbol)
            !runtime_symbols)
          ~runtime_literals:(List.filter_map (fun symbol ->
            Option.map (fun literal -> symbol.Module_system.runtime_name, literal)
              symbol.Module_system.runtime_literal) !runtime_symbols)
          ~entrypoint t)
  in
  if evaluate && !runtime_symbols <> [] then
    failwith "runtime primitives require native execution; --run has no runtime ABI";
  let object_boolean_result = match object_expansion with
    | Some expansion when evaluate ->
        Surface_expansion.execute_object_boolean
          ~session:expansion_session
          ~fuel:(Option.value fuel ~default:1_000_000) ty expansion
    | _ -> None
  in
  let object_exp_result = match object_expansion with
    | Some expansion when evaluate && generated_authoritative && object_boolean_result = None ->
        Some (Surface_expansion.execute_object_expansion
          ~session:expansion_session
          ~fuel:(Option.value fuel ~default:1_000_000) ty expansion)
    | _ -> None
  in
  let result = if evaluate then
    let value = match object_boolean_result, object_exp_result with
      | Some result, _ -> result
      | None, Some object_result -> object_result
      | None, None -> (match weak_head, fuel with
        | true, Some budget -> Calculus.eval_weak_head_with_fuel
            ~meter:(Surface_expansion.calculus_meter expansion_session) budget t
        | true, None -> Calculus.eval_weak_head
            ~meter:(Surface_expansion.calculus_meter expansion_session) t
        | false, Some budget -> Calculus.eval_with_fuel
            ~meter:(Surface_expansion.calculus_meter expansion_session) budget t
        | false, None -> Calculus.eval
            ~meter:(Surface_expansion.calculus_meter expansion_session) t)
    in Some (string_of_term value)
  else None in
  if Option.is_some native_output then (
    let c_source = Option.get native_c in
    Surface_expansion.check_output_bytes expansion_session ~source:filename
      (String.length c_source);
    (match native_output with
     | Some (Emit_c output_path) ->
         let channel = open_out_bin output_path in
         Fun.protect ~finally:(fun () -> close_out_noerr channel) (fun () ->
           output_string channel c_source)
     | Some (Build_executable executable_path) ->
         let c_path = Filename.temp_file "fomega-mui-" ".c" in
         Fun.protect ~finally:(fun () -> try Sys.remove c_path with _ -> ()) (fun () ->
           let channel = open_out_bin c_path in
           Fun.protect ~finally:(fun () -> close_out_noerr channel) (fun () ->
             output_string channel c_source);
           let compiler = Option.value (Sys.getenv_opt "CC") ~default:"cc" in
           if String.contains compiler ' ' || String.contains compiler '\t' then
             failwith "CC must name a single C compiler executable";
           let command = Printf.sprintf "%s -std=c11 -O2 -o %s %s"
             (Filename.quote compiler) (Filename.quote executable_path)
             (Filename.quote c_path) in
           if Sys.command command <> 0 then
             failwith "host C compiler failed while building the native executable";
           if not (Sys.file_exists executable_path) then
             failwith "host C compiler reported success but produced no executable")
     | None -> assert false);
    let output_path = match native_output with
      | Some (Emit_c path | Build_executable path) -> path
      | None -> assert false in
    if !json_output then
      emit_stdout expansion_session ~source:filename
        ((json_object ["status", json_string "ok";
          "mode", json_string (match native_output with
            | Some (Emit_c _) -> "emit-c" | _ -> "build-exe");
          "file", json_string filename; "type", json_string type_text;
          "artifact", json_string output_path;
          "resources", resource_usage_json expansion_session]) ^ "\n")
    else Printf.printf "%s : %s\n%s %s\n" program_text type_text
      (match native_output with
       | Some (Emit_c _) -> "emitted C to"
       | _ -> "built native executable at") output_path
  ) else if emit_core then (
    if trace_expansion then
      Option.iter (fun form ->
        Printf.eprintf "Fωμi %s expander: checked core emitted\n" form)
        expansion_form;
    let core_text = string_of_core_term t in
    if !json_output then
      emit_stdout expansion_session ~source:filename ((json_object ["status", json_string "ok";
        "mode", json_string "emit-core"; "file", json_string filename;
        "type", json_string type_text; "core", json_string core_text;
        "resources", resource_usage_json expansion_session]) ^ "\n")
    else emit_stdout expansion_session ~source:filename (core_text ^ "\n")
  ) else if !json_output then
    emit_stdout expansion_session ~source:filename ((json_object (["status", json_string "ok";
      "mode", json_string (if evaluate then "run" else "check");
      "file", json_string filename;
      "type", json_string type_text;
      "program", json_string program_text;
      "resources", resource_usage_json expansion_session] @
      (match result with None -> [] | Some value -> ["result", json_string value]) @
      (if generated_authoritative then ["artifact", json_string "typed-exp"] else []) @
      (match expansion_form with None -> [] | Some form ->
        ["expansion_form", json_string form]))) ^ "\n")
  else (
    let lines = [program_text ^ " : " ^ type_text] @
      (if trace_expansion then
         Option.fold ~none:[] ~some:(fun form ->
           [Printf.sprintf (if generated_authoritative
             then "Fωμi %s expander: executing its checked typed Exp artifact"
             else "Fωμi %s expander: verified typed Exp result against host lowering") form])
           expansion_form @
         (if object_boolean_result <> None then
            ["Fωμi object evaluator: decoded Boolean result"]
          else if object_exp_result <> None then
            ["Fωμi object evaluator: returned a typed Exp weak-head observation"]
          else [])
       else []) @
      (if generated_authoritative && object_exp_result <> None then
         ["Fωμi object weak-head Exp result: " ^ Option.get result]
       else match result with None -> [] | Some value -> ["=> " ^ value]) in
    emit_stdout expansion_session ~source:filename (String.concat "\n" lines ^ "\n")
  )

let run_is_abs filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let t = Parser.term (Parser.parse input) in
  ignore (Calculus.type_of [] [] t);
  let result = Metaprogram.is_abstraction t in
  if !json_output then
    print_endline (json_object ["status", json_string "ok";
      "mode", json_string "is-abstraction"; "file", json_string filename;
      "result", string_of_bool result])
  else Printf.printf "%b\n" result

let run_quote_roundtrip filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let t = Parser.term (Parser.parse input) in
  let rebuilt = Quotation.round_trip t in
  let type_text = string_of_ty (Calculus.normalize
      (Calculus.type_of [] [] rebuilt)) in
  if !json_output then
    print_endline (json_object ["status", json_string "ok";
      "mode", json_string "quote-roundtrip"; "file", json_string filename;
      "type", json_string type_text; "program", json_string (string_of_term rebuilt)])
  else Printf.printf "%s : %s\n" (string_of_term rebuilt) type_text

type command = Run | Check | Emit_core | Emit_c of string | Build_exe of string
  | Is_abstraction | Quote_roundtrip

type cli_options = {
  command : command;
  filename : string;
  fuel : int option;
  expansion_fuel : int option;
  source_byte_limit : int option;
  parser_node_limit : int option;
  parser_depth_limit : int option;
  lexical_resolution_limit : int option;
  expansion_created_node_limit : int option;
  module_visit_limit : int option;
  substitution_limit : int option;
  generated_node_limit : int option;
  output_byte_limit : int option;
  checker_work_limit : int option;
  normalization_work_limit : int option;
  weak_head : bool;
  trace_expansion : bool;
  legacy_forms_enabled : bool;
}

let usage () =
  Printf.sprintf
    "typed calculus bootstrap (Fωμi core)\nusage: %s [--run|--check|--emit-core|--emit-c PATH|--exe PATH] [--trace-expansion] [--no-legacy-forms] [--fuel STEPS] [--expansion-fuel STEPS] [--source-bytes N] [--parser-nodes N] [--parser-depth N] [--lexical-resolution-nodes N] [--expansion-created-nodes N] [--module-visits N] [--substitution-fuel N] [--generated-nodes N] [--output-bytes N] [--checker-fuel N] [--normalization-fuel N] [--weak-head] [--json] FILE\n       %s [--json] [--is-abstraction|--quote-roundtrip] FILE\nNative mode accepts Church Bool or IO Unit; --exe builds with CC (default: cc).\n"
    Sys.argv.(0) Sys.argv.(0)

let parse_nonnegative flag value =
  let parsed = try int_of_string value with _ ->
    raise (Usage_error (flag ^ " expects a nonnegative integer")) in
  if parsed < 0 then raise (Usage_error (flag ^ " expects a nonnegative integer"));
  parsed

let parse_cli arguments =
  let command = ref Run and command_was_set = ref false in
  let filename = ref None and fuel = ref None and expansion_fuel = ref None in
  let source_byte_limit = ref None and parser_node_limit = ref None in
  let parser_depth_limit = ref None in
  let lexical_resolution_limit = ref None in
  let expansion_created_node_limit = ref None in
  let module_visit_limit = ref None in
  let substitution_limit = ref None in
  let generated_node_limit = ref None and output_byte_limit = ref None in
  let checker_work_limit = ref None and normalization_work_limit = ref None in
  let weak_head = ref false and trace_expansion = ref false in
  let legacy_forms_enabled = ref true and special_mode = ref false in
  let set_command next =
    if !command_was_set then raise (Usage_error "choose only one command mode");
    command := next;
    command_was_set := true
  in
  let rec loop = function
    | [] -> ()
    | "--json" :: rest -> json_output := true; loop rest
    | "--run" :: rest -> set_command Run; loop rest
    | "--check" :: rest -> set_command Check; loop rest
    | "--emit-core" :: rest -> set_command Emit_core; loop rest
    | "--emit-c" :: path :: rest -> set_command (Emit_c path); loop rest
    | "--emit-c" :: [] -> raise (Usage_error "--emit-c requires a PATH")
    | "--exe" :: path :: rest -> set_command (Build_exe path); loop rest
    | "--exe" :: [] -> raise (Usage_error "--exe requires a PATH")
    | "--is-abstraction" :: rest -> set_command Is_abstraction; special_mode := true; loop rest
    | "--quote-roundtrip" :: rest -> set_command Quote_roundtrip; special_mode := true; loop rest
    | "--weak-head" :: rest ->
        if !weak_head then raise (Usage_error "duplicate --weak-head");
        weak_head := true; loop rest
    | "--trace-expansion" :: rest ->
        if !trace_expansion then raise (Usage_error "duplicate --trace-expansion");
        trace_expansion := true; loop rest
    | "--no-legacy-forms" :: rest ->
        if not !legacy_forms_enabled then raise (Usage_error "duplicate --no-legacy-forms");
        legacy_forms_enabled := false; loop rest
    | "--fuel" :: amount :: rest ->
        if !fuel <> None then raise (Usage_error "duplicate --fuel");
        fuel := Some (parse_nonnegative "--fuel" amount); loop rest
    | "--fuel" :: [] -> raise (Usage_error "--fuel requires STEPS")
    | "--expansion-fuel" :: amount :: rest ->
        if !expansion_fuel <> None then raise (Usage_error "duplicate --expansion-fuel");
        expansion_fuel := Some (parse_nonnegative "--expansion-fuel" amount); loop rest
    | "--expansion-fuel" :: [] -> raise (Usage_error "--expansion-fuel requires STEPS")
    | "--source-bytes" :: amount :: rest ->
        if !source_byte_limit <> None then raise (Usage_error "duplicate --source-bytes");
        source_byte_limit := Some (parse_nonnegative "--source-bytes" amount); loop rest
    | "--source-bytes" :: [] -> raise (Usage_error "--source-bytes requires N")
    | "--parser-nodes" :: amount :: rest ->
        if !parser_node_limit <> None then raise (Usage_error "duplicate --parser-nodes");
        parser_node_limit := Some (parse_nonnegative "--parser-nodes" amount); loop rest
    | "--parser-nodes" :: [] -> raise (Usage_error "--parser-nodes requires N")
    | "--parser-depth" :: amount :: rest ->
        if !parser_depth_limit <> None then raise (Usage_error "duplicate --parser-depth");
        parser_depth_limit := Some (parse_nonnegative "--parser-depth" amount); loop rest
    | "--parser-depth" :: [] -> raise (Usage_error "--parser-depth requires N")
    | "--lexical-resolution-nodes" :: amount :: rest ->
        if !lexical_resolution_limit <> None then raise (Usage_error "duplicate --lexical-resolution-nodes");
        lexical_resolution_limit := Some (parse_nonnegative "--lexical-resolution-nodes" amount); loop rest
    | "--lexical-resolution-nodes" :: [] -> raise (Usage_error "--lexical-resolution-nodes requires N")
    | "--expansion-created-nodes" :: amount :: rest ->
        if !expansion_created_node_limit <> None then raise (Usage_error "duplicate --expansion-created-nodes");
        expansion_created_node_limit := Some (parse_nonnegative "--expansion-created-nodes" amount); loop rest
    | "--expansion-created-nodes" :: [] -> raise (Usage_error "--expansion-created-nodes requires N")
    | "--module-visits" :: amount :: rest ->
        if !module_visit_limit <> None then raise (Usage_error "duplicate --module-visits");
        module_visit_limit := Some (parse_nonnegative "--module-visits" amount); loop rest
    | "--module-visits" :: [] -> raise (Usage_error "--module-visits requires N")
    | "--substitution-fuel" :: amount :: rest ->
        if !substitution_limit <> None then raise (Usage_error "duplicate --substitution-fuel");
        substitution_limit := Some (parse_nonnegative "--substitution-fuel" amount); loop rest
    | "--substitution-fuel" :: [] -> raise (Usage_error "--substitution-fuel requires N")
    | "--generated-nodes" :: amount :: rest ->
        if !generated_node_limit <> None then raise (Usage_error "duplicate --generated-nodes");
        generated_node_limit := Some (parse_nonnegative "--generated-nodes" amount); loop rest
    | "--generated-nodes" :: [] -> raise (Usage_error "--generated-nodes requires N")
    | "--output-bytes" :: amount :: rest ->
        if !output_byte_limit <> None then raise (Usage_error "duplicate --output-bytes");
        output_byte_limit := Some (parse_nonnegative "--output-bytes" amount); loop rest
    | "--output-bytes" :: [] -> raise (Usage_error "--output-bytes requires N")
    | "--checker-fuel" :: amount :: rest ->
        if !checker_work_limit <> None then raise (Usage_error "duplicate --checker-fuel");
        checker_work_limit := Some (parse_nonnegative "--checker-fuel" amount); loop rest
    | "--checker-fuel" :: [] -> raise (Usage_error "--checker-fuel requires N")
    | "--normalization-fuel" :: amount :: rest ->
        if !normalization_work_limit <> None then raise (Usage_error "duplicate --normalization-fuel");
        normalization_work_limit := Some (parse_nonnegative "--normalization-fuel" amount); loop rest
    | "--normalization-fuel" :: [] -> raise (Usage_error "--normalization-fuel requires N")
    | "--help" :: _ -> raise Help_requested
    | argument :: rest when String.length argument > 0 && argument.[0] = '-' ->
        raise (Usage_error ("unknown option " ^ argument))
    | path :: rest ->
        (match !filename with
         | Some _ -> raise (Usage_error "provide exactly one input file")
         | None -> filename := Some path; loop rest)
  in
  loop arguments;
  let filename = match !filename with
    | Some path -> path
    | None -> raise (Usage_error "missing input file") in
  if !special_mode && (!weak_head || !trace_expansion || !fuel <> None ||
      !expansion_fuel <> None || !source_byte_limit <> None || !parser_node_limit <> None ||
      !parser_depth_limit <> None ||
      !lexical_resolution_limit <> None ||
      !expansion_created_node_limit <> None ||
      !module_visit_limit <> None || !substitution_limit <> None ||
      !generated_node_limit <> None || !output_byte_limit <> None ||
      !checker_work_limit <> None || !normalization_work_limit <> None ||
      not !legacy_forms_enabled ||
      (!command <> Is_abstraction && !command <> Quote_roundtrip)) then
    raise (Usage_error "special commands cannot be combined with compilation options");
  if !command <> Run && !weak_head then
    raise (Usage_error "--weak-head applies only to run mode");
  if List.mem !command [Check; Emit_core] && !fuel <> None then
    raise (Usage_error "--fuel applies only to run or native mode");
  { command = !command; filename; fuel = !fuel; expansion_fuel = !expansion_fuel;
    source_byte_limit = !source_byte_limit; parser_node_limit = !parser_node_limit;
    parser_depth_limit = !parser_depth_limit;
    lexical_resolution_limit = !lexical_resolution_limit;
    expansion_created_node_limit = !expansion_created_node_limit;
    module_visit_limit = !module_visit_limit;
    substitution_limit = !substitution_limit;
    generated_node_limit = !generated_node_limit; output_byte_limit = !output_byte_limit;
    checker_work_limit = !checker_work_limit;
    normalization_work_limit = !normalization_work_limit;
    weak_head = !weak_head; trace_expansion = !trace_expansion;
    legacy_forms_enabled = !legacy_forms_enabled }

let () =
  try
    let options = parse_cli (List.tl (Array.to_list Sys.argv)) in
    (match options.command with
     | Is_abstraction -> run_is_abs options.filename
     | Quote_roundtrip -> run_quote_roundtrip options.filename
     | Check -> run ?fuel:options.fuel ?expansion_fuel:options.expansion_fuel
         ?source_byte_limit:options.source_byte_limit
         ?parser_node_limit:options.parser_node_limit
         ?parser_depth_limit:options.parser_depth_limit
         ?lexical_resolution_limit:options.lexical_resolution_limit
         ?expansion_created_node_limit:options.expansion_created_node_limit
         ?module_visit_limit:options.module_visit_limit
         ?substitution_limit:options.substitution_limit
         ?generated_node_limit:options.generated_node_limit
         ?output_byte_limit:options.output_byte_limit
         ?checker_work_limit:options.checker_work_limit
         ?normalization_work_limit:options.normalization_work_limit
         ~weak_head:options.weak_head ~trace_expansion:options.trace_expansion
         ~legacy_forms_enabled:options.legacy_forms_enabled ~evaluate:false options.filename
     | Emit_core -> run ?expansion_fuel:options.expansion_fuel
         ?source_byte_limit:options.source_byte_limit
         ?parser_node_limit:options.parser_node_limit
         ?parser_depth_limit:options.parser_depth_limit
         ?lexical_resolution_limit:options.lexical_resolution_limit
         ?expansion_created_node_limit:options.expansion_created_node_limit
         ?module_visit_limit:options.module_visit_limit
         ?substitution_limit:options.substitution_limit
         ?generated_node_limit:options.generated_node_limit
         ?output_byte_limit:options.output_byte_limit
         ?checker_work_limit:options.checker_work_limit
         ?normalization_work_limit:options.normalization_work_limit
         ~trace_expansion:options.trace_expansion
         ~legacy_forms_enabled:options.legacy_forms_enabled ~emit_core:true
         ~evaluate:false options.filename
     | Emit_c output_path -> run ?fuel:options.fuel
         ?expansion_fuel:options.expansion_fuel
         ?source_byte_limit:options.source_byte_limit
         ?parser_node_limit:options.parser_node_limit
         ?parser_depth_limit:options.parser_depth_limit
         ?lexical_resolution_limit:options.lexical_resolution_limit
         ?expansion_created_node_limit:options.expansion_created_node_limit
         ?module_visit_limit:options.module_visit_limit
         ?substitution_limit:options.substitution_limit
         ?generated_node_limit:options.generated_node_limit
         ?output_byte_limit:options.output_byte_limit
         ?checker_work_limit:options.checker_work_limit
         ?normalization_work_limit:options.normalization_work_limit
         ~trace_expansion:options.trace_expansion
         ~legacy_forms_enabled:options.legacy_forms_enabled
         ~native_output:(Emit_c output_path) ~evaluate:false options.filename
     | Build_exe executable_path -> run ?fuel:options.fuel
         ?expansion_fuel:options.expansion_fuel
         ?source_byte_limit:options.source_byte_limit
         ?parser_node_limit:options.parser_node_limit
         ?parser_depth_limit:options.parser_depth_limit
         ?lexical_resolution_limit:options.lexical_resolution_limit
         ?expansion_created_node_limit:options.expansion_created_node_limit
         ?module_visit_limit:options.module_visit_limit
         ?substitution_limit:options.substitution_limit
         ?generated_node_limit:options.generated_node_limit
         ?output_byte_limit:options.output_byte_limit
         ?checker_work_limit:options.checker_work_limit
         ?normalization_work_limit:options.normalization_work_limit
         ~trace_expansion:options.trace_expansion
         ~legacy_forms_enabled:options.legacy_forms_enabled
         ~native_output:(Build_executable executable_path) ~evaluate:false options.filename
     | Run -> run ?fuel:options.fuel ?expansion_fuel:options.expansion_fuel
         ?source_byte_limit:options.source_byte_limit
         ?parser_node_limit:options.parser_node_limit
         ?parser_depth_limit:options.parser_depth_limit
         ?lexical_resolution_limit:options.lexical_resolution_limit
         ?expansion_created_node_limit:options.expansion_created_node_limit
         ?module_visit_limit:options.module_visit_limit
         ?substitution_limit:options.substitution_limit
         ?generated_node_limit:options.generated_node_limit
         ?output_byte_limit:options.output_byte_limit
         ?checker_work_limit:options.checker_work_limit
         ?normalization_work_limit:options.normalization_work_limit
         ~weak_head:options.weak_head ~trace_expansion:options.trace_expansion
         ~legacy_forms_enabled:options.legacy_forms_enabled ~evaluate:true options.filename)
  with
  | Help_requested ->
      if !json_output then
        print_endline (json_object ["status", json_string "ok";
          "mode", json_string "help"; "usage", json_string (usage ())])
      else print_string (usage ());
      exit 0
  | Usage_error message ->
      emit_error ~code:"E_USAGE" message;
      if not !json_output then prerr_endline (usage ());
      exit 2
  | Parser.Parse_error message -> emit_error ~code:"E_PARSE" message; exit 1
  | Module_system.Module_error message -> emit_error ~code:"E_MODULE" message; exit 1
  | Calculus.Evaluation_fuel_exhausted ->
      emit_error ~code:"E_RUNTIME_FUEL" "evaluation fuel exhausted"; exit 1
  | Surface_expansion.Generated_runtime_fuel_exhausted { phase; limit; consumed } ->
      let message = Printf.sprintf "%s fuel exhausted after %d/%d steps"
          phase consumed limit in
      if !json_output then
        prerr_endline (json_object ["status", json_string "error";
          "code", json_string "E_GENERATED_RUNTIME_FUEL";
          "phase", json_string phase; "consumed", string_of_int consumed;
          "limit", string_of_int limit; "message", json_string message])
      else prerr_endline ("error: " ^ message);
      exit 1
  | Surface_expansion.Expansion_fuel_exhausted { phase; limit; consumed } ->
      let message = Printf.sprintf "%s fuel exhausted after %d/%d units"
          phase consumed limit in
      if !json_output then
        prerr_endline (json_object ["status", json_string "error";
          "code", json_string "E_EXPANSION_FUEL"; "phase", json_string phase;
          "consumed", string_of_int consumed; "limit", string_of_int limit;
          "message", json_string message])
      else prerr_endline ("error: " ^ message);
      exit 1
  | Surface_expansion.Compilation_limit_exhausted { phase; code; limit; consumed; source } ->
      let message = Printf.sprintf "%s limit exhausted after %d/%d units"
          phase consumed limit in
      if !json_output then
        prerr_endline (json_object ["status", json_string "error";
          "code", json_string code; "phase", json_string phase;
          "consumed", string_of_int consumed; "limit", string_of_int limit;
          "source", json_string source; "message", json_string message])
      else prerr_endline (Printf.sprintf "error: %s: %s" source message);
      exit 1
  | Calculus.Located_error (origin, message) ->
      emit_error ~code:"E_TYPE" (Source_origin.string_of_origin origin ^ ": " ^ message);
      exit 1
  | Calculus.Error message -> emit_error ~code:"E_TYPE" message; exit 1
  | Native_c.Unsupported message -> emit_error ~code:"E_BACKEND" message; exit 1
  | Failure message -> emit_error ~code:"E_COMPILE" message; exit 1
