open Syntax

let fail label detail = failwith (label ^ ": " ^ detail)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let fixture_strings path =
  let parsed = Parser.parse (read_file path) in
  let declarations = match parsed with
    | EList (EAtom "module" :: forms) -> forms
    | _ -> fail "fixture module" "expected module form"
  in
  let rec collect acc = function
    | [] -> acc
    | EList [EAtom "def"; EAtom name; EAtom "String"; EAtom literal] :: rest ->
        let value = try Parser.decode_string_literal literal with
          | Failure message -> fail name ("invalid fixture literal: " ^ message)
        in
        collect ((name, value) :: acc) rest
    | _ :: rest -> collect acc rest
  in
  collect [] declarations

let fixture fixtures name =
  match List.assoc_opt name fixtures with
  | Some value -> value
  | None -> fail name "fixture is missing"

type inspected =
  | Accepted of Parser.located_expr
  | Syntax_error of string
  | String_error of int * int * string

let inspect source =
  try
    let located = Parser.parse_located source in
    let rec invalid_string expression =
      match expression.Parser.node with
      | Parser.LAtom token when Parser.is_string_literal token ->
          (try ignore (Parser.decode_string_literal token); None with
           | Failure message ->
               Some (expression.Parser.span.Parser.start_pos, message))
      | Parser.LAtom _ -> None
      | Parser.LList forms ->
          let rec first = function
            | [] -> None
            | form :: rest ->
                (match invalid_string form with Some _ as error -> error | None -> first rest)
          in
          first forms
    in
    match invalid_string located with
    | None -> Accepted located
    | Some (position, message) ->
        String_error (position.Parser.line, position.Parser.column, message)
  with Parser.Parse_error message -> Syntax_error message

let expect_accepted fixtures name expected =
  match inspect (fixture fixtures name) with
  | Accepted located when Parser.erase_locations located = expected -> ()
  | Accepted _ -> fail name "parsed AST did not match the pinned expected tree"
  | Syntax_error message | String_error (_, _, message) ->
      fail name ("expected acceptance, got " ^ message)

let expect_string_value fixtures name expected =
  match inspect (fixture fixtures name) with
  | Accepted { Parser.node = Parser.LAtom token; _ }
      when Parser.is_string_literal token && Parser.decode_string_literal token = expected -> ()
  | Accepted _ -> fail name "decoded string value did not match"
  | Syntax_error message | String_error (_, _, message) ->
      fail name ("expected acceptance, got " ^ message)

let expect_syntax_error fixtures name expected =
  match inspect (fixture fixtures name) with
  | Syntax_error message when message = expected -> ()
  | Syntax_error message -> fail name ("expected " ^ expected ^ ", got " ^ message)
  | Accepted _ -> fail name "expected parser rejection, got an AST"
  | String_error (_, _, message) -> fail name ("expected syntax error, got " ^ message)

let expect_string_error fixtures name expected =
  match inspect (fixture fixtures name) with
  | String_error (line, column, message) when (line, column, message) = expected -> ()
  | String_error (line, column, message) ->
      fail name (Printf.sprintf "expected %d:%d %s, got %d:%d %s"
        (let line, _, _ = expected in line)
        (let _, column, _ = expected in column)
        (let _, _, message = expected in message)
        line column message)
  | Syntax_error message -> fail name ("expected string error, got " ^ message)
  | Accepted _ -> fail name "expected string decoding failure, got an AST"

let () =
  let fixtures = fixture_strings "examples/sexp-reader-corpus-lib.fw" in
  expect_accepted fixtures "sexpFixtureItem"
    (EList [EAtom "item"]);
  expect_accepted fixtures "sexpFixtureNested"
    (EList [EList [EAtom "item"]]);
  expect_string_value fixtures "sexpFixtureStringItem" "item";
  expect_string_value fixtures "sexpFixtureEscapedString" "a\nb";
  expect_syntax_error fixtures "sexpFixtureUnexpectedClose"
    "line 2, column 2: unexpected )";
  expect_syntax_error fixtures "sexpFixtureUnclosedList"
    "line 1, column 1: unclosed parenthesis";
  expect_syntax_error fixtures "sexpFixtureUnterminatedString"
    "line 1, column 1: unterminated string literal";
  expect_syntax_error fixtures "sexpFixtureNewlineString"
    "line 1, column 1: newline in string literal";
  expect_syntax_error fixtures "sexpFixtureCarriageReturnString"
    "line 1, column 1: newline in string literal";
  expect_string_error fixtures "sexpFixtureInvalidEscape"
    (1, 1, "unsupported string escape");
  print_endline "Shared object-language/bootstrap S-expression corpus passed."
