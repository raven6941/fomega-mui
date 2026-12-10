open Syntax

exception Error of string
exception Located_error of Source_origin.origin * string
let error s = raise (Error s)
type kctx = (string * kind) list
type tctx = (string * ty) list

type resource_meter = {
  charge_checker : unit -> unit;
  charge_normalization : unit -> unit;
}

let charge_checker = function
  | None -> ()
  | Some meter -> meter.charge_checker ()

let charge_normalization = function
  | None -> ()
  | Some meter -> meter.charge_normalization ()

let star_to_star = KArrow (Star, Star)
let mu_operator_kind = KArrow (star_to_star, KArrow (Star, Star))
(* [TMuOp] is the family constructor [F ↦ λA. μ F A], so it accepts an
   operator of [mu_operator_kind] and returns a unary type operator. *)
let mu_type_operator_kind = KArrow (mu_operator_kind, star_to_star)
let recursive_case_kind = KArrow (mu_operator_kind, star_to_star)
let typecase_kind =
  KArrow (KArrow (Star, KArrow (Star, Star)),
  KArrow (star_to_star,
  KArrow (star_to_star,
  KArrow (recursive_case_kind, KArrow (Star, Star)))))

let rec kind_of ?meter ctx ty =
  charge_checker meter;
  match ty with
  | TVar x -> (try List.assoc x ctx with Not_found -> error ("unbound type variable " ^ x))
  | TMuOp -> mu_type_operator_kind
  | TTypecase -> typecase_kind
  | Arrow (a,b) ->
      if kind_of ?meter ctx a = Star && kind_of ?meter ctx b = Star then Star else error "arrow expects proper types"
  | Forall (x,k,t) -> if kind_of ?meter ((x,k)::ctx) t = Star then Star else error "forall body is not a proper type"
  | TLam (x,k,t) -> KArrow (k, kind_of ?meter ((x,k)::ctx) t)
  | TMu (f,a) ->
      if kind_of ?meter ctx f = mu_operator_kind && kind_of ?meter ctx a = Star then Star
      else error "mu expects a recursive type operator and a proper type"
  | Typecase (arr,out,inside,rec_case,t) ->
      let expected = [KArrow (Star,KArrow (Star,Star)); star_to_star; star_to_star; recursive_case_kind] in
      List.iter2 (fun arg k -> let actual = kind_of ?meter ctx arg in if actual <> k then
        error ("Typecase handler has kind " ^ string_of_kind actual ^ ", expected " ^ string_of_kind k))
        [arr;out;inside;rec_case] expected;
      if kind_of ?meter ctx t <> Star then error "Typecase expects a proper type";
      Star
  | TApp (f,a) -> (match kind_of ?meter ctx f with
      | KArrow (ka,kb) when kind_of ?meter ctx a = ka -> kb
      | KArrow _ -> error "type-level argument has the wrong kind"
      | _ -> error "type-level application expects a type operator")

let validate_term_context ?meter kctx ctx =
  List.iter (fun (_,ty) ->
    if kind_of ?meter kctx ty <> Star then error "term context contains a non-proper type"
  ) ctx

let rec free_ty_vars = function
  | TVar x -> [x]
  | Arrow (a,b) | TApp (a,b) | TMu (a,b) -> List.sort_uniq String.compare (free_ty_vars a @ free_ty_vars b)
  | Forall (x,_,t) | TLam (x,_,t) -> List.filter ((<>) x) (free_ty_vars t)
  | Typecase (a,b,c,d,t) -> List.sort_uniq String.compare
      (List.concat_map free_ty_vars [a;b;c;d;t])
  | TMuOp | TTypecase -> []

let fresh_like x used =
  let rec seek n = let candidate = x ^ "_" ^ string_of_int n in
    if List.mem candidate used then seek (n + 1) else candidate
  in seek 0

