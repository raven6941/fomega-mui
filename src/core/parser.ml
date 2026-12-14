open Syntax

exception Parse_error of string

type position = { line : int; column : int }
(* Spans use one-based, end-exclusive positions. *)
type span = { start_pos : position; end_pos : position }
type token = { text : string; token_span : span }
type located_expr = { node : located_node; span : span }
and located_node = LAtom of string | LList of located_expr list

let erase_locations ?origin_map ?source ?(charge_node = fun () -> ()) located =
  let rec erase expression = match expression.node with
    | LAtom atom -> charge_node (); EAtom atom
    | LList forms -> charge_node (); EList (List.map erase forms)
  in
  let rec erase_and_record expression =
    let node = match expression.node with
      | LAtom atom -> charge_node (); EAtom atom
      | LList forms -> charge_node (); EList (List.map erase_and_record forms)
    in
    Option.iter (fun origin_map ->
      let source = Option.value source ~default:"<input>" in
      let location = Source_origin.make_location ~source
          ~start_line:expression.span.start_pos.line
          ~start_column:expression.span.start_pos.column
          ~end_line:expression.span.end_pos.line
          ~end_column:expression.span.end_pos.column in
      Source_origin.set_expr origin_map node
        { Source_origin.location; expansions = [] }
    ) origin_map;
    node
  in
  match origin_map with
  | None -> erase located
  | Some _ -> erase_and_record located

let tokenize ?(charge_node = fun () -> ()) input =
  let length = String.length input in
  let position line column = { line; column } in
  let rec scan index line column reversed =
    if index = length then List.rev reversed, (line, column)
    else
      let c = input.[index] in
      let advance = if c = '\n' then line + 1, 1 else line, column + 1 in
      match c with
      | ' ' | '\n' | '\r' | '\t' ->
          let next_line, next_column = advance in
          scan (index + 1) next_line next_column reversed
      | '(' | ')' ->
          charge_node ();
          let tok = { text = String.make 1 c;
            token_span = { start_pos = position line column;
              end_pos = position (fst advance) (snd advance) } } in
          let next_line, next_column = advance in
          scan (index + 1) next_line next_column (tok :: reversed)
      | '"' ->
          let rec quoted stop escaped =
            if stop >= length then
              raise (Parse_error (Printf.sprintf
                "line %d, column %d: unterminated string literal" line column));
            let current = input.[stop] in
            if (current = '\n' || current = '\r') && not escaped then
              raise (Parse_error (Printf.sprintf
                "line %d, column %d: newline in string literal" line column));
            if escaped then quoted (stop + 1) false
            else if current = '\\' then quoted (stop + 1) true
            else if current = '"' then stop
            else quoted (stop + 1) false
          in
          let stop = quoted (index + 1) false in
          charge_node ();
          let token_length = stop - index + 1 in
          let tok = { text = String.sub input index token_length;
            token_span = { start_pos = position line column;
              end_pos = position line (column + token_length) } } in
          scan (stop + 1) line (column + token_length) (tok :: reversed)
      | _ ->
          let stop = ref index in
          while !stop < length &&
              not (List.mem input.[!stop] [' '; '\n'; '\r'; '\t'; '('; ')']) do
            incr stop
          done;
          charge_node ();
          let tok = { text = String.sub input index (!stop - index);
            token_span = { start_pos = position line column;
              end_pos = position line (column + (!stop - index)) } } in
          scan !stop line (column + (!stop - index)) (tok :: reversed)
  in
  scan 0 1 1 []

let is_string_literal text =
  String.length text >= 2 && text.[0] = '"' &&
  text.[String.length text - 1] = '"'

let decode_string_literal text =
  if not (is_string_literal text) then invalid_arg "not a string literal";
  let output = Buffer.create (String.length text - 2) in
  let rec loop index =
    if index >= String.length text - 1 then Buffer.contents output
    else if text.[index] <> '\\' then (
      Buffer.add_char output text.[index]; loop (index + 1))
    else if index + 1 >= String.length text - 1 then
      failwith "incomplete string escape"
    else (
      let decoded = match text.[index + 1] with
        | '\\' -> '\\' | '"' -> '"' | 'n' -> '\n' | 'r' -> '\r'
        | 't' -> '\t' | '0' -> '\000'
        | _ -> failwith "unsupported string escape" in
      Buffer.add_char output decoded;
      loop (index + 2))
  in
  loop 1

