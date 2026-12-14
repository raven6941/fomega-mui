open Syntax

let bool_ty = Forall ("C", Star,
  Arrow (TVar "C", Arrow (TVar "C", TVar "C")))
let bool_function_ty = Arrow (bool_ty, bool_ty)

let reference_boolean_result term fuel =
  match Runtime_evaluator.eval_with_fuel fuel term with
  | TyLam (_, _, Lam (yes, _, Lam (_, _, Var selected))) when selected = yes -> true
  | TyLam (_, _, Lam (_, _, Lam (no, _, Var selected))) when selected = no -> false
  | value -> failwith ("reference evaluator returned non-Boolean value: " ^
      string_of_term value)

let church_bool value = TyLam ("C", Star,
  Lam ("yes", TVar "C", Lam ("no", TVar "C",
    Var (if value then "yes" else "no"))))

let with_temp_base callback =
  let base = Filename.temp_file "fomega-native-c" "" in
  Sys.remove base;
  Fun.protect ~finally:(fun () ->
    List.iter (fun path -> try Sys.remove path with _ -> ())
      [base ^ ".c"; base ^ ".out"]) (fun () -> callback base)

let compile_and_run ?(observe_bool = false) ?entrypoint ~fuel base term =
  Calculus.check [] [] term (Calculus.type_of [] [] term);
  let c_path = base ^ ".c" and executable = base ^ ".out" in
  let output = open_out_bin c_path in
  output_string output (Native_c.emit_c ~fuel ~observe_bool ?entrypoint term);
  close_out output;
  let compile_command = Printf.sprintf
    "cc -std=c11 -Wall -Wextra -Werror -Wno-unused-function %s -o %s"
    (Filename.quote c_path) (Filename.quote executable) in
  if Sys.command compile_command <> 0 then failwith "generated C did not compile";
  Sys.command (Filename.quote executable ^ " 2>/dev/null")

let contains text snippet =
  let text_length = String.length text and snippet_length = String.length snippet in
  let rec search index =
    if index + snippet_length > text_length then false
    else if String.sub text index snippet_length = snippet then true
    else search (index + 1)
  in
  search 0

let () =
  let identity_application = App (Lam ("x", bool_ty, Var "x"), church_bool true) in
  with_temp_base (fun base ->
    let actual = compile_and_run ~observe_bool:true ~fuel:100L base identity_application in
    let expected = if reference_boolean_result identity_application 100 then 0 else 1 in
    if actual <> expected then
      failwith "native identity result differed from the reference evaluator");
  with_temp_base (fun base ->
    let actual = compile_and_run ~observe_bool:true ~fuel:100L base (church_bool false) in
    let expected = if reference_boolean_result (church_bool false) 100 then 0 else 1 in
    if actual <> expected then
      failwith "native false result differed from the reference evaluator");
  let captured_boolean = App (
    App (Lam ("x", bool_ty, Lam ("y", bool_ty, Var "x")),
      church_bool false), church_bool true) in
  with_temp_base (fun base ->
    let actual = compile_and_run ~observe_bool:true ~fuel:200L base captured_boolean in
    let expected = if reference_boolean_result captured_boolean 200 then 0 else 1 in
    if actual <> expected then
      failwith "native captured closure differed from the reference evaluator");
  let recursive_boolean_function = Lam ("recur", bool_function_ty,
    Lam ("flag", bool_ty,
      App (
        App (
          App (TyApp (Var "flag", bool_function_ty),
            Lam ("then", bool_ty, church_bool true)),
          Lam ("else", bool_ty, App (Var "recur", church_bool true))),
        church_bool true))) in
  let terminating_recursion = App
    (Parser.fix_term bool_function_ty recursive_boolean_function,
      church_bool false) in
  with_temp_base (fun base ->
    let actual = compile_and_run ~observe_bool:true ~fuel:500L base
        terminating_recursion in
    let expected = if reference_boolean_result terminating_recursion 500
      then 0 else 1 in
    if actual <> expected then
      failwith "native recursive function differed from the reference evaluator");
  let recursive_operator = TLam ("R", KArrow (Star, Star),
    TLam ("A", Star, Arrow (TApp (TVar "R", TVar "A"), TVar "A"))) in
  let recursive_type = TMu (recursive_operator, bool_ty) in
  let payload = Lam ("x", recursive_type, church_bool false) in
  let folded = Fold (recursive_operator, bool_ty, payload) in
  let unfold_fold = Unfold (recursive_operator, bool_ty, folded) in
  with_temp_base (fun base ->
    if compile_and_run ~fuel:100L base unfold_fold <> 0 then
      failwith "compiled fold/unfold did not exit successfully");
  let unit_type = Forall ("A", Star, Arrow (TVar "A", TVar "A")) in
  let unit_term = TyLam ("A", Star, Lam ("value", TVar "A", Var "value")) in
  let io_unit_action = TyLam ("R", Star,
    Lam ("continuation", Arrow (unit_type, TVar "R"),
      App (Var "continuation", unit_term))) in
  let io_unit_c = Native_c.emit_c ~entrypoint:Native_c.IO_unit io_unit_action in
  if not (contains io_unit_c
      "static Value *exit_continuation_code(Env *environment, Value *argument) {\n  (void)environment; return argument;\n}") then
    failwith "native IO Unit entrypoint did not use the Unit identity continuation";
  if contains io_unit_c "return decode_bool(result_value)" then
    failwith "native IO Unit entrypoint decoded its Unit result as Church Bool";
  with_temp_base (fun base ->
    if compile_and_run ~entrypoint:Native_c.IO_unit ~fuel:100L base
        io_unit_action <> 0 then
      failwith "native IO Unit identity action did not exit successfully");
  let divergent_fix = Parser.parse
    "(fix (forall (A *) A) (lam (x (forall (A *) A)) x))"
    |> Parser.term in
  let divergent = TyApp (divergent_fix, bool_ty) in
  with_temp_base (fun base ->
    if compile_and_run ~fuel:30L base divergent <> 70 then
      failwith "compiled divergent term did not stop at the fuel limit");
  let unused_divergent_argument = App (
    Lam ("ignored", bool_ty, church_bool true), divergent) in
  with_temp_base (fun base ->
    if compile_and_run ~observe_bool:true ~fuel:200L base
      unused_divergent_argument <> 70 then
      failwith "native backend did not evaluate an unused argument");
  (match Runtime_evaluator.eval_with_fuel 200 unused_divergent_argument with
   | _ -> failwith "reference evaluator unexpectedly accepted unused divergence"
   | exception Runtime_evaluator.Fuel_exhausted _ -> ());
  print_endline "Native C backend generated and ran machine-code programs."