let rec rename_ty_var old_name new_name = function
  | TVar x when x = old_name -> TVar new_name
  | TVar _ as t -> t
  | Arrow (a,b) -> Arrow (rename_ty_var old_name new_name a, rename_ty_var old_name new_name b)
  | Forall (x,k,t) when x <> old_name -> Forall (x,k,rename_ty_var old_name new_name t)
  | Forall _ as t -> t
  | TLam (x,k,t) when x <> old_name -> TLam (x,k,rename_ty_var old_name new_name t)
  | TLam _ as t -> t
  | TApp (f,a) -> TApp (rename_ty_var old_name new_name f,rename_ty_var old_name new_name a)
  | TMu (f,a) -> TMu (rename_ty_var old_name new_name f,rename_ty_var old_name new_name a)
  | Typecase (a,b,c,d,t) -> Typecase (rename_ty_var old_name new_name a, rename_ty_var old_name new_name b,
      rename_ty_var old_name new_name c, rename_ty_var old_name new_name d, rename_ty_var old_name new_name t)
  | TMuOp | TTypecase as t -> t

let rec subst_ty ?meter x replacement ty =
  charge_normalization meter;
  match ty with
  | TVar y when x = y -> replacement
  | TVar _ as t -> t
  | Arrow (a,b) -> Arrow (subst_ty ?meter x replacement a, subst_ty ?meter x replacement b)
  | Forall (y,k,t) when x <> y && List.mem y (free_ty_vars replacement) ->
      let y' = fresh_like y (free_ty_vars t @ free_ty_vars replacement @ [x]) in
      Forall (y',k,subst_ty ?meter x replacement (rename_ty_var y y' t))
  | Forall (y,k,t) when x <> y -> Forall (y,k,subst_ty ?meter x replacement t)
  | Forall _ as t -> t
  | TLam (y,k,t) when x <> y && List.mem y (free_ty_vars replacement) ->
      let y' = fresh_like y (free_ty_vars t @ free_ty_vars replacement @ [x]) in
      TLam (y',k,subst_ty ?meter x replacement (rename_ty_var y y' t))
  | TLam (y,k,t) when x <> y -> TLam (y,k,subst_ty ?meter x replacement t)
  | TLam _ as t -> t
  | TApp (f,a) -> TApp (subst_ty ?meter x replacement f, subst_ty ?meter x replacement a)
  | TMu (f,a) -> TMu (subst_ty ?meter x replacement f, subst_ty ?meter x replacement a)
  | Typecase (a,b,c,d,t) -> Typecase (subst_ty ?meter x replacement a, subst_ty ?meter x replacement b,
      subst_ty ?meter x replacement c, subst_ty ?meter x replacement d, subst_ty ?meter x replacement t)
  | TMuOp | TTypecase as t -> t

