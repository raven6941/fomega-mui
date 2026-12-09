open Syntax

let position line column = { Parser.line; column }
let span start_line start_column end_line end_column = {
  Parser.start_pos = position start_line start_column;
  end_pos = position end_line end_column;
}

let expect_span label actual expected =
  if actual <> expected then failwith (label ^ ": unexpected source span")

let () =
  let source = "(app\n (lam (x *) x)\n y)" in
  let located = Parser.parse_located source in
  expect_span "root list" located.Parser.span (span 1 1 3 4);
  (match located.Parser.node with
   | Parser.LList [head; lambda; argument] ->
       expect_span "root head" head.Parser.span (span 1 2 1 5);
       expect_span "lambda list" lambda.Parser.span (span 2 2 2 15);
       expect_span "argument" argument.Parser.span (span 3 2 3 3);
       (match lambda.Parser.node with
        | Parser.LList [lambda_head; binder; body] ->
            expect_span "lambda keyword" lambda_head.Parser.span (span 2 3 2 6);
            expect_span "binder list" binder.Parser.span (span 2 7 2 12);
            expect_span "lambda body identifier" body.Parser.span (span 2 13 2 14)
        | _ -> failwith "located lambda did not preserve list structure")
   | _ -> failwith "located parser did not preserve root list structure");
  if Parser.erase_locations located <> EList [EAtom "app";
      EList [EAtom "lam"; EList [EAtom "x"; EAtom "*"]; EAtom "x"];
      EAtom "y"] then
    failwith "erasing source locations changed parsed syntax";
  print_endline "Located parser span checks passed."
