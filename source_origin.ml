open Syntax

type span = {
  start_line : int;
  start_column : int;
  end_line : int;
  end_column : int;
}

type location = { source : string; span : span }

type expansion_frame = {
  syntax_name : string;
  definition : location option;
  use_site : location option;
}

type origin = { location : location; expansions : expansion_frame list }

module Expr_table = Hashtbl.Make (struct
  type t = expr
  let equal left right = left == right
  let hash = Hashtbl.hash
end)

module Term_table = Hashtbl.Make (struct
  type t = term
  let equal left right = left == right
  let hash = Hashtbl.hash
end)

type t = { expressions : origin Expr_table.t; terms : origin Term_table.t }

let create () = {
  expressions = Expr_table.create 127;
  terms = Term_table.create 127;
}

let set_expr map expression origin = Expr_table.replace map.expressions expression origin
let find_expr map expression = Expr_table.find_opt map.expressions expression
let set_term map term origin = Term_table.replace map.terms term origin
let find_term map term = Term_table.find_opt map.terms term

let inherit_expr map original rewritten =
  Option.iter (set_expr map rewritten) (find_expr map original);
  rewritten

let transfer_expr_origins map original rewritten =
  let rec transfer original rewritten =
    (match find_expr map rewritten with
     | Some _ -> ()
     | None -> Option.iter (set_expr map rewritten) (find_expr map original));
    match original, rewritten with
    | EList original_forms, EList rewritten_forms ->
        let rec pairs left right = match left, right with
          | original :: original_rest, rewritten :: rewritten_rest ->
              transfer original rewritten;
              pairs original_rest rewritten_rest
          | _ -> ()
        in
        pairs original_forms rewritten_forms
    | _ -> ()
  in
  transfer original rewritten;
  rewritten

let inherit_term map original rewritten =
  Option.iter (set_term map rewritten) (find_term map original);
  rewritten

let clone_expr_with_expansions map expansions expression =
  let rec clone expression =
    let copy = match expression with
      | EAtom _ | EVar _ as leaf -> leaf
      | EList forms -> EList (List.map clone forms)
    in
    Option.iter (fun origin ->
      set_expr map copy { origin with expansions }) (find_expr map expression);
    copy
  in
  clone expression

let clone_expr_with_frame map frame expression =
  let expansions = match find_expr map expression with
    | Some origin -> origin.expansions @ [frame]
    | None -> [frame]
  in
  clone_expr_with_expansions map expansions expression

let fill_missing_expr_origins map fallback expression =
  let rec first_descendant = function
    | EList forms ->
        let rec first = function
          | [] -> None
          | form :: rest ->
              (match Expr_table.find_opt map.expressions form with
               | Some origin -> Some origin
               | None -> (match first_descendant form with
                    | Some _ as origin -> origin
                    | None -> first rest))
        in
        first forms
    | EAtom _ | EVar _ -> None
  in
  let rec visit inherited expression =
    let own = find_expr map expression in
    let inherited_here = match own with Some origin -> Some origin | None -> inherited in
    (match expression with
     | EList forms -> List.iter (visit inherited_here) forms
     | EAtom _ | EVar _ -> ());
    match own, first_descendant expression, inherited with
    | None, Some origin, _ -> set_expr map expression origin
    | None, None, Some origin -> set_expr map expression origin
    | _ -> ()
  in
  visit fallback expression

let make_location ~source ~start_line ~start_column ~end_line ~end_column = {
  source;
  span = { start_line; start_column; end_line; end_column };
}

let string_of_location location =
  Printf.sprintf "%s:%d:%d" location.source
    location.span.start_line location.span.start_column

let string_of_frame frame =
  let definition = Option.map (fun loc -> " defined at " ^ string_of_location loc)
      frame.definition in
  let use_site = Option.map (fun loc -> " used at " ^ string_of_location loc)
      frame.use_site in
  frame.syntax_name ^
  Option.value definition ~default:"" ^
  Option.value use_site ~default:""

let string_of_origin origin =
  let base = string_of_location origin.location in
  match origin.expansions with
  | [] -> base
  | frames -> base ^ " (expansion origin: " ^
      String.concat " -> " (List.map string_of_frame frames) ^ ")"

let origin_for_expr map expression = find_expr map expression
let origin_for_term map term = find_term map term
