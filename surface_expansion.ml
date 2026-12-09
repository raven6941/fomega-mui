open Syntax
open Typed_exp

exception Expansion_fuel_exhausted

type verified_expansion = {
  form : string;
  core_program : term;
  result_type : ty;
  object_expansion : term;
}

let eval_expansion fuel term =
  try Calculus.eval_with_fuel fuel term with
  | Calculus.Evaluation_fuel_exhausted -> raise Expansion_fuel_exhausted

(* The object-language expander produces an Exp value. Until an object-language
   unquoter is available, this bootstrap bridge checks that value against the
   host's known let desugaring and returns that core term for execution. *)
let expand_let ?(fuel = 1_000_000) label syntax =
  let host_expansion = Parser.term syntax in
  let binder, annotation, rhs_syntax, body_syntax =
    match syntax with
    | EList [EAtom "let"; EList [EAtom binder; annotation; rhs]; body] ->
        binder, annotation, rhs, body
    | _ -> failwith (label ^ ": expected a let binding")
  in
  let a = Parser.ty annotation in
  let rhs = Parser.term rhs_syntax in
  let rhs_ty = Calculus.type_of [] [] rhs in
  if not (Calculus.type_equal a rhs_ty) then
    failwith (label ^ ": annotation disagrees with rhs type");
  let b, continuation = match body_syntax with
    | EAtom name when name = binder ->
        a, TyLam ("V", kstarfun,
          Lam ("let-bound", pexp_ty (TVar "V") a, Var "let-bound"))
    | EList [EAtom "app"; EAtom fn; arg_syntax] when fn = binder ->
        (match Calculus.normalize rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let arg = Parser.term arg_syntax in
             let arg_actual = Calculus.type_of [] [] arg in
             if not (Calculus.type_equal arg_ty arg_actual) then
               failwith (label ^ ": let body argument has the wrong type");
             let arg_repr = quote_exp arg in
             result_ty,
             TyLam ("V", kstarfun,
               Lam ("let-function", pexp_ty (TVar "V") a,
                 make_app (TVar "V") arg_ty result_ty (Var "let-function")
                   (TyApp (arg_repr, TVar "V"))))
         | _ -> ignore (Calculus.type_of [] [] host_expansion);
             failwith (label ^ ": application body requires a function rhs"))
    | EList [EAtom "lam"; EList [EAtom y; y_annotation];
        EList [EAtom "app"; EAtom fn; EAtom argument]]
      when fn = binder && argument = y ->
        (match Calculus.normalize rhs_ty with
         | Arrow (arg_ty, result_ty) ->
             let y_ty = Parser.ty y_annotation in
             if not (Calculus.type_equal y_ty arg_ty) then
               failwith (label ^ ": lambda parameter type disagrees with let function");
             Arrow (y_ty, result_ty),
             TyLam ("V", kstarfun,
               Lam ("let-function", pexp_ty (TVar "V") a,
                 make_abs (TVar "V") y_ty result_ty
                   (Lam (y, pexp_ty (TVar "V") y_ty,
                     make_app (TVar "V") arg_ty result_ty
                       (Var "let-function") (Var y)))))
         | _ -> ignore (Calculus.type_of [] [] host_expansion);
             failwith (label ^ ": lambda application body requires a function rhs"))
    | EList [EAtom "lam"; EList [EAtom y; y_annotation]; EAtom body]
      when y = binder && body = y ->
        let y_ty = Parser.ty y_annotation in
        Arrow (y_ty, y_ty),
        TyLam ("V", kstarfun,
          Lam ("shadowed-let", pexp_ty (TVar "V") a,
            make_abs (TVar "V") y_ty y_ty
              (Lam (y, pexp_ty (TVar "V") y_ty, Var y))))
    | _ -> failwith (label ^ ": unsupported let body in this bootstrap bridge")
  in
  let rhs_repr = quote_exp rhs in
  let object_syntax =
    apps (TyApp (TyApp (make_let_syntax, a), b)) [rhs_repr; continuation]
  in
  let object_expansion =
    App (TyApp (TyApp (expand_let_syntax, a), b), object_syntax)
  in
  let object_type = Calculus.type_of [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty b)) then
    failwith (label ^ ": object-language macro changed the result type");
  let expected_repr = quote_exp host_expansion in
  if not (quotation_alpha_equal (eval_expansion fuel object_expansion)
      (eval_expansion fuel expected_repr)) then
    failwith (label ^ ": object-language expansion disagrees with host desugaring");
  let actual_type = Calculus.type_of [] [] host_expansion in
  if not (Calculus.type_equal actual_type b) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form = "let"; core_program = host_expansion; result_type = b; object_expansion }

