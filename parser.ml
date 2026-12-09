open Syntax

exception Parse_error of string

type token = { text : string; line : int; column : int }

let tokenize input =
  let length = String.length input in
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
          let tok = { text = String.make 1 c; line; column } in
          let next_line, next_column = advance in
          scan (index + 1) next_line next_column (tok :: reversed)
      | _ ->
          let stop = ref index in
          while !stop < length &&
              not (List.mem input.[!stop] [' '; '\n'; '\r'; '\t'; '('; ')']) do
            incr stop
          done;
          let tok = { text = String.sub input index (!stop - index); line; column } in
          scan !stop line (column + (!stop - index)) (tok :: reversed)
  in
  scan 0 1 1 []

let parse input =
  let tokens, eof = tokenize input in
  let toks = Array.of_list tokens and i = ref 0 in
  let fail line column message =
    raise (Parse_error (Printf.sprintf "line %d, column %d: %s" line column message))
  in
  let rec one () =
    if !i >= Array.length toks then fail (fst eof) (snd eof) "unexpected end of input";
    let tok = toks.(!i) in incr i;
    if tok.text = "(" then
      let rec items acc =
        if !i >= Array.length toks then fail tok.line tok.column "unclosed parenthesis"
        else if toks.(!i).text = ")" then (incr i; EList (List.rev acc))
        else items (one () :: acc)
      in items []
    else if tok.text = ")" then fail tok.line tok.column "unexpected )"
    else EAtom tok.text
  in
  let e = one () in
  if !i <> Array.length toks then (
    let tok = toks.(!i) in fail tok.line tok.column "trailing input");
  e

let atom = function EAtom x -> x | _ -> failwith "expected atom"
let list = function EList xs -> xs | _ -> failwith "expected list"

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
  let recursive_body = Lam (x,d,App (f,self_call)) in
  let rolled = Fold (rec_op,a,recursive_body) in
  App (Unfold (rec_op,a,rolled),rolled)
