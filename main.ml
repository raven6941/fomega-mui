open Syntax

let run ~evaluate filename =
  let ic = open_in filename in
  let input = really_input_string ic (in_channel_length ic) in
  close_in ic;
  let t = Parser.term (Parser.parse input) in
  let ty = Calculus.normalize (Calculus.type_of [] [] t) in
  Printf.printf "%s : %s\n" (string_of_term t) (string_of_ty ty);
  if evaluate then Printf.printf "=> %s\n" (string_of_term (Calculus.eval t))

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
    | [_; "--check"; filename] -> run ~evaluate:false filename
    | [_; "--is-abstraction"; filename] -> run_is_abs filename
    | [_; "--quote-roundtrip"; filename] -> run_quote_roundtrip filename
    | _ -> Printf.printf "typed calculus bootstrap (Fωμi core)\nusage: %s [--check|--is-abstraction|--quote-roundtrip] FILE\n" Sys.argv.(0)
  with
  | Calculus.Error message | Failure message -> prerr_endline ("error: " ^ message); exit 1