let rec normalize ?meter ty =
  charge_normalization meter;
  match ty with
  | TVar _ as t -> t
  | Arrow (a,b) -> Arrow (normalize ?meter a, normalize ?meter b)
  | Forall (x,k,t) -> Forall (x,k,normalize ?meter t)
  | TLam (x,k,t) -> TLam (x,k,normalize ?meter t)
  | TApp (f,a) ->
      let f' = normalize ?meter f and a' = normalize ?meter a in
      (match f' with
       | TLam (x,_,body) -> normalize ?meter (subst_ty ?meter x a' body)
       | TMuOp -> TApp (TMuOp,a')
       | TApp (TMuOp,f') -> normalize ?meter (TMu (f',a'))
       | TApp (TApp (TApp (TApp (TTypecase,arr),out),inside),rec_case) ->
           normalize ?meter (Typecase (arr,out,inside,rec_case,a'))
       | _ -> TApp (f',a'))
  | TMu (f,a) -> TMu (normalize ?meter f, normalize ?meter a)
  | Typecase (arr,out,inside,rec_case,t) ->
      let arr' = normalize ?meter arr and out' = normalize ?meter out and inside' = normalize ?meter inside
      and rec_case' = normalize ?meter rec_case and t' = normalize ?meter t in
      (match t' with
       | Arrow (a,b) -> normalize ?meter (TApp (TApp (arr',a),b))
       | Forall (x,k,body) ->
           let body',x' = if List.mem x (free_ty_vars inside') then
             let fresh = fresh_like x (free_ty_vars body @ free_ty_vars inside' @ [x]) in
             rename_ty_var x fresh body, fresh
           else body,x in
           normalize ?meter (TApp (out',Forall (x',k,TApp (inside',body'))))
       | TMu (f,a) -> normalize ?meter (TApp (TApp (rec_case',f),a))
       | _ -> Typecase (arr',out',inside',rec_case',t'))
  | TMuOp | TTypecase as t -> t

let binder_depth name side env =
  let rec find depth = function
    | [] -> None
    | pair :: rest ->
        let candidate = if side = `Left then fst pair else snd pair in
        if candidate = name then Some depth else find (depth + 1) rest
  in
  find 0 env

let rec alpha_equal ?meter env a b =
  charge_normalization meter;
  match a,b with
  | TVar x,TVar y ->
      (match binder_depth x `Left env, binder_depth y `Right env with
       | Some left, Some right -> left = right
       | None, None -> x = y
       | _ -> false)
  | Arrow (a1,a2),Arrow (b1,b2) | TApp (a1,a2),TApp (b1,b2) -> alpha_equal ?meter env a1 b1 && alpha_equal ?meter env a2 b2
  | TMu (a1,a2),TMu (b1,b2) -> alpha_equal ?meter env a1 b1 && alpha_equal ?meter env a2 b2
  | Typecase (a,b,c,d,t),Typecase (a',b',c',d',t') ->
      List.for_all2 (alpha_equal ?meter env) [a;b;c;d;t] [a';b';c';d';t']
  | TMuOp,TMuOp | TTypecase,TTypecase -> true
  | Forall (x,k,t),Forall (y,l,u) | TLam (x,k,t),TLam (y,l,u) ->
      k = l && alpha_equal ?meter ((x,y)::env) t u
  | _ -> false

let type_equal ?meter a b =
  alpha_equal ?meter [] (normalize ?meter a) (normalize ?meter b)

let unfold_mu_operator f a = TApp (TApp (f,TApp (TMuOp,f)),a)

let rec rename_term_ty_var ?origin_map old_name new_name term =
  let rewritten = match term with
    | Var _ as t -> t
    | Lam (x,ty,body) -> Lam (x,rename_ty_var old_name new_name ty,
        rename_term_ty_var ?origin_map old_name new_name body)
    | App (f,a) -> App (rename_term_ty_var ?origin_map old_name new_name f,
        rename_term_ty_var ?origin_map old_name new_name a)
    | TyLam (x,k,body) when x <> old_name ->
        TyLam (x,k,rename_term_ty_var ?origin_map old_name new_name body)
    | TyLam _ as t -> t
    | TyApp (f,a) -> TyApp (rename_term_ty_var ?origin_map old_name new_name f,
        rename_ty_var old_name new_name a)
    | Fold (f,a,e) -> Fold (rename_ty_var old_name new_name f,
        rename_ty_var old_name new_name a,
        rename_term_ty_var ?origin_map old_name new_name e)
    | Unfold (f,a,e) -> Unfold (rename_ty_var old_name new_name f,
        rename_ty_var old_name new_name a,
        rename_term_ty_var ?origin_map old_name new_name e)
  in
  Option.iter (fun origins -> ignore (Source_origin.inherit_term origins term rewritten))
    origin_map;
  rewritten

let free_context_type_vars ctx =
  List.concat_map (fun (_,ty) -> free_ty_vars ty) ctx
  |> List.sort_uniq String.compare

let type_of ?meter ?origin_map kctx ctx term =
  validate_term_context ?meter kctx ctx;
  let rec infer kctx ctx expression =
    charge_checker meter;
    try infer_node kctx ctx expression with
    | Error message ->
        (match origin_map with
         | Some origins ->
             (match Source_origin.find_term origins expression with
              | Some origin -> raise (Located_error (origin, message))
              | None -> raise (Error message))
         | None -> raise (Error message))
  and infer_node kctx ctx = function
    | Var x -> (try List.assoc x ctx with Not_found -> error ("unbound term variable " ^ x))
    | Lam (x, annotation, body) ->
        if kind_of ?meter kctx annotation <> Star then error "lambda annotation is not a proper type";
        Arrow (annotation, infer kctx ((x,annotation)::ctx) body)
    | App (f,a) -> (match normalize ?meter (infer kctx ctx f) with
        | Arrow (domain,codomain) ->
            let actual = infer kctx ctx a in
            if type_equal ?meter domain actual then codomain
            else error ("function argument type mismatch: got " ^ string_of_ty (normalize ?meter actual)
              ^ ", expected " ^ string_of_ty (normalize ?meter domain))
        | _ -> error "application expects a function")
    | TyLam (x,k,body) ->
        let x', body =
          if List.mem x (free_context_type_vars ctx) then
            let used = free_context_type_vars ctx @ List.map fst kctx in
            let fresh = fresh_like x used in
            fresh, rename_term_ty_var ?origin_map x fresh body
          else x, body
        in
        let body_type = infer ((x',k)::kctx) ctx body in
        if kind_of ?meter ((x',k)::kctx) body_type <> Star then error "type abstraction body does not have a proper type";
        Forall (x',k,body_type)
    | TyApp (f,a) ->
        let arg_kind = kind_of ?meter kctx a in
        (match normalize ?meter (infer kctx ctx f) with
         | Forall (x,k,body) when arg_kind = k -> normalize ?meter (subst_ty ?meter x a body)
         | Forall _ -> error "term-level type application argument has the wrong kind"
         | _ -> error "type application expects a polymorphic term")
    | Fold (f,a,e) ->
        if kind_of ?meter kctx f <> mu_operator_kind || kind_of ?meter kctx a <> Star then error "fold expects a recursive type and a proper index";
        let recursive = TMu (f,a) in
        let unfolded = unfold_mu_operator f a in
        let actual = infer kctx ctx e in
        if type_equal ?meter actual unfolded then recursive
        else error ("fold payload type mismatch: got " ^ string_of_ty (normalize ?meter actual)
          ^ ", expected " ^ string_of_ty (normalize ?meter unfolded))
    | Unfold (f,a,e) ->
        if kind_of ?meter kctx f <> mu_operator_kind || kind_of ?meter kctx a <> Star then error "unfold expects a recursive type and a proper index";
        let actual = infer kctx ctx e in
        if type_equal ?meter actual (TMu (f,a)) then unfold_mu_operator f a
        else error "unfold expects a value of the corresponding recursive type"
  in
  infer kctx ctx term

(* Bidirectional checking for introduction forms. Inference remains [type_of];
   callers provide the expected result type and this function checks binders
   and fold payloads under that expectation. *)
let rec check ?meter ?origin_map kctx ctx term expected =
  charge_checker meter;
  try check_node ?meter ?origin_map kctx ctx term expected with
  | Error message ->
      (match origin_map with
       | Some origins ->
           (match Source_origin.find_term origins term with
            | Some origin -> raise (Located_error (origin, message))
            | None -> raise (Error message))
       | None -> raise (Error message))

and check_node ?meter ?origin_map kctx ctx term expected =
  validate_term_context ?meter kctx ctx;
  if kind_of ?meter kctx expected <> Star then error "expected type is not a proper type";
  match term, normalize ?meter expected with
  | Lam (x, annotation, body), Arrow (domain, codomain) ->
      if kind_of ?meter kctx annotation <> Star then error "lambda annotation is not a proper type";
      if not (type_equal ?meter annotation domain) then
        error ("lambda annotation mismatch: got " ^ string_of_ty (normalize ?meter annotation)
          ^ ", expected " ^ string_of_ty domain);
      check ?meter ?origin_map kctx ((x, domain) :: ctx) body codomain
  | TyLam (x, kind, body), Forall (expected_x, expected_kind, expected_body) ->
      if kind <> expected_kind then error "type abstraction kind mismatch";
      let expected_free =
        List.filter ((<>) expected_x) (free_ty_vars expected_body)
      in
      let used = free_context_type_vars ctx @ expected_free @ List.map fst kctx in
      let x' = if List.mem x used then fresh_like x used else x in
      let body = if x = x' then body else rename_term_ty_var ?origin_map x x' body in
      let body_expected = subst_ty ?meter expected_x (TVar x') expected_body in
      check ?meter ?origin_map ((x', kind) :: kctx) ctx body body_expected
  | Fold (f, a, payload), TMu (expected_f, expected_a)
      when type_equal ?meter f expected_f && type_equal ?meter a expected_a ->
      check ?meter ?origin_map kctx ctx payload (unfold_mu_operator f a)
  | _ ->
      let actual = type_of ?meter ?origin_map kctx ctx term in
      if not (type_equal ?meter actual expected) then
        error ("type mismatch: inferred " ^ string_of_ty (normalize ?meter actual)
          ^ ", expected " ^ string_of_ty (normalize ?meter expected))

let rec free_term_vars = function
  | Var x -> [x]
  | Lam (x,_,body) -> List.filter ((<>) x) (free_term_vars body)
  | App (f,a) -> List.sort_uniq String.compare (free_term_vars f @ free_term_vars a)
  | TyLam (_,_,body) -> free_term_vars body
  | TyApp (f,_) -> free_term_vars f
  | Fold (_,_,body) | Unfold (_,_,body) -> free_term_vars body

let rec rename_term_var ?origin_map old_name new_name term =
  let rewritten = match term with
    | Var x when x = old_name -> Var new_name
    | Var _ as t -> t
    | Lam (x,ty,body) when x <> old_name ->
        Lam (x,ty,rename_term_var ?origin_map old_name new_name body)
    | Lam _ as t -> t
    | App (f,a) -> App (rename_term_var ?origin_map old_name new_name f,
        rename_term_var ?origin_map old_name new_name a)
    | TyLam (x,k,body) -> TyLam (x,k,rename_term_var ?origin_map old_name new_name body)
    | TyApp (f,a) -> TyApp (rename_term_var ?origin_map old_name new_name f,a)
    | Fold (f,a,body) -> Fold (f,a,rename_term_var ?origin_map old_name new_name body)
    | Unfold (f,a,body) -> Unfold (f,a,rename_term_var ?origin_map old_name new_name body)
  in
  Option.iter (fun origins -> ignore (Source_origin.inherit_term origins term rewritten))
    origin_map;
  rewritten

let rec free_term_ty_vars = function
  | Var _ -> []
  | Lam (_,ty,body) -> List.sort_uniq String.compare (free_ty_vars ty @ free_term_ty_vars body)
  | App (f,a) -> List.sort_uniq String.compare (free_term_ty_vars f @ free_term_ty_vars a)
  | TyLam (x,_,body) -> List.filter ((<>) x) (free_term_ty_vars body)
  | TyApp (f,a) -> List.sort_uniq String.compare (free_term_ty_vars f @ free_ty_vars a)
  | Fold (f,a,e) | Unfold (f,a,e) ->
      List.sort_uniq String.compare (free_ty_vars f @ free_ty_vars a @ free_term_ty_vars e)

let rec subst_term ?origin_map x replacement term =
  let rewritten = match term with
    | Var y when x = y -> replacement
    | Var _ as t -> t
    | Lam (y,ty,body) when x <> y && List.mem y (free_term_vars replacement) ->
        let y' = fresh_like y (free_term_vars body @ free_term_vars replacement @ [x]) in
        Lam (y',ty,subst_term ?origin_map x replacement
          (rename_term_var ?origin_map y y' body))
    | Lam (y,ty,body) when x <> y ->
        Lam (y,ty,subst_term ?origin_map x replacement body)
    | Lam _ as t -> t
    | App (f,a) -> App (subst_term ?origin_map x replacement f,
        subst_term ?origin_map x replacement a)
    | TyLam (y,k,body) when List.mem x (free_term_vars body)
        && List.mem y (free_term_ty_vars replacement) ->
        let y' = fresh_like y (free_term_ty_vars body @ free_term_ty_vars replacement @ [x]) in
        TyLam (y',k,subst_term ?origin_map x replacement
          (rename_term_ty_var ?origin_map y y' body))
    | TyLam (y,k,body) -> TyLam (y,k,subst_term ?origin_map x replacement body)
    | TyApp (f,a) -> TyApp (subst_term ?origin_map x replacement f,a)
    | Fold (f,a,e) -> Fold (f,a,subst_term ?origin_map x replacement e)
    | Unfold (f,a,e) -> Unfold (f,a,subst_term ?origin_map x replacement e)
  in
  Option.iter (fun origins -> ignore (Source_origin.inherit_term origins term rewritten))
    origin_map;
  rewritten

let rec subst_term_ty x replacement = function
  | Var _ as t -> t
  | Lam (y,ty,body) -> Lam (y,subst_ty x replacement ty,subst_term_ty x replacement body)
  | App (f,a) -> App (subst_term_ty x replacement f,subst_term_ty x replacement a)
  | TyLam (y,k,body) when x <> y && List.mem y (free_ty_vars replacement) ->
      let y' = fresh_like y (free_term_ty_vars body @ free_ty_vars replacement @ [x]) in
      TyLam (y',k,subst_term_ty x replacement (rename_term_ty_var y y' body))
  | TyLam (y,k,body) when x <> y -> TyLam (y,k,subst_term_ty x replacement body)
  | TyLam _ as t -> t
  | TyApp (f,a) -> TyApp (subst_term_ty x replacement f,subst_ty x replacement a)
  | Fold (f,a,e) -> Fold (subst_ty x replacement f,subst_ty x replacement a,subst_term_ty x replacement e)
  | Unfold (f,a,e) -> Unfold (subst_ty x replacement f,subst_ty x replacement a,subst_term_ty x replacement e)

let rec eval ?meter = function
  | App (f,a) ->
      let f' = eval ?meter f and a' = eval ?meter a in
      (match f' with Lam (x,_,body) -> eval ?meter (subst_term x a' body) | _ -> App (f',a'))
  | TyApp (f,a) ->
      (match eval ?meter f with TyLam (x,_,body) -> eval ?meter (subst_term_ty x a body) | f' -> TyApp (f',a))
  | Fold (f,a,e) -> Fold (f,a,eval ?meter e)
  | Unfold (f,a,e) ->
      (match eval ?meter e with Fold (f',a',payload) when type_equal ?meter f f' && type_equal ?meter a a' -> eval ?meter payload
       | e' -> Unfold (f,a,e'))
  | Lam (x,t,e) -> Lam (x,t,eval ?meter e)
  | TyLam (x,k,e) -> TyLam (x,k,eval ?meter e)
  | Var _ as v -> v

exception Evaluation_fuel_exhausted

type evaluation_budget = { initial : int; mutable remaining : int }

let make_evaluation_budget fuel =
  if fuel < 0 then invalid_arg "evaluation fuel must be nonnegative";
  { initial = fuel; remaining = fuel }

(* Fuel counts evaluator visits to term nodes, including visits after
   substitution. This bounds diverging fixpoints and large compile-time runs. *)
let rec eval_with_fuel ?meter fuel term =
  let budget = make_evaluation_budget fuel in
  eval_with_budget ?meter budget term

and eval_with_budget ?meter budget term =
  let rec run fuel term =
    if fuel <= 0 then raise Evaluation_fuel_exhausted;
    let fuel = fuel - 1 in
    match term with
    | App (f, a) ->
        let f', fuel = run fuel f in
        let a', fuel = run fuel a in
        (match f' with
         | Lam (x, _, body) -> run fuel (subst_term x a' body)
         | _ -> App (f', a'), fuel)
    | TyApp (f, a) ->
        let f', fuel = run fuel f in
        (match f' with
         | TyLam (x, _, body) -> run fuel (subst_term_ty x a body)
         | _ -> TyApp (f', a), fuel)
    | Fold (f, a, e) ->
        let e', fuel = run fuel e in
        Fold (f, a, e'), fuel
    | Unfold (f, a, e) ->
        let e', fuel = run fuel e in
        (match e' with
         | Fold (f', a', payload) when type_equal ?meter f f' && type_equal ?meter a a' ->
             run fuel payload
         | _ -> Unfold (f, a, e'), fuel)
    | Lam (x, ty, body) ->
        let body', fuel = run fuel body in
        Lam (x, ty, body'), fuel
    | TyLam (x, k, body) ->
        let body', fuel = run fuel body in
        TyLam (x, k, body'), fuel
    | Var _ as value -> value, fuel
  in
  try
    let result, remaining = run budget.remaining term in
    budget.remaining <- remaining;
    result
  with Evaluation_fuel_exhausted ->
    budget.remaining <- 0;
    raise Evaluation_fuel_exhausted

(* Weak-head reduction leaves lambda bodies and arguments untouched until
   they are demanded. This is necessary for executing recursive object-
   language programs built with the derived fixpoint operator. *)
let rec eval_weak_head ?meter = function
  | App (f,a) ->
      (match eval_weak_head ?meter f with
       | Lam (x,_,body) -> eval_weak_head ?meter (subst_term x a body)
       | f' -> App (f',a))
  | TyApp (f,a) ->
      (match eval_weak_head ?meter f with
       | TyLam (x,_,body) -> eval_weak_head ?meter (subst_term_ty x a body)
       | f' -> TyApp (f',a))
  | Unfold (f,a,e) ->
      (match eval_weak_head ?meter e with
       | Fold (f',a',payload) when type_equal ?meter f f' && type_equal ?meter a a' ->
           eval_weak_head ?meter payload
       | e' -> Unfold (f,a,e'))
  | Fold (f,a,e) -> Fold (f,a,e)
  | Lam (x,t,e) -> Lam (x,t,e)
  | TyLam (x,k,e) -> TyLam (x,k,e)
  | Var _ as v -> v

(* Fuelled form of the same weak-head strategy. Arguments and abstraction
   bodies are left untouched until a reduction demands them. *)
let rec eval_weak_head_with_fuel ?meter fuel term =
  let budget = make_evaluation_budget fuel in
  eval_weak_head_with_budget ?meter budget term

and eval_weak_head_with_budget ?meter budget term =
  let rec run fuel term =
    if fuel <= 0 then raise Evaluation_fuel_exhausted;
    let fuel = fuel - 1 in
    match term with
    | App (f, a) ->
        let f', fuel = run fuel f in
        (match f' with
         | Lam (x, _, body) -> run fuel (subst_term x a body)
         | _ -> App (f', a), fuel)
    | TyApp (f, a) ->
        let f', fuel = run fuel f in
        (match f' with
         | TyLam (x, _, body) -> run fuel (subst_term_ty x a body)
         | _ -> TyApp (f', a), fuel)
    | Unfold (f, a, e) ->
        let e', fuel = run fuel e in
        (match e' with
         | Fold (f', a', payload) when type_equal ?meter f f' && type_equal ?meter a a' ->
             run fuel payload
         | _ -> Unfold (f, a, e'), fuel)
    | (Fold _ | Lam _ | TyLam _ | Var _) as value -> value, fuel
  in
  try
    let result, remaining = run budget.remaining term in
    budget.remaining <- remaining;
    result
  with Evaluation_fuel_exhausted ->
    budget.remaining <- 0;
    raise Evaluation_fuel_exhausted