let parse_located ?(charge_node = fun () -> ()) ?(check_depth = fun _ -> ()) input =
  let tokens, eof = tokenize ~charge_node input in
  let toks = Array.of_list tokens and i = ref 0 in
  let fail line column message =
    raise (Parse_error (Printf.sprintf "line %d, column %d: %s" line column message))
  in
  let rec one depth =
    check_depth depth;
    if !i >= Array.length toks then fail (fst eof) (snd eof) "unexpected end of input";
    let tok = toks.(!i) in incr i;
    if tok.text = "(" then
      let rec items depth acc =
        if !i >= Array.length toks then
          fail tok.token_span.start_pos.line tok.token_span.start_pos.column "unclosed parenthesis"
        else if toks.(!i).text = ")" then (
          let close = toks.(!i) in
          incr i;
          charge_node ();
          { node = LList (List.rev acc);
            span = { start_pos = tok.token_span.start_pos; end_pos = close.token_span.end_pos } })
        else
          let next_depth = depth + 1 in
          items next_depth (one next_depth :: acc)
      in items (depth + 1) []
    else if tok.text = ")" then
      fail tok.token_span.start_pos.line tok.token_span.start_pos.column "unexpected )"
    else (charge_node (); { node = LAtom tok.text; span = tok.token_span })
  in
  let e = one 1 in
  if !i <> Array.length toks then (
    let tok = toks.(!i) in
    fail tok.token_span.start_pos.line tok.token_span.start_pos.column "trailing input");
  e

let parse input = parse_located input |> erase_locations

let atom = function EAtom x -> x | _ -> failwith "expected atom"
let list = function EList xs -> xs | _ -> failwith "expected list"

(* Resolve lexical binders to unique internal names before lowering the
   surface tree to the name-based kernel AST. Globals keep their source name;
   term and type namespaces are resolved independently. *)
let resolve_lexical_ids ?origin_map ?(binding_forms = []) ?(global_terms = [])
    ?(charge_node = fun () -> ()) expression =
  let reserved = ref [] in
  let rec collect = function
    | EAtom name | EVar name -> charge_node (); reserved := name :: !reserved
    | EList forms -> charge_node (); List.iter collect forms
  in
  collect expression;
  let next = ref 0 in
  let fresh namespace hint =
    let rec choose () =
      let name = Printf.sprintf "%s_%d" hint !next in
      incr next;
      if List.mem name !reserved then choose ()
      else (reserved := name :: !reserved; ignore namespace; name)
    in
    choose ()
  in
  let lookup name environment = Option.value (List.assoc_opt name environment) ~default:name in
  let binder_identity namespace name environment =
    if List.mem_assoc name environment || List.mem name global_terms
    then fresh namespace name else name
  in
  let record_expr_origin original rewritten =
    charge_node ();
    Option.iter (fun map -> ignore (Source_origin.inherit_expr map original rewritten))
      origin_map;
    rewritten
  in
  let rec resolve_ty types expression =
    let rewritten = match expression with
      | EAtom name -> EAtom (lookup name types)
      | EVar name -> EVar (lookup name types)
      | EList [EAtom ("forall" | "tlam" as form); EList [EAtom name; kind]; body] ->
          let identity = binder_identity "type" name types in
          EList [EAtom form; EList [EAtom identity; kind];
            resolve_ty ((name, identity) :: types) body]
      | EList forms -> EList (List.map (resolve_ty types) forms)
    in
    record_expr_origin expression rewritten
  in
  let rec resolve_term terms types expression =
    let rewritten = match expression with
      | EAtom name -> EAtom (lookup name terms)
      | EVar name -> EVar (lookup name terms)
      | EList [EAtom "lam"; EList [EAtom name; annotation]; body] ->
          let identity = binder_identity "term" name terms in
          EList [EAtom "lam"; EList [EAtom identity; resolve_ty types annotation];
            resolve_term ((name, identity) :: terms) types body]
      | EList [EAtom "let"; EList [EAtom name; annotation; rhs]; body] ->
          let identity = binder_identity "term" name terms in
          EList [EAtom "let"; EList [EAtom identity; resolve_ty types annotation;
            resolve_term terms types rhs];
            resolve_term ((name, identity) :: terms) types body]
      | EList [EAtom "tlam"; EList [EAtom name; kind]; body] ->
          let identity = binder_identity "type" name types in
          EList [EAtom "tlam"; EList [EAtom identity; kind];
            resolve_term terms ((name, identity) :: types) body]
      | EList [EAtom "tapp"; fn; annotation] ->
          EList [EAtom "tapp"; resolve_term terms types fn; resolve_ty types annotation]
      | EList [EAtom ("fold" | "unfold" as form); family; index; payload] ->
          EList [EAtom form; resolve_ty types family; resolve_ty types index;
            resolve_term terms types payload]
      | EList [EAtom "fix"; annotation; fn] ->
          EList [EAtom "fix"; resolve_ty types annotation; resolve_term terms types fn]
      | EList (EAtom form :: operands)
        when List.mem_assoc form binding_forms ->
          let binder_index, body_index = List.assoc form binding_forms in
          if binder_index < 0 || body_index < 0 ||
             binder_index >= List.length operands || body_index >= List.length operands then
            failwith ("malformed binding syntax invocation " ^ form);
          let binder_source = match List.nth operands binder_index with
            | EAtom name -> name
            | _ -> failwith ("binding syntax " ^ form ^ " requires an identifier") in
          let binder_internal = fresh "term" binder_source in
          EList (EAtom form :: List.mapi (fun index operand ->
            if index = binder_index then EAtom binder_internal
            else if index = body_index then
              resolve_term ((binder_source, binder_internal) :: terms) types operand
            else resolve_term terms types operand) operands)
      | EList (head :: operands) ->
          EList (head :: List.map (resolve_term terms types) operands)
      | EList [] -> EList []
    in
    record_expr_origin expression rewritten
  in
  resolve_term [] [] expression

