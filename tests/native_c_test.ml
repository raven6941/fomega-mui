open Syntax

let bool_ty = Forall ("C", Star,
  Arrow (TVar "C", Arrow (TVar "C", TVar "C")))

let church_bool value = TyLam ("C", Star,
  Lam ("yes", TVar "C", Lam ("no", TVar "C",
    Var (if value then "yes" else "no"))))

let with_temp_base callback =
  let base = Filename.temp_file "fomega-native-c" "" in
  Sys.remove base;
  Fun.protect ~finally:(fun () ->
    List.iter (fun path -> try Sys.remove path with _ -> ())
      [base ^ ".c"; base ^ ".out"]) (fun () -> callback base)

let compile_and_run ?(observe_bool = false) ~fuel base term =
  Calculus.check [] [] term (Calculus.type_of [] [] term);
  let c_path = base ^ ".c" and executable = base ^ ".out" in
  let output = open_out_bin c_path in
  output_string output (Native_c.emit_c ~fuel ~observe_bool term);
  close_out output;
  let compile_command = Printf.sprintf
    "cc -std=c11 -Wall -Wextra -Werror -Wno-unused-function %s -o %s"
    (Filename.quote c_path) (Filename.quote executable) in
  if Sys.command compile_command <> 0 then failwith "generated C did not compile";
  Sys.command (Filename.quote executable ^ " 2>/dev/null")

let () =
  let identity_application = App (Lam ("x", bool_ty, Var "x"), church_bool true) in
  with_temp_base (fun base ->
    if compile_and_run ~observe_bool:true ~fuel:100L base identity_application <> 0 then
      failwith "compiled identity did not return Church true");
  with_temp_base (fun base ->
    if compile_and_run ~observe_bool:true ~fuel:100L base (church_bool false) <> 1 then
      failwith "compiled Boolean did not return Church false");
  let recursive_operator = TLam ("R", KArrow (Star, Star),
    TLam ("A", Star, Arrow (TApp (TVar "R", TVar "A"), TVar "A"))) in
  let recursive_type = TMu (recursive_operator, bool_ty) in
  let payload = Lam ("x", recursive_type, church_bool false) in
  let folded = Fold (recursive_operator, bool_ty, payload) in
  let unfold_fold = Unfold (recursive_operator, bool_ty, folded) in
  with_temp_base (fun base ->
    if compile_and_run ~fuel:100L base unfold_fold <> 0 then
      failwith "compiled fold/unfold did not exit successfully");
  let divergent = Parser.parse
    "(fix (forall (A *) A) (lam (x (forall (A *) A)) x))"
    |> Parser.term in
  with_temp_base (fun base ->
    if compile_and_run ~fuel:30L base divergent <> 70 then
      failwith "compiled divergent term did not stop at the fuel limit");
  let bottom_type = Forall ("A", Star, TVar "A") in
  let unused_divergent_argument = App (
    Lam ("ignored", bottom_type, church_bool true), divergent) in
  with_temp_base (fun base ->
    if compile_and_run ~observe_bool:true ~fuel:200L base
      unused_divergent_argument <> 70 then
      failwith "native backend did not evaluate an unused argument");
  print_endline "Native C backend generated and ran machine-code programs."