let supported_body binder = function
  | EAtom name when name = binder -> true
  | EList [EAtom "app"; EAtom fn; _] when fn = binder -> true
  | EList [EAtom "lam"; EList [EAtom y; _];
      EList [EAtom "app"; EAtom fn; EAtom argument]]
    when fn = binder && argument = y -> true
  | EList [EAtom "lam"; EList [EAtom y; _]; EAtom body]
    when y = binder && body = y -> true
  | _ -> false

let try_expand_let ?(fuel = 1_000_000) label syntax =
  match syntax with
  | EList [EAtom "let"; EList [EAtom binder; _; _]; body]
    when supported_body binder body -> Some (expand_let ~fuel label syntax)
  | _ -> None

let verified_result ?(fuel = 1_000_000) label form core_program result_type object_expansion =
  let object_type = Calculus.type_of [] [] object_expansion in
  if not (Calculus.type_equal object_type (exp_ty result_type)) then
    failwith (label ^ ": object-language expansion changed its result type");
  let expected = quote_exp core_program in
  if not (quotation_alpha_equal (eval_expansion fuel object_expansion)
      (eval_expansion fuel expected)) then
    failwith (label ^ ": object-language expansion disagrees with explicit core");
  let core_type = Calculus.type_of [] [] core_program in
  if not (Calculus.type_equal core_type result_type) then
    failwith (label ^ ": host lowering has an unexpected result type");
  { form; core_program; result_type; object_expansion }

let expand_if ?(fuel = 1_000_000) label syntax =
  let condition_syntax, yes_syntax, no_syntax = match syntax with
    | EList [EAtom "if"; condition; yes; no] -> condition, yes, no
    | _ -> failwith (label ^ ": expected an if form")
  in
  let condition = Parser.term condition_syntax in
  let yes = Parser.term yes_syntax and no = Parser.term no_syntax in
  if not (Calculus.type_equal (Calculus.type_of [] [] condition) bool_ty) then
    failwith (label ^ ": if condition must have type Bool");
  let result_type = Calculus.type_of [] [] yes in
  if not (Calculus.type_equal result_type (Calculus.type_of [] [] no)) then
    failwith (label ^ ": if branches must have the same type");
  let syntax_node =
    apps (TyApp (make_if_syntax, result_type))
      [quote_exp condition; quote_exp yes; quote_exp no]
  in
  let object_expansion = App (TyApp (expand_if_syntax, result_type), syntax_node) in
  let core_program = App (App (TyApp (condition, result_type), yes), no) in
  verified_result ~fuel label "if" core_program result_type object_expansion

let expand_when ?(fuel = 1_000_000) label syntax =
  let condition_syntax, body_syntax = match syntax with
    | EList [EAtom "when"; condition; body] -> condition, body
    | _ -> failwith (label ^ ": expected a when form")
  in
  let condition = Parser.term condition_syntax and body = Parser.term body_syntax in
  if not (Calculus.type_equal (Calculus.type_of [] [] condition) bool_ty) then
    failwith (label ^ ": when condition must have type Bool");
  if not (Calculus.type_equal (Calculus.type_of [] [] body) bool_ty) then
    failwith (label ^ ": when body must have type Bool");
  let object_expansion = apps when_expander [quote_exp condition; quote_exp body] in
  let core_program = App (App (TyApp (condition, bool_ty), body), bool_term false) in
  verified_result ~fuel label "when" core_program bool_ty object_expansion

let try_expand ?(fuel = 1_000_000) label syntax =
  match syntax with
  | EList (EAtom "let" :: _) -> try_expand_let ~fuel label syntax
  | EList (EAtom "if" :: _) -> Some (expand_if ~fuel label syntax)
  | EList (EAtom "when" :: _) -> Some (expand_when ~fuel label syntax)
  | _ -> None
