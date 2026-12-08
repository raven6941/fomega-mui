open Syntax

let () =
  let a = TVar "A" in
  let kctx = ["A", Star] in
  let ctx = ["g", Arrow (a, a)] in
  let term = Lam ("x", a, App (Var "g", Var "x")) in
  let rebuilt = Quotation.round_trip_in_context kctx ctx term in
  let expected = Lam ("_q0", a, App (Var "g", Var "_q0")) in
  if rebuilt <> expected then failwith "open term round trip did not preserve free/bound occurrences";
  let expect_rejected label f =
    match f () with
    | _ -> failwith (label ^ " was unexpectedly accepted")
    | exception _ -> ()
  in
  expect_rejected "out-of-scope bound index" (fun () -> Quotation.unquote (Quotation.RBound 0));
  expect_rejected "free variable outside the supplied context"
    (fun () -> Quotation.unquote_in_context kctx [] (Quotation.RFree "g"));
  print_endline "Open quotation round-trip and malformed-representation checks passed."