let rec kind = function
  | EAtom "*" -> Star
  | EList [a; EAtom "->"; b] -> KArrow (kind a, kind b)
  | _ -> failwith "expected kind: * or (K -> K)"

let rec ty = function
  | EAtom "mu" -> TMuOp
  | EAtom "Typecase" -> TTypecase
  | EAtom x -> TVar x
  | EList [EAtom "->"; a; b] -> Arrow (ty a, ty b)
  | EList [EAtom "forall"; EList [EAtom x; k]; body] -> Forall (x, kind k, ty body)
  | EList [EAtom "tlam"; EList [EAtom x; k]; body] -> TLam (x, kind k, ty body)
  | EList [EAtom "tapp"; f; a] -> TApp (ty f, ty a)
  | EList [EAtom "mu"; f; a] -> TMu (ty f, ty a)
  | EList [EAtom "Typecase"; arr; out; inside; rec_case; t] ->
      Typecase (ty arr, ty out, ty inside, ty rec_case, ty t)
  | _ -> failwith "invalid type form"

let rec term = function
  | EAtom x -> Var x
  | EList [EAtom "lam"; EList [EAtom x; ann]; body] -> Lam (x, ty ann, term body)
  | EList [EAtom "app"; f; a] -> App (term f, term a)
  | EList [EAtom "let"; EList [EAtom x; ann; rhs]; body] ->
      App (Lam (x, ty ann, term body), term rhs)
  | EList [EAtom "tlam"; EList [EAtom x; k]; body] -> TyLam (x, kind k, term body)
  | EList [EAtom "tapp"; f; a] -> TyApp (term f, ty a)
  | EList [EAtom "fold"; f; a; e] -> Fold (ty f, ty a, term e)
  | EList [EAtom "unfold"; f; a; e] -> Unfold (ty f, ty a, term e)
  | EList [EAtom "fix"; a; f] -> fix_term (ty a) (term f)
  | _ -> failwith "invalid term form"

