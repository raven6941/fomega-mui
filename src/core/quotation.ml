open Syntax

(* A nameless quotation of terms. Type annotations remain ordinary Fωμi
   types; term binders are represented by de Bruijn indices. *)
type repr =
  | RBound of int
  | RFree of string
  | RLam of ty * repr
  | RApp of repr * repr
  | RTyLam of string * kind * repr
  | RTyApp of repr * ty
  | RFold of ty * ty * repr
  | RUnfold of ty * ty * repr

exception Not_closed

let rec quote_in env = function
  | Var x ->
      let rec find i = function
        | [] -> RFree x
        | y :: ys -> if x = y then RBound i else find (i + 1) ys
      in find 0 env
  | Lam (x, a, body) -> RLam (a, quote_in (x :: env) body)
  | App (f, x) -> RApp (quote_in env f, quote_in env x)
  | TyLam (x, k, body) -> RTyLam (x, k, quote_in env body)
  | TyApp (f, a) -> RTyApp (quote_in env f, a)
  | Fold (f, a, e) -> RFold (f, a, quote_in env e)
  | Unfold (f, a, e) -> RUnfold (f, a, quote_in env e)

let quote_in_context kctx ctx term =
  ignore (Calculus.type_of kctx ctx term);
  quote_in [] term

let quote term =
  let repr = quote_in_context [] [] term in
  if Calculus.free_term_vars term <> [] then raise Not_closed;
  repr

let unquote_in_context kctx ctx repr =
  let used = ref [] in
  let rec collect = function
    | RFree x -> used := x :: !used
    | RLam (_, body) | RTyLam (_, _, body) | RFold (_, _, body)
    | RUnfold (_, _, body) -> collect body
    | RApp (f, x) -> collect f; collect x
    | RTyApp (f, _) -> collect f
    | RBound _ -> ()
  in
  collect repr;
  let rec fresh n =
    let x = "_q" ^ string_of_int n in
    if List.mem x !used then fresh (n + 1) else (used := x :: !used; x)
  in
  let rec go env = function
    | RBound i -> (try Var (List.nth env i) with _ -> failwith "invalid quoted binder index")
    | RFree x -> Var x
    | RLam (a, body) -> let x = fresh 0 in Lam (x, a, go (x :: env) body)
    | RApp (f, x) -> App (go env f, go env x)
    | RTyLam (x, k, body) -> TyLam (x, k, go env body)
    | RTyApp (f, a) -> TyApp (go env f, a)
    | RFold (f, a, e) -> Fold (f, a, go env e)
    | RUnfold (f, a, e) -> Unfold (f, a, go env e)
  in
  let term = go [] repr in
  ignore (Calculus.type_of kctx ctx term);
  term

let unquote repr = unquote_in_context [] [] repr

let round_trip term =
  let original_ty = Calculus.type_of [] [] term in
  let quoted = quote term in
  let rebuilt = unquote quoted in
  if not (Calculus.type_equal original_ty (Calculus.type_of [] [] rebuilt)) then
    failwith "quotation round trip changed the type";
  if quote rebuilt <> quoted then failwith "quotation round trip changed the representation";
  rebuilt

let round_trip_in_context kctx ctx term =
  let original_ty = Calculus.type_of kctx ctx term in
  let quoted = quote_in_context kctx ctx term in
  let rebuilt = unquote_in_context kctx ctx quoted in
  if not (Calculus.type_equal original_ty (Calculus.type_of kctx ctx rebuilt)) then
    failwith "open quotation round trip changed the type";
  if quote_in_context kctx ctx rebuilt <> quoted then
    failwith "open quotation round trip changed the representation";
  rebuilt
