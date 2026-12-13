open Syntax

exception Fuel_exhausted of { allowed : int; consumed : int }

type budget = { allowed : int; mutable remaining : int }

let make_budget allowed =
  if allowed < 0 then invalid_arg "runtime fuel must be nonnegative";
  { allowed; remaining = allowed }

let used budget = budget.allowed - budget.remaining

(* Runtime evaluation is explicitly left-to-right call-by-value. In
   particular, lambda and type-lambda bodies remain unevaluated until called. *)
let eval_with_fuel fuel term =
  let budget = make_budget fuel in
  let rec evaluate term =
    if budget.remaining <= 0 then
      raise (Fuel_exhausted { allowed = budget.allowed; consumed = used budget });
    budget.remaining <- budget.remaining - 1;
    match term with
    | Var _ as value -> value
    | Lam _ as value -> value
    | TyLam _ as value -> value
    | App (fn, argument) ->
        let fn_value = evaluate fn in
        let argument_value = evaluate argument in
        (match fn_value with
         | Lam (name, _, body) -> evaluate (Calculus.subst_term name argument_value body)
         | _ -> App (fn_value, argument_value))
    | TyApp (fn, argument) ->
        (match evaluate fn with
         | TyLam (name, _, body) -> evaluate (Calculus.subst_term_ty name argument body)
         | fn_value -> TyApp (fn_value, argument))
    | Fold (family, index, payload) ->
        Fold (family, index, evaluate payload)
    | Unfold (family, index, value) ->
        (match evaluate value with
         | Fold (fold_family, fold_index, payload)
             when Calculus.type_equal family fold_family &&
                  Calculus.type_equal index fold_index -> evaluate payload
         | evaluated -> Unfold (family, index, evaluated))
  in
  evaluate term