and fix_term a f =
  let rkind = KArrow (Star,Star) in
  let rec_op = TLam ("R",rkind, TLam ("X",Star,Arrow (TApp (TVar "R",TVar "X"),TVar "X"))) in
  let d = TMu (rec_op,a) in
  let rec names = function
    | Var x -> [x]
    | Lam (x,_,body) -> x :: names body
    | App (g,h) -> names g @ names h
    | TyLam (x,_,body) -> x :: names body
    | TyApp (g,_) -> names g
    | Fold (_,_,body) | Unfold (_,_,body) -> names body
  in
  let used = names f in
  let rec fresh i = let x = "_fix_self" ^ string_of_int i in
    if List.mem x used then fresh (i + 1) else x
  in
  let x = fresh 0 in
  let self_call = App (Unfold (rec_op,a,Var x),Var x) in
  let rec type_names = function
    | TVar name -> [name]
    | Arrow (domain, codomain) -> type_names domain @ type_names codomain
    | Forall (name, _, body) | TLam (name, _, body) -> name :: type_names body
    | TApp (fn, argument) -> type_names fn @ type_names argument
    | TMu (family, index) -> type_names family @ type_names index
    | Typecase (array, output, inside, recursive_case, value) ->
        List.concat_map type_names [array; output; inside; recursive_case; value]
    | TMuOp | TTypecase -> []
  in
  let rec term_type_names = function
    | Var _ -> []
    | Lam (_, ty, body) -> type_names ty @ term_type_names body
    | App (fn, argument) -> term_type_names fn @ term_type_names argument
    | TyLam (name, _, body) -> name :: term_type_names body
    | TyApp (fn, argument) -> term_type_names fn @ type_names argument
    | Fold (family, index, body) | Unfold (family, index, body) ->
        type_names family @ type_names index @ term_type_names body
  in
  let used_type_names = ref (type_names a @ type_names rec_op @ term_type_names f) in
  let fresh_type_name () =
    let rec choose index =
      let name = "_fix_type" ^ string_of_int index in
      if List.mem name !used_type_names then choose (index + 1)
      else begin
        used_type_names := name :: !used_type_names;
        name
      end
    in
    choose 0
  in
  let used_term_names = ref (x :: used) in
  let fresh_term_name () =
    let rec choose index =
      let name = "_fix_arg" ^ string_of_int index in
      if List.mem name !used_term_names then choose (index + 1)
      else begin
        used_term_names := name :: !used_term_names;
        name
      end
    in
    choose 0
  in
  let rec substitute_type_variable variable replacement = function
    | TVar name when name = variable -> replacement
    | TVar _ as ty -> ty
    | Arrow (domain, codomain) ->
        Arrow (substitute_type_variable variable replacement domain,
          substitute_type_variable variable replacement codomain)
    | Forall (name, _, _) as ty when name = variable -> ty
    | Forall (name, kind, body) ->
        Forall (name, kind, substitute_type_variable variable replacement body)
    | TLam (name, _, _) as ty when name = variable -> ty
    | TLam (name, kind, body) ->
        TLam (name, kind, substitute_type_variable variable replacement body)
    | TApp (fn, argument) ->
        TApp (substitute_type_variable variable replacement fn,
          substitute_type_variable variable replacement argument)
    | TMu (family, index) ->
        TMu (substitute_type_variable variable replacement family,
          substitute_type_variable variable replacement index)
    | Typecase (array, output, inside, recursive_case, value) ->
        Typecase (substitute_type_variable variable replacement array,
          substitute_type_variable variable replacement output,
          substitute_type_variable variable replacement inside,
          substitute_type_variable variable replacement recursive_case,
          substitute_type_variable variable replacement value)
    | TMuOp | TTypecase as ty -> ty
  in
  let rec delay_recursive_value ty value = match ty with
    | Forall (variable, kind, body) ->
        let fresh = fresh_type_name () in
        TyLam (fresh, kind,
          delay_recursive_value
            (substitute_type_variable variable (TVar fresh) body)
            (TyApp (value, TVar fresh)))
    | Arrow (argument_type, _) ->
        let argument = fresh_term_name () in
        Lam (argument, argument_type, App (value, Var argument))
    | _ -> value
  in
  let recursive_body = Lam (x,d,App (f,delay_recursive_value a self_call)) in
  let rolled = Fold (rec_op,a,recursive_body) in
  App (Unfold (rec_op,a,rolled),rolled)

let term_with_origins origin_map expression =
  let rec convert expression =
    let term = match expression with
      | EAtom name -> Var name
      | EList [EAtom "lam"; EList [EAtom name; annotation]; body] ->
          Lam (name, ty annotation, convert body)
      | EList [EAtom "app"; fn; argument] -> App (convert fn, convert argument)
      | EList [EAtom "let"; EList [EAtom name; annotation; rhs]; body] ->
          App (Lam (name, ty annotation, convert body), convert rhs)
      | EList [EAtom "tlam"; EList [EAtom name; declared_kind]; body] ->
          TyLam (name, kind declared_kind, convert body)
      | EList [EAtom "tapp"; fn; argument] -> TyApp (convert fn, ty argument)
      | EList [EAtom "fold"; family; index; body] ->
          Fold (ty family, ty index, convert body)
      | EList [EAtom "unfold"; family; index; body] ->
          Unfold (ty family, ty index, convert body)
      | EList [EAtom "fix"; annotation; fn] -> fix_term (ty annotation) (convert fn)
      | _ -> failwith "invalid term form"
    in
    Option.iter (Source_origin.set_term origin_map term)
      (Source_origin.find_expr origin_map expression);
    term
  in
  convert expression
