open Syntax

let true_term = Parser.parse
  "(tlam (C *) (lam (yes C) (lam (no C) yes)))"
let false_term = Parser.parse
  "(tlam (C *) (lam (yes C) (lam (no C) no)))"

let parse source =
  let rec literals = function
    | EAtom "true" -> true_term
    | EAtom "false" -> false_term
    | EList forms -> EList (List.map literals forms)
    | expression -> expression
  in
  literals (Parser.parse source)

let assert_type label expected (result : Surface_expansion.contextual_result) =
  if not (Calculus.type_equal result.Surface_expansion.result_type expected) then
    failwith (label ^ ": inferred " ^
      string_of_ty result.Surface_expansion.result_type ^ ", expected " ^
      string_of_ty expected);
  if not result.Surface_expansion.used_surface_extension then
    failwith (label ^ ": surface extension was not dispatched")

let () =
  let session = Surface_expansion.create_session () in
  let saw_expected_type = ref false in
  Surface_expansion.register_surface_extension session "choose"
    (fun ~fuel:_ ~label:_ ~expected_type -> function
      | EList [EAtom "choose"; condition; yes; no] ->
          saw_expected_type := Option.is_some expected_type || !saw_expected_type;
          Some (EList [EAtom "if"; condition; yes; no])
      | _ -> None);
  let choose = parse "(choose true true false)" in
  let compile ?expected label source =
    Surface_expansion.compile_contextual session ?expected_type:expected
      label source
  in
  ignore (assert_type "top-level" Typed_exp.bool_ty
    (compile ~expected:Typed_exp.bool_ty "top-level" choose));
  ignore (assert_type "application argument" Typed_exp.bool_ty
    (compile ~expected:Typed_exp.bool_ty "application-argument"
      (parse "(app (lam (f (forall (C *) (-> C (-> C C)))) f) (choose true true false))")));
  if not !saw_expected_type then
    failwith "application domain did not supply the extension's expected type";
  ignore (assert_type "lambda body" (Arrow (Typed_exp.bool_ty, Typed_exp.bool_ty))
    (compile "lambda-body"
      (parse "(lam (flag (forall (C *) (-> C (-> C C)))) (choose flag true false))")));
  let polymorphic_identity =
    "(tlam (A *) (lam (x A) x))" in
  ignore (assert_type "type-lambda body"
    (Forall ("A", Star, Arrow (TVar "A", TVar "A")))
    (compile "type-lambda-body"
      (parse "(tlam (A *) (lam (x A) (choose true x x)))")));
  let higher_kind = parse
    ("(tapp (tlam (F (* -> *)) (choose true " ^ polymorphic_identity ^ " " ^
       polymorphic_identity ^ ")) (tlam (A *) A))") in
  ignore (assert_type "higher-kinded type application"
    (Forall ("A", Star, Arrow (TVar "A", TVar "A")))
    (compile "type-application" higher_kind));
  let identity_family = "(tlam (R (* -> *)) (tlam (Index *) Index))" in
  let folded = "(fold " ^ identity_family ^ " " ^
      "(forall (C *) (-> C (-> C C))) (choose true true false))" in
  ignore (assert_type "fold payload"
    (TMu (Parser.ty (parse identity_family), Typed_exp.bool_ty))
    (compile "fold-payload" (parse folded)));
  let unfolded = "(unfold " ^ identity_family ^ " " ^
      "(forall (C *) (-> C (-> C C))) " ^ folded ^ ")" in
  ignore (assert_type "unfold payload" Typed_exp.bool_ty
    (compile "unfold-payload" (parse unfolded)));
  ignore (assert_type "fix operand" Typed_exp.bool_ty
    (compile "fix-operand"
      (parse "(fix (forall (C *) (-> C (-> C C))) (choose true (lam (x (forall (C *) (-> C (-> C C)))) x) (lam (y (forall (C *) (-> C (-> C C)))) y)))")));
  let arbitrary_let_body =
    "(let (bound (forall (C *) (-> C (-> C C))) true) " ^
    "(app (lam (argument (forall (C *) (-> C (-> C C)))) " ^
    "(choose argument true false)) bound))" in
  ignore (assert_type "arbitrary let body" Typed_exp.bool_ty
    (compile "arbitrary-let-body" (parse arbitrary_let_body)));
  if not !saw_expected_type then
    failwith "let annotation did not supply an expected type to its rhs extension";
  print_endline "Contextual extension passed at top level, application, lambda and type-lambda bodies, type application, fold/unfold, fix, and an arbitrary let body."
