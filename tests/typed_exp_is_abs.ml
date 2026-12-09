open Syntax
open Typed_exp

let () =
  let session = Surface_expansion.create_session () in
  let check label term =
    try Calculus.type_of [] [] term with
    | Calculus.Error message -> prerr_endline (label ^ ": " ^ message); exit 1
  in
  let base = bool_ty in
  let fn_type = arrow base base in
  List.iter (fun kind ->
    if Calculus.kind_of [] (kind_inhabitant kind) <> kind then
      failwith ("kind inhabitant has the wrong kind for " ^ string_of_kind kind))
    [Star; kstarfun; KArrow (kstarfun, kstarfun); KArrow (kmuop, Star)];
  ignore (check "Church pair constructor" pair_constructor);
  ignore (check "Church pair first projection" (pair_project true));
  ignore (check "Church pair second projection" (pair_project false));
  let pair_value =
    apps (tyapps pair_constructor [base; base]) [bool_term true; bool_term false]
  in
  let first_value = App (tyapps (pair_project true) [base; base], pair_value) in
  let second_value = App (tyapps (pair_project false) [base; base], pair_value) in
  if not (Calculus.type_equal (check "Church pair type" pair_value) (pair_ty base base)) then
    failwith "Church pair constructor has the wrong library type";
  if Quotation.quote (Calculus.eval first_value) <> Quotation.quote (bool_term true) then
    failwith "Church pair first projection returned the wrong component";
  if Quotation.quote (Calculus.eval second_value) <> Quotation.quote (bool_term false) then
    failwith "Church pair second projection returned the wrong component";
  ignore (check "iso-recursive Maybe constructor" maybe_just);
  ignore (check "iso-recursive Maybe empty constructor" maybe_nothing);
  ignore (check "iso-recursive Maybe eliminator" maybe_case);
  let some_true = App (TyApp (maybe_just, base), bool_term true) in
  let no_bool = TyApp (maybe_nothing, base) in
  if not (Calculus.type_equal (check "Maybe Just type" some_true) (maybe_ty base)) ||
     not (Calculus.type_equal (check "Maybe Nothing type" no_bool) (maybe_ty base)) then
    failwith "Maybe constructor has the wrong recursive type";
  let inspect_some = apps (tyapps maybe_case [base; bool_ty])
      [some_true; Lam ("some-payload", base, Var "some-payload"); bool_term false] in
  let inspect_none = apps (tyapps maybe_case [base; bool_ty])
      [no_bool; Lam ("none-payload", base, bool_term true); bool_term false] in
  if Quotation.quote (Calculus.eval inspect_some) <> Quotation.quote (bool_term true) then
    failwith "Maybe eliminator failed to select the Just branch";
  if Quotation.quote (Calculus.eval inspect_none) <> Quotation.quote (bool_term false) then
    failwith "Maybe eliminator failed to select the Nothing branch";
  ignore (check "recursive List empty constructor" list_nil);
  ignore (check "recursive List cons constructor" list_cons);
  ignore (check "recursive List one-layer eliminator" list_case);
  let empty_list = TyApp (list_nil, base) in
  let nonempty_list = apps (TyApp (list_cons, base))
      [bool_term true; empty_list] in
  if not (Calculus.type_equal (check "List nil type" empty_list) (list_ty base)) ||
     not (Calculus.type_equal (check "List cons type" nonempty_list) (list_ty base)) then
    failwith "List constructors have the wrong recursive type";
  let on_list_cons = Lam ("list-item", base,
    Lam ("list-rest", list_ty base, Var "list-item")) in
  let inspect_nonempty = apps (tyapps list_case [base; bool_ty])
      [nonempty_list; on_list_cons; bool_term false] in
  let inspect_empty = apps (tyapps list_case [base; bool_ty])
      [empty_list; on_list_cons; bool_term false] in
  if Quotation.quote (Calculus.eval inspect_nonempty) <>
       Quotation.quote (bool_term true) then
    failwith "List eliminator failed to expose the cons case";
  if Quotation.quote (Calculus.eval inspect_empty) <>
       Quotation.quote (bool_term false) then
    failwith "List eliminator failed to select the nil case";
  ignore (check "object-language matchTAbs" match_t_abs);
  ignore (check "object-language Exp size fold" size_exp);
  ignore (check "object-language Exp normal-form predicate" normal_form_exp);
  ignore (check "object-language matchFold" match_fold);
  ignore (check "object-language recursive weak-head evaluator" weak_head);
  ignore (check "object-language eqApp" eq_app);
  ignore (check "object-language eqSym" eq_sym);
  ignore (check "object-language eqTrans" eq_trans);
  ignore (check "object-language arrL" arr_left);
  ignore (check "object-language arrR" arr_right);
  ignore (check "object-language eqUnfold" eq_unfold);
  ignore (check "object-language recursive-body transport" transport_unfolded_pexp_term);
  ignore (check "object-language represented beta step" beta_step);
  if not (Calculus.type_equal
      (Calculus.normalize (TApp (arr_left_operator, arrow base fn_type))) base) then
    failwith "arrL type operator did not select an arrow domain";
  if not (Calculus.type_equal
      (Calculus.normalize (TApp (arr_right_operator, arrow base fn_type))) fn_type) then
    failwith "arrR type operator did not select an arrow codomain";
  let arr_l_refl = apps (tyapps arr_left [base; fn_type; base; fn_type])
      [refl (arrow base fn_type)] in
  let arr_r_refl = apps (tyapps arr_right [base; fn_type; base; fn_type])
      [refl (arrow base fn_type)] in
  let trans_refl =
    apps (tyapps eq_trans [base; base; base]) [refl base; refl base]
  in
  if not (Calculus.type_equal
      (Calculus.type_of [] [] arr_l_refl)
      (Calculus.type_of [] [] (refl base))) then
    failwith "arrL did not produce evidence at the projected domain equality";
  if not (Calculus.type_equal
      (Calculus.type_of [] [] arr_r_refl)
      (Calculus.type_of [] [] (refl fn_type))) then
    failwith "arrR did not produce evidence at the projected codomain equality";
  if not (Calculus.type_equal (Calculus.type_of [] [] trans_refl)
      (Calculus.type_of [] [] (refl base))) then
    failwith "eqTrans did not produce evidence at the composed equality index";
  ignore (check "object-language matchExp" match_exp);
  ignore (check "object-language matchAbs" match_abs);
  ignore (check "object-language typed let" let_exp);
  ignore (check "object-language typed application elaborator" typed_apply_exp);
  ignore (check "object-language let syntax constructor" make_let_syntax);
  ignore (check "object-language let syntax expander" expand_let_syntax);
  ignore (check "object-language conditional expander" if_exp);
  ignore (check "object-language conditional syntax constructor" make_if_syntax);
  ignore (check "object-language conditional syntax expander" expand_if_syntax);
  ignore (check "object-language when expander composed from if" when_expander);
  let source_identity = Lam ("apply-source-x", bool_ty, Var "apply-source-x") in
  let source_true = bool_term true in
  let forged_quote_index_rejected =
    try
      ensure_exp_index [] bool_ty (quote_exp source_identity);
      false
    with Failure message ->
      message = "quotation produced an Exp value at the wrong type index"
  in
  if not forged_quote_index_rejected then
    failwith "quotation index guard accepted a representation at the wrong index";
  let open_source_context = ["open-function", fn_type] in
  let open_source_term =
    Lam ("open-argument", base,
      App (Var "open-function", Var "open-argument"))
  in
  let open_quotation = quote_exp_in_context open_source_context open_source_term in
  let open_quotation_type = exp_in_context_ty open_source_context fn_type in
  if not (Calculus.type_equal open_quotation_type
      (check "open typed quotation" open_quotation)) then
    failwith "open quotation has an unexpected context or result index";
  let open_variable_family = constant_op bool_ty in
  let open_quotation_body =
    App (TyApp (open_quotation, open_variable_family), bool_term true)
  in
  let open_quotation_classification =
    is_abs_at open_variable_family fn_type open_quotation_body
  in
  if Calculus.eval open_quotation_classification <> bool_term true then
    failwith "object-language isAbs failed on a contextual open-term quotation";
  let typed_application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
      [quote_exp source_identity; quote_exp source_true] in
  if not (Calculus.type_equal (check "typed application expansion" typed_application)
      (exp_ty bool_ty)) then
    failwith "typed application elaborator changed the result index";
  let expected_application = quote_exp (App (source_identity, source_true)) in
  if not (quotation_alpha_equal (Calculus.eval typed_application)
      (Calculus.eval expected_application)) then
    failwith "typed application elaborator emitted the wrong represented application";
  let ill_typed_application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
      [quote_exp source_identity; quote_exp source_identity] in
  let rejected_wrong_index =
    try ignore (Calculus.type_of [] [] ill_typed_application); false
    with Calculus.Error _ -> true
  in
  if not rejected_wrong_index then
    failwith "typed application elaborator accepted an argument at the wrong index";
  let read_file path =
    let channel = open_in path in
    let contents = really_input_string channel (in_channel_length channel) in
    close_in channel;
    contents
  in
  let run_surface_let path =
    let syntax = Parser.parse (read_file path) in
    let result = Surface_expansion.expand_let session path syntax in
    if not (Calculus.type_equal
        (Calculus.type_of [] [] result.Surface_expansion.object_expansion)
        (exp_ty result.Surface_expansion.result_type)) then
      failwith (path ^ ": expansion result did not retain its Exp index");
    ignore (check (path ^ " host-lowered program") result.Surface_expansion.core_program)
  in
  run_surface_let "examples/let-identity.fw";
  let let_boolean = Surface_expansion.expand_let session "examples/let-bool.fw"
      (Parser.parse (read_file "examples/let-bool.fw")) in
  if Surface_expansion.execute_object_boolean ~fuel:1_000_000
      let_boolean.Surface_expansion.result_type let_boolean.Surface_expansion.object_expansion
      <> Some (bool_term true) then
    failwith "object-language execution did not decode the let expansion's Boolean result";
  let let_boolean_identity = Surface_expansion.expand_let session
      "examples/let-bool-identity.fw"
      (Parser.parse (read_file "examples/let-bool-identity.fw")) in
  let apply_generated_identity value =
    apps (tyapps typed_apply_exp [bool_ty; bool_ty])
      [let_boolean_identity.Surface_expansion.object_expansion; quote_exp value]
  in
  List.iter (fun (label, input, expected) ->
    let represented_application = apply_generated_identity input in
    if not (Calculus.type_equal (check label represented_application) (exp_ty bool_ty)) then
      failwith (label ^ ": object application of generated Exp had the wrong result index");
    if Surface_expansion.execute_object_boolean ~fuel:1_000_000 bool_ty
        represented_application <> Some expected then
      failwith (label ^ ": object evaluator failed after applying generated function Exp")
  ) ["generated identity on true", bool_term true, bool_term true;
     "generated identity on false", bool_term false, bool_term false];
  let apply_represented a b function_exp argument_exp =
    apps (tyapps typed_apply_exp [a; b]) [function_exp; argument_exp]
  in
  let pair_type = pair_ty bool_ty bool_ty in
  let represented_pair = quote_exp pair_value in
  let represented_first_projection =
    quote_exp (tyapps (pair_project true) [bool_ty; bool_ty]) in
  let represented_first = apply_represented pair_type bool_ty
      represented_first_projection represented_pair in
  if not (Calculus.type_equal (check "represented pair projection" represented_first)
      (exp_ty bool_ty)) ||
     Surface_expansion.execute_object_boolean ~fuel:1_000_000 bool_ty represented_first
       <> Some (bool_term true) then
    failwith "generated pair did not compose with a typed represented consumer";
  run_surface_let "examples/let-apply.fw";
  run_surface_let "examples/let-lambda-call.fw";
  run_surface_let "examples/let-lambda-apply.fw";
  let run_surface_if path =
    let syntax = Parser.parse (read_file path) in
    let result = Surface_expansion.expand_if session path syntax in
    if not (Calculus.type_equal
        (Calculus.type_of [] [] result.Surface_expansion.object_expansion)
        (exp_ty result.Surface_expansion.result_type)) then
      failwith (path ^ ": expansion result did not retain its Exp index");
    let expected = if path = "examples/if-true.fw" then
        bool_term true else bool_term false in
    if path = "examples/if-true.fw" then
      Surface_expansion.verify_object_evaluation ~fuel:1_000_000 path
        result.Surface_expansion.core_program result.Surface_expansion.result_type
        result.Surface_expansion.object_expansion;
    let object_result = Surface_expansion.execute_object_boolean
        ~fuel:1_000_000 result.Surface_expansion.result_type
        result.Surface_expansion.object_expansion in
    if object_result <> Some expected then
      failwith (path ^ ": checked Boolean decoder disagrees with the expected branch");
    if not (Quotation.quote
        (Calculus.eval result.Surface_expansion.core_program) =
        Quotation.quote (Calculus.eval expected)) then
      failwith (path ^ ": explicit conditional core evaluates incorrectly")
  in
  run_surface_if "examples/if-true.fw";
  let under_lambda_syntax = Parser.parse (read_file "examples/if-under-lambda.fw") in
  let under_lambda = Surface_expansion.expand_if_under_lambda session
      "if-under-lambda" under_lambda_syntax in
  let function_ty = Arrow (bool_ty, bool_ty) in
  if not (Calculus.type_equal under_lambda.Surface_expansion.result_type function_ty) ||
     not (Calculus.type_equal
       (check "if expansion beneath lambda" under_lambda.Surface_expansion.object_expansion)
       (exp_ty function_ty)) then
    failwith "if expansion beneath lambda lost its function type index";
  List.iter (fun (input, expected) ->
    let application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
        [under_lambda.Surface_expansion.object_expansion; quote_exp input] in
    if Surface_expansion.execute_object_boolean ~fuel:1_000_000 bool_ty application
        <> Some expected then
      failwith "open PExp conditional did not preserve its bound variable")
    [bool_term true, bool_term true; bool_term false, bool_term false];
  let under_when_syntax = Parser.parse (read_file "examples/when-under-lambda.fw") in
  let under_when = Surface_expansion.expand_when_under_lambda session
      "when-under-lambda" under_when_syntax in
  if not (Calculus.type_equal under_when.Surface_expansion.result_type function_ty) ||
     not (Calculus.type_equal
       (check "when expansion beneath lambda" under_when.Surface_expansion.object_expansion)
       (exp_ty function_ty)) then
    failwith "when expansion beneath lambda lost its function type index";
  List.iter (fun (input, expected) ->
    let application = apps (tyapps typed_apply_exp [bool_ty; bool_ty])
        [under_when.Surface_expansion.object_expansion; quote_exp input] in
    if Surface_expansion.execute_object_boolean ~fuel:1_000_000 bool_ty application
        <> Some expected then
      failwith "composed open PExp when did not preserve its bound variable")
    [bool_term true, bool_term true; bool_term false, bool_term false];
  let compiled_when, compiled_when_ty, when_expanded =
    Surface_expansion.compile_closed session "when-under-lambda" under_when_syntax in
  if not when_expanded || not (Calculus.type_equal compiled_when_ty function_ty) ||
     not (quotation_alpha_equal (quote_exp compiled_when)
       (quote_exp under_when.Surface_expansion.core_program)) then
    failwith "surface compilation did not dispatch the binder-aware when expander";
  let run_nested_open_demo path cases =
    let syntax = Parser.parse (read_file path) in
    let result = Surface_expansion.expand_open_surface_under_lambda session path syntax in
    let expected_type = Arrow (bool_ty, Arrow (bool_ty, bool_ty)) in
    if not (Calculus.type_equal result.Surface_expansion.result_type expected_type) ||
       not (Calculus.type_equal
         (check (path ^ " object expansion") result.Surface_expansion.object_expansion)
         (exp_ty expected_type)) then
      failwith (path ^ ": nested open expansion has the wrong result index");
    List.iter (fun (first, second, expected) ->
      let apply_bool result_ty expression input =
        apps (tyapps typed_apply_exp [bool_ty; result_ty])
          [expression; quote_exp input]
      in
      let once = apply_bool (Arrow (bool_ty, bool_ty))
          result.Surface_expansion.object_expansion first in
      let twice = apply_bool bool_ty once second in
      if Surface_expansion.execute_object_boolean ~fuel:1_000_000 bool_ty twice
          <> Some expected then
        failwith (path ^ ": nested open extension produced the wrong Boolean result"))
      cases
  in
  run_nested_open_demo "examples/nested-open-if.fw"
    [bool_term true, bool_term false, bool_term true;
     bool_term false, bool_term false, bool_term false];
  run_nested_open_demo "examples/nested-open-when.fw"
    [bool_term true, bool_term true, bool_term true;
     bool_term true, bool_term false, bool_term false;
     bool_term false, bool_term true, bool_term false];
  run_nested_open_demo "examples/nested-open-let.fw"
    [bool_term true, bool_term true, bool_term true;
     bool_term true, bool_term false, bool_term false;
     bool_term false, bool_term true, bool_term false];
  let compiled_open, compiled_open_ty, open_expanded =
    Surface_expansion.compile_closed session "if-under-lambda" under_lambda_syntax in
  if not open_expanded || not (Calculus.type_equal compiled_open_ty function_ty) ||
     not (quotation_alpha_equal (quote_exp compiled_open)
       (quote_exp under_lambda.Surface_expansion.core_program)) then
    failwith "surface compilation did not dispatch the binder-aware if expander";
  let choose_received_expected_type = ref false in
  Surface_expansion.register_extension session "choose"
    (fun ~fuel ~label ~expected_type syntax ->
      choose_received_expected_type := Option.is_some expected_type;
      match syntax with
      | EList (EAtom "choose" :: condition :: yes :: no :: []) ->
          let conditional = EList [EAtom "if"; condition; yes; no] in
          let result = Surface_expansion.expand_if session ~fuel ?expected_type label conditional in
          Some { result with Surface_expansion.form = "choose" }
      | _ -> None);
  let isolated_session = Surface_expansion.create_session () in
  if not (Surface_expansion.registered_extension session "choose") ||
     Surface_expansion.registered_extension isolated_session "choose" then
    failwith "surface extension registration leaked across compilation sessions";
  let choose_syntax = match Parser.parse (read_file "examples/if-true.fw") with
    | EList (_ :: operands) -> EList (EAtom "choose" :: operands)
    | _ -> failwith "expected an if example to derive registered choose syntax"
  in
  let registered_expansion = Surface_expansion.try_expand session "registered-choose" choose_syntax in
  if Surface_expansion.try_expand isolated_session "isolated-choose" choose_syntax <> None then
    failwith "surface extension dispatched in a session where it was not registered";
  (match registered_expansion with
   | Some result ->
       if result.Surface_expansion.form <> "choose" ||
          Surface_expansion.execute_object_boolean ~fuel:1_000_000
            result.Surface_expansion.result_type result.Surface_expansion.object_expansion
            <> Some (bool_term true) then
         failwith "registered extension did not dispatch through the object-language if expander"
   | None -> failwith "registered extension was not dispatched");
  let compiled_choose, choose_type, choose_expanded =
    Surface_expansion.compile_closed session ~expected_type:bool_ty
      "registered-choose" choose_syntax in
  if not choose_expanded || not (Calculus.type_equal choose_type bool_ty) ||
     Calculus.eval compiled_choose <> bool_term true ||
     not !choose_received_expected_type then
    failwith "registered extension did not compile through the common surface bridge";
  let bool_type_syntax = EList [EAtom "forall"; EList [EAtom "C"; EAtom "*"];
      EList [EAtom "->"; EAtom "C"; EList [EAtom "->"; EAtom "C"; EAtom "C"]]] in
  let function_type_syntax = EList [EAtom "->"; bool_type_syntax; bool_type_syntax] in
  let nested_choose lambda_type =
    EList [EAtom "app";
      EList [EAtom "lam"; EList [EAtom "nested-argument"; lambda_type]; EAtom "nested-argument"];
      choose_syntax]
  in
  choose_received_expected_type := false;
  let nested_core, nested_type, nested_expanded =
    Surface_expansion.compile_closed session ~expected_type:bool_ty
      "nested-registered-choose" (nested_choose bool_type_syntax) in
  if not nested_expanded || not (Calculus.type_equal nested_type bool_ty) ||
     not !choose_received_expected_type || Calculus.eval nested_core <> bool_term true then
    failwith "expected type did not propagate through an application to a nested extension";
  let rejects_nested_expected_type =
    try
      ignore (Surface_expansion.compile_closed session ~expected_type:(arrow bool_ty bool_ty)
        "nested-registered-choose-wrong-type" (nested_choose function_type_syntax));
      false
    with Failure _ -> true
  in
  if not rejects_nested_expected_type then
    failwith "nested extension did not reject an incompatible expected argument type";
  choose_received_expected_type := false;
  let let_rhs_choose = EList [EAtom "let";
      EList [EAtom "bound-choice"; bool_type_syntax; choose_syntax];
      EAtom "bound-choice"] in
  (match Surface_expansion.try_expand session "let-rhs-expected" let_rhs_choose with
   | Some result ->
       if not !choose_received_expected_type ||
          Surface_expansion.execute_object_boolean ~fuel:1_000_000
            result.Surface_expansion.result_type result.Surface_expansion.object_expansion
            <> Some (bool_term true) then
         failwith "let annotation did not reach its registered rhs extension"
   | None -> failwith "let rhs extension was not dispatched");
  choose_received_expected_type := false;
  let identity_bool = EList [EAtom "lam";
      EList [EAtom "identity-bool"; bool_type_syntax]; EAtom "identity-bool"] in
  let let_argument_choose = EList [EAtom "let";
      EList [EAtom "boolean-function"; function_type_syntax; identity_bool];
      EList [EAtom "app"; EAtom "boolean-function"; choose_syntax]] in
  (match Surface_expansion.try_expand session "let-argument-expected" let_argument_choose with
   | Some result ->
       if not !choose_received_expected_type ||
          Surface_expansion.execute_object_boolean ~fuel:1_000_000
            result.Surface_expansion.result_type result.Surface_expansion.object_expansion
            <> Some (bool_term true) then
         failwith "let function domain did not reach its registered argument extension"
   | None -> failwith "let argument extension was not dispatched");
  let rejects_wrong_expected_type =
    try
      ignore (Surface_expansion.compile_closed session ~expected_type:fn_type
        "registered-choose-wrong-expected" choose_syntax);
      false
    with Failure message ->
      let prefix = "registered-choose-wrong-expected: " in
      String.length message >= String.length prefix &&
      String.sub message 0 (String.length prefix) = prefix
  in
  if not rejects_wrong_expected_type then
    failwith "registered extension ignored an incompatible expected type";
  Surface_expansion.register_extension session "bad-choice"
    (fun ~fuel:_ ~label:_ ~expected_type:_ _syntax ->
      Some { Surface_expansion.form = "bad-choice";
        core_program = bool_term true; result_type = bool_ty;
        object_expansion = quote_exp (bool_term false) });
  let rejects_unchecked_extension =
    try ignore (Surface_expansion.try_expand session "bad-choice" (EList [EAtom "bad-choice"])); false
    with Failure message ->
      message = "bad-choice: extension Exp disagrees with its checked core program"
  in
  if not rejects_unchecked_extension then
    failwith "extension registry accepted an Exp result that disagrees with its core term";
  let conditional_result =
    Surface_expansion.expand_if session "examples/if-true.fw"
      (Parser.parse (read_file "examples/if-true.fw"))
  in
  let rejects_wrong_object_result =
    try
      Surface_expansion.verify_object_evaluation ~fuel:1_000_000
        "wrong-object-result" conditional_result.Surface_expansion.core_program
        conditional_result.Surface_expansion.result_type (quote_exp (bool_term false));
      false
    with Failure message ->
      message = "wrong-object-result: object-language Exp evaluation disagrees with host weak-head evaluation"
  in
  if not rejects_wrong_object_result then
    failwith "object-language Exp evaluator failed to reject a mismatched result";
  run_surface_if "examples/if-false.fw";
  let run_surface_when path =
    let syntax = Parser.parse (read_file path) in
    let result = Surface_expansion.expand_when session path syntax in
    if not (Calculus.type_equal
        (Calculus.type_of [] [] result.Surface_expansion.object_expansion)
        (exp_ty result.Surface_expansion.result_type)) then
      failwith (path ^ ": expansion result did not retain its Exp index");
    let expected = if path = "examples/when-true.fw" then
        bool_term true else bool_term false in
    if not (Quotation.quote
        (Calculus.eval result.Surface_expansion.core_program) =
        Quotation.quote (Calculus.eval expected)) then
      failwith (path ^ ": when core evaluates incorrectly")
  in
  run_surface_when "examples/when-true.fw";
  run_surface_when "examples/when-false.fw";
  let rejects_bad_if path expected =
    try run_surface_if path; false with Failure message -> message = path ^ expected
  in
  if not (rejects_bad_if "examples/bad-if-condition.fw"
      ": if condition must have type Bool") then
    failwith "conditional bridge accepted a non-boolean condition";
  if not (rejects_bad_if "examples/bad-if-branches.fw"
      ": if branches must have the same type") then
    failwith "conditional bridge accepted branches with different types";
  let rejected_bad_let =
    try
      run_surface_let "examples/bad-let-application.fw";
      false
    with Calculus.Error message ->
      message = "application expects a function"
  in
  if not rejected_bad_let then
    failwith "typed let bridge accepted an application of a non-function binding";
  let v_bool = TLam ("X", Star, bool_ty) in
  let check_weak_head_retains label a represented =
    let evaluated =
      Calculus.eval_weak_head
        (App (TyApp (TyApp (weak_head_program, v_bool), a), represented))
    in
    let expected = Calculus.eval_weak_head represented in
    if not (quotation_alpha_equal evaluated expected) then
      failwith ("weakHeadV changed a retained " ^ label ^ " node")
  in
  let weak_variable = make_var v_bool base (bool_term true) in
  let weak_abstraction =
    make_abs v_bool base base
      (Lam ("weak-retained-x", pexp_ty v_bool base, Var "weak-retained-x"))
  in
  let weak_poly_type = Forall ("WeakTypeX", Star, fn_type) in
  let weak_type_abstraction =
    make_tabs v_bool weak_poly_type
      (is_all_term weak_poly_type)
      (strip_all_term weak_poly_type)
      (under_all_term weak_poly_type)
      (TyLam ("WeakTypeX", Star,
        make_var v_bool fn_type (bool_term true)))
  in
  let weak_fold_family =
    TLam ("WeakFoldArg", kstarfun,
      TLam ("WeakFoldIndex", Star, fn_type))
  in
  let weak_fold =
    make_fold v_bool weak_fold_family base
      (make_var v_bool fn_type (bool_term true))
  in
  check_weak_head_retains "variable" base weak_variable;
  check_weak_head_retains "abstraction" fn_type weak_abstraction;
  check_weak_head_retains "type abstraction" weak_poly_type weak_type_abstraction;
  check_weak_head_retains "fold" (TMu (weak_fold_family, base)) weak_fold;
  let weak_neutral_fn = make_var v_bool fn_type (bool_term true) in
  let weak_neutral_arg = make_var v_bool base (bool_term false) in
  let weak_neutral_application =
    make_app v_bool base base weak_neutral_fn weak_neutral_arg
  in
  let weak_neutral_result =
    Calculus.eval_weak_head
      (App
        (TyApp (TyApp (weak_head_program, v_bool), base),
          weak_neutral_application))
  in
  if Calculus.eval_weak_head
       (is_app_at v_bool base weak_neutral_result) <> bool_term true then
    failwith "weakHeadV did not preserve a non-redex application";
  let poly_type = Forall ("PolyX", Star, fn_type) in
  if Calculus.type_equal
       (Forall ("X", Star, TVar "B")) (Forall ("B", Star, TVar "B")) then
    failwith "alpha-equivalence confused a free variable with a bound variable";
  if not (Calculus.type_equal
       (Forall ("X", Star, Forall ("X", Star, TVar "X")))
       (Forall ("A", Star, Forall ("B", Star, TVar "B")))) then
    failwith "alpha-equivalence failed under nested shadowing";
  if Calculus.kind_of [] (TApp (TMuOp, pexp_f v_bool)) <> kstarfun then
    failwith "mu type-family operator has an unexpected kind";
  let source_identity = Lam ("SourceX", base, Var "SourceX") in
  let quoted_identity = quote_exp source_identity in
  let source_identity_ty = Calculus.type_of [] [] source_identity in
  if not (Calculus.type_equal (exp_ty source_identity_ty)
      (check "quoted term abstraction" quoted_identity)) then
    failwith "quotation changed the term-abstraction type";
  if Calculus.eval (apps (TyApp (is_abs, source_identity_ty)) [quoted_identity])
     <> bool_term true then
    failwith "quoted term abstraction was not recognized by isAbs";
  let source_true = bool_term true in
  let quoted_true = quote_exp source_true in
  let represented_identity_application =
    quote_exp (App (source_identity, source_true))
  in
  let weak_identity_application =
    App (TyApp (weak_head, base), represented_identity_application)
  in
  if not (Calculus.type_equal (check "weak-head identity result" weak_identity_application)
      (exp_ty base)) then
    failwith "weak-head evaluation changed the application result index";
  let weak_identity_result = Calculus.eval_weak_head weak_identity_application in
  let classify_exp a represented = apps (TyApp (is_abs, a)) [represented] in
  if Calculus.eval_weak_head (classify_exp base weak_identity_result) <> bool_term true then
    failwith "weak-head evaluator did not expose the returned type abstraction";
  if Calculus.eval_weak_head (classify_exp base represented_identity_application) <> bool_term false then
    failwith "weak-head evaluator input was not an application representation";
  let represented_type_abstraction =
    TyLam ("V", kstarfun,
      make_tabs (TVar "V") poly_type (is_all_term poly_type)
        (strip_all_term poly_type) (under_all_term poly_type)
        (TyLam ("PolyX", Star, identity_repr (TVar "V") base)))
  in
  let tabs_handler = Lam ("tabs-isAll", is_all_ty poly_type,
    Lam ("tabs-strip", strip_all_ty poly_type,
      Lam ("tabs-under", under_all_ty poly_type,
        Lam ("tabs-body", all_ty id_op (pexp_family v_bool) poly_type,
          bool_term true))))
  in
  let match_tabs = apps
      (tyapps match_t_abs [v_bool; poly_type; bool_ty])
      [TyApp (represented_type_abstraction, v_bool); bool_term false; tabs_handler]
  in
  if Calculus.eval_weak_head match_tabs <> bool_term true then
    failwith "matchTAbs did not select a represented type abstraction";
  let source_polymorphic_identity =
    TyLam ("WeakPolyX", Star, source_identity)
  in
  let source_type_application = TyApp (source_polymorphic_identity, base) in
  let represented_type_application = quote_exp source_type_application in
  let weak_type_application_raw =
    apps (TyApp (weak_head_v v_bool, fn_type))
      [TyApp (represented_type_application, v_bool)]
  in
  let match_abs_true = TyLam ("AbsTestA1", Star,
    TyLam ("AbsTestA2", Star,
      Lam ("abs-test-eq",
        eq_ty (arrow (TVar "AbsTestA1") (TVar "AbsTestA2")) fn_type,
        Lam ("abs-test-body",
          arrow (pexp_ty v_bool (TVar "AbsTestA1"))
            (pexp_ty v_bool (TVar "AbsTestA2")), bool_term true))))
  in
  let weak_type_application_raw_result = Calculus.eval_weak_head weak_type_application_raw in
  let classify_abs_raw = apps
      (tyapps match_abs [v_bool; fn_type; bool_ty])
      [weak_type_application_raw_result; bool_term false; match_abs_true]
  in
  if Calculus.eval_weak_head classify_abs_raw <> bool_term true then
    failwith "weakHeadV did not reduce a represented type application to a term abstraction";
  let weak_type_application =
    App (TyApp (weak_head, fn_type), represented_type_application)
  in
  if not (Calculus.type_equal (check "weak-head type-application result"
      weak_type_application) (exp_ty fn_type)) then
    failwith "weak-head type application changed its result index";
  let weak_type_result = Calculus.eval_weak_head weak_type_application in
  if Calculus.eval_weak_head (classify_exp fn_type weak_type_result) <> bool_term true then
    failwith "weak-head evaluator did not instantiate a represented type abstraction";
  if Calculus.eval_weak_head (classify_exp fn_type represented_type_application) <> bool_term false then
    failwith "type-application input was not represented as an application";
  let beta_identity =
    apps (tyapps beta_step [v_bool; base; base])
      [TyApp (quoted_identity, v_bool); TyApp (quoted_true, v_bool)]
  in
  if not (Calculus.type_equal (check "represented beta result" beta_identity)
      (pexp_ty v_bool base)) then
    failwith "represented beta reduction changed the result type";
  if Quotation.quote (Calculus.eval beta_identity) <>
     Quotation.quote (Calculus.eval (TyApp (quoted_true, v_bool))) then
    failwith "object-language beta step did not reduce identity application";
  let source_constant =
    Lam ("ConstantX", base,
      Lam ("ConstantY", base, Var "ConstantX"))
  in
  let quoted_constant = quote_exp source_constant in
  let constant_beta =
    apps (tyapps beta_step [v_bool; base; fn_type])
      [TyApp (quoted_constant, v_bool); TyApp (quoted_true, v_bool)]
  in
  let expected_constant_result =
    quote_exp (Lam ("ExpectedY", base, source_true))
  in
  if not (Calculus.type_equal (check "represented constant beta result" constant_beta)
      (pexp_ty v_bool fn_type)) then
    failwith "represented constant beta reduction changed its result type";
  if Quotation.quote (Calculus.eval constant_beta) <>
     Quotation.quote (Calculus.eval (TyApp (expected_constant_result, v_bool))) then
    failwith "object-language beta step failed to substitute beneath an abstraction";
  let function_identity = Lam ("FunctionX", fn_type, Var "FunctionX") in
  let higher_identity =
    Lam ("HigherX", arrow fn_type fn_type, function_identity)
  in
  let nested_function = App (higher_identity, function_identity) in
  let nested_application = App (nested_function, source_identity) in
  let quoted_nested_function = quote_exp nested_function in
  let beta_fallback =
    apps (tyapps beta_step [v_bool; fn_type; fn_type])
      [TyApp (quoted_nested_function, v_bool); TyApp (quoted_identity, v_bool)]
  in
  let expected_fallback = quote_exp nested_application in
  if Quotation.quote (Calculus.eval beta_fallback) <>
     Quotation.quote (Calculus.eval (TyApp (expected_fallback, v_bool))) then
    failwith "represented beta step changed an application with a non-abstraction function";
  let let_body =
    TyLam ("V", kstarfun,
      Lam ("bound", pexp_ty (TVar "V") source_identity_ty, Var "bound"))
  in
  let expanded_let =
    apps (TyApp (TyApp (let_exp, source_identity_ty), source_identity_ty))
      [quoted_identity; let_body]
  in
  let expanded_let_ty = check "object-language let expansion" expanded_let in
  if not (Calculus.type_equal expanded_let_ty (exp_ty source_identity_ty)) then
    failwith "typed let expansion changed its result type";
  let expected_let =
    TyLam ("V", kstarfun,
      let v = TVar "V" in
      make_app v source_identity_ty source_identity_ty
        (make_abs v source_identity_ty source_identity_ty
          (Lam ("bound", pexp_ty v source_identity_ty, Var "bound")))
        (TyApp (quoted_identity, v)))
  in
  if Calculus.eval expanded_let <> Calculus.eval expected_let then
    failwith "typed let did not expand to application of an abstraction";
  if Calculus.eval (apps (TyApp (is_abs, source_identity_ty)) [expanded_let])
     <> bool_term false then
    failwith "typed let did not lower to an application node";
  let source_application = App (source_identity, bool_term true) in
  let quoted_application = quote_exp source_application in
  let source_application_ty = Calculus.type_of [] [] source_application in
  if not (Calculus.type_equal (exp_ty source_application_ty)
      (check "quoted term application" quoted_application)) then
    failwith "quotation changed the term-application type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_application_ty)) [quoted_application])
     <> bool_term false then
    failwith "quoted term application was not recognized by isAbs";
  let source_poly_identity =
    TyLam ("PolyType", Star,
      Lam ("x", TVar "PolyType", Var "x"))
  in
  let quoted_poly_identity = quote_exp source_poly_identity in
  let source_poly_identity_ty =
    Calculus.type_of [] [] source_poly_identity
  in
  if not (Calculus.type_equal (exp_ty source_poly_identity_ty)
      (check "quoted polymorphic identity" quoted_poly_identity)) then
    failwith "quotation changed the polymorphic identity type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_poly_identity_ty)) [quoted_poly_identity])
     <> bool_term true then
    failwith "quoted type abstraction was not recognized by isAbs";
  let source_higher_kind_identity =
    TyLam ("HigherKindF", kstarfun,
      Lam ("higher-kind-value",
        Forall ("HigherKindA", Star,
          TApp (TVar "HigherKindF", TVar "HigherKindA")),
        Var "higher-kind-value"))
  in
  let quoted_higher_kind_identity = quote_exp source_higher_kind_identity in
  let source_higher_kind_identity_ty =
    Calculus.type_of [] [] source_higher_kind_identity
  in
  if not (Calculus.type_equal (exp_ty source_higher_kind_identity_ty)
      (check "quoted higher-kinded type abstraction"
        quoted_higher_kind_identity)) then
    failwith "higher-kinded quotation changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_higher_kind_identity_ty))
         [quoted_higher_kind_identity]) <> bool_term true then
    failwith "higher-kinded type abstraction was not recognized by isAbs";
  let nested_higher_kind = KArrow (kstarfun, kstarfun) in
  let source_nested_higher_kind_identity =
    TyLam ("NestedHigherKindG", nested_higher_kind,
      Lam ("nested-higher-kind-value",
        Forall ("NestedHigherKindA", Star,
          TApp
            (TApp (TVar "NestedHigherKindG", id_op),
              TVar "NestedHigherKindA")),
        Var "nested-higher-kind-value"))
  in
  let quoted_nested_higher_kind_identity =
    quote_exp source_nested_higher_kind_identity
  in
  let source_nested_higher_kind_identity_ty =
    Calculus.type_of [] [] source_nested_higher_kind_identity
  in
  if not (Calculus.type_equal
      (exp_ty source_nested_higher_kind_identity_ty)
      (check "quoted nested higher-kinded type abstraction"
        quoted_nested_higher_kind_identity)) then
    failwith "nested higher-kinded quotation changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_nested_higher_kind_identity_ty))
         [quoted_nested_higher_kind_identity]) <> bool_term true then
    failwith "nested higher-kinded abstraction was not recognized by isAbs";
  let source_higher_kind_application =
    TyApp (source_higher_kind_identity, id_op)
  in
  let quoted_higher_kind_application =
    quote_exp source_higher_kind_application
  in
  let source_higher_kind_application_ty =
    Calculus.type_of [] [] source_higher_kind_application
  in
  if not (Calculus.type_equal (exp_ty source_higher_kind_application_ty)
      (check "quoted higher-kinded type application"
        quoted_higher_kind_application)) then
    failwith "higher-kinded type application changed the represented type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_higher_kind_application_ty))
         [quoted_higher_kind_application]) <> bool_term false then
    failwith "higher-kinded type application was misclassified as an abstraction";
  let source_type_application = TyApp (source_poly_identity, base) in
  let quoted_type_application = quote_exp source_type_application in
  let source_type_application_ty =
    Calculus.type_of [] [] source_type_application
  in
  if not (Calculus.type_equal (exp_ty source_type_application_ty)
      (check "quoted type application" quoted_type_application)) then
    failwith "quotation changed the type-application type";
  if Calculus.eval
       (apps (TyApp (is_abs, source_type_application_ty)) [quoted_type_application])
     <> bool_term false then
    failwith "quoted type application was not recognized by isAbs";
  ignore (check "variable constructor" (make_var v_bool base (bool_term true)));
  ignore (check "abstraction constructor"
    (make_abs v_bool base base
      (Lam ("x", pexp_ty v_bool base, Var "x"))));
  ignore (check "IsAll witness" (is_all_term poly_type));
  ignore (check "StripAll witness" (strip_all_term poly_type));
  ignore (check "UnderAll witness" (under_all_term poly_type));
  ignore (check "Inst witness" (inst_term poly_type fn_type));
  let abstraction = closed_identity_repr base in
  let nested_identity = closed_identity_repr fn_type in
  let application =
    TyLam ("V", kstarfun,
      make_app (TVar "V") fn_type fn_type
        (identity_repr (TVar "V") fn_type)
        (identity_repr (TVar "V") base))
  in
  let match_abs_handler =
    TyLam ("MatchA1", Star,
      TyLam ("MatchA2", Star,
        Lam ("eq", eq_ty
          (arrow (TVar "MatchA1") (TVar "MatchA2")) fn_type,
          Lam ("body", arrow
            (pexp_ty v_bool (TVar "MatchA1"))
            (pexp_ty v_bool (TVar "MatchA2")), bool_term true))))
  in
  let run_match_abs represented =
    let raw = TyApp (represented, v_bool) in
    let v_matcher = TyApp (match_abs, v_bool) in
    let a_matcher = TyApp (v_matcher, fn_type) in
    let result_matcher = TyApp (a_matcher, bool_ty) in
    let expression_matcher = App (result_matcher, raw) in
    ignore (check "matchAbs at V" v_matcher);
    ignore (check "matchAbs at result" result_matcher);
    ignore (check "matchAbs at expression" expression_matcher);
    let with_default = App (expression_matcher, bool_term false) in
    ignore (check "matchAbs at default" with_default);
    let application = App (with_default, match_abs_handler) in
    ignore (check "object-language matchAbs invocation" application);
    Calculus.eval application
  in
  if run_match_abs abstraction <> bool_term true then
    failwith "object-language matchAbs did not select an abstraction";
  if run_match_abs application <> bool_term false then
    failwith "object-language matchAbs did not select its default case";
  let type_abstraction =
    TyLam ("V", kstarfun,
      make_tabs (TVar "V") poly_type
        (is_all_term poly_type)
        (strip_all_term poly_type)
        (under_all_term poly_type)
        (TyLam ("PolyX", Star, identity_repr (TVar "V") base)))
  in
  let type_application =
    TyLam ("V", kstarfun,
      make_tapp (TVar "V") poly_type fn_type
        (is_all_term poly_type)
        (inst_term poly_type fn_type)
        (make_tabs (TVar "V") poly_type
          (is_all_term poly_type)
          (strip_all_term poly_type)
          (under_all_term poly_type)
          (TyLam ("PolyX", Star, identity_repr (TVar "V") base))))
  in
  let recursive_family =
    TLam ("FoldArg", kstarfun, TLam ("FoldIndex", Star, fn_type))
  in
  let recursive_type = TMu (recursive_family, base) in
  let expected_unfolded_type = mu_unfolded recursive_family base in
  if not (Calculus.type_equal (TApp (unfold_type_operator, recursive_type))
      expected_unfolded_type) then
    failwith "Unfold type operator did not expose the recursive body";
  let recursive_equality =
    apps (tyapps eq_unfold
      [recursive_family; base; recursive_family; base])
      [refl recursive_type]
  in
  if not (Calculus.type_equal (Calculus.type_of [] [] recursive_equality)
      (Calculus.type_of [] [] (refl expected_unfolded_type))) then
    failwith "eqUnfold did not transport recursive type equality to its unfolding";
  let source_fold = Fold (recursive_family, base, source_identity) in
  let quoted_fold = quote_exp source_fold in
  if not (Calculus.type_equal (exp_ty recursive_type)
      (check "quoted fold" quoted_fold)) then
    failwith "quotation changed the fold type";
  if Calculus.eval (apps (TyApp (is_abs, recursive_type)) [quoted_fold])
     <> bool_term false then
    failwith "quoted fold was not recognized by isAbs";
  let source_unfold = Unfold (recursive_family, base, source_fold) in
  let quoted_unfold = quote_exp source_unfold in
  if not (Calculus.type_equal (exp_ty fn_type)
      (check "quoted unfold" quoted_unfold)) then
    failwith "quotation changed the unfold type";
  if Calculus.eval (apps (TyApp (is_abs, fn_type)) [quoted_unfold])
     <> bool_term false then
    failwith "quoted unfold was not recognized by isAbs";
  let weak_unfold_result = Calculus.eval_weak_head
      (App (TyApp (weak_head, fn_type), quoted_unfold)) in
  if not (Calculus.type_equal (Calculus.type_of [] [] weak_unfold_result)
      (exp_ty fn_type)) then
    failwith "weak-head unfold reduction changed its result index";
  if Calculus.eval_weak_head (classify_exp fn_type weak_unfold_result) <> bool_term true then
    failwith "weak-head evaluator did not reduce unfold of a represented fold";
  if Calculus.eval_weak_head (classify_exp fn_type quoted_unfold) <> bool_term false then
    failwith "unfold input was not represented as an unfold node";
  let folded_representation =
    TyLam ("V", kstarfun,
      make_fold (TVar "V") recursive_family base
        (identity_repr (TVar "V") base))
  in
  let fold_handler = TyLam ("MatchFoldF", kmuop,
    TyLam ("MatchFoldA", Star,
      Lam ("match-fold-equality",
        eq_ty (TMu (TVar "MatchFoldF", TVar "MatchFoldA")) recursive_type,
        Lam ("match-fold-body", pexp_ty v_bool
          (mu_unfolded (TVar "MatchFoldF") (TVar "MatchFoldA")),
          bool_term true))))
  in
  let match_fold_result = apps
      (tyapps match_fold [v_bool; recursive_type; bool_ty])
      [TyApp (folded_representation, v_bool); bool_term false; fold_handler]
  in
  if Calculus.eval_weak_head match_fold_result <> bool_term true then
    failwith "matchFold did not select a represented fold";
  let unfolded_representation =
    TyLam ("V", kstarfun,
      make_unfold (TVar "V") recursive_family base
        (make_fold (TVar "V") recursive_family base
          (identity_repr (TVar "V") base)))
  in
  let expected_type = Forall ("A", Star, arrow (exp_ty (TVar "A")) bool_ty) in
  if not (Calculus.type_equal expected_type (check "isAbs" is_abs)) then
    failwith "typed object-language isAbs has an unexpected type";
  List.iter (fun (label, represented_type, repr, expected) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term expected then begin
      prerr_endline (label ^ " result: " ^ string_of_term result);
      failwith ("typed object-language isAbs failed on " ^ label)
    end
  ) ["abstraction", fn_type, abstraction, true;
     "application", fn_type, application, false;
     "nested abstraction", arrow fn_type fn_type, nested_identity, true];
  List.iter (fun (label, represented_type, repr, expected) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term expected then
      failwith ("typed object-language isAbs failed on " ^ label)
  ) ["type abstraction", poly_type, type_abstraction, true;
     "type application", fn_type, type_application, false];
  List.iter (fun (label, represented_type, repr) ->
    ignore (check (label ^ " representation") repr);
    let result = Calculus.eval (apps (TyApp (is_abs, represented_type)) [repr]) in
    if result <> bool_term false then
      failwith ("typed object-language isAbs failed on " ^ label)
  ) ["fold", recursive_type, folded_representation;
     "unfold", fn_type, unfolded_representation];
  (* A bounded, table-driven check of Theorem 3.5.1's typed-output claim for
     closed examples spanning every term constructor and higher-kind binders.
     This is regression coverage, not an exhaustive proof. *)
  List.iter (fun (label, source) ->
    let source_ty = Calculus.type_of [] [] source in
    let represented = quote_exp source in
    let represented_ty = Calculus.type_of [] [] represented in
    if not (Calculus.type_equal represented_ty (exp_ty source_ty)) then
      failwith ("closed quotation property failed its Exp index for " ^ label);
    if Calculus.free_term_vars represented <> [] then
      failwith ("closed quotation property produced free term variables for " ^ label)
  ) ["variable-free literal", bool_term true;
     "term abstraction", source_identity;
     "application", source_application;
     "type abstraction", source_poly_identity;
     "type application", source_type_application;
     "higher-kinded type abstraction", source_higher_kind_identity;
     "higher-kinded type application", source_higher_kind_application;
     "nested higher-kinded abstraction", source_nested_higher_kind_identity;
     "fold", source_fold;
     "unfold", source_unfold];
  (* Repeat the seven-constructor quoter check with a free type variable in
     scope. This specifically validates kinds and PExp indices beneath TAbs. *)
  let audit_kind_context = ["AuditA", Star] in
  let audit_a = TVar "AuditA" in
  let audit_source_context = ["audit-x", audit_a] in
  let audit_object_context = ["audit-x-repr", pexp_ty (TVar "AuditV") audit_a] in
  let audit_repr_env = ["audit-x", Var "audit-x-repr"] in
  let audit_family = TLam ("AuditRec", KArrow (Star, Star),
      TLam ("AuditIndex", Star, TVar "AuditIndex")) in
  let audit_poly_identity = TyLam ("AuditB", Star,
      Lam ("audit-y", TVar "AuditB", Var "audit-y")) in
  let audit_terms =
    ["variable", Var "audit-x";
     "term abstraction", Lam ("audit-y", audit_a, Var "audit-y");
     "term application", App (Lam ("audit-y", audit_a, Var "audit-y"), Var "audit-x");
     "type abstraction", audit_poly_identity;
     "type application", TyApp (audit_poly_identity, audit_a);
     "fold", Fold (audit_family, audit_a, Var "audit-x");
     "unfold", Unfold (audit_family, audit_a,
       Fold (audit_family, audit_a, Var "audit-x"))]
  in
  List.iter (fun (label, source) ->
    let source_ty = Calculus.type_of audit_kind_context audit_source_context source in
    let represented = quote_pexp_in_context ~kind_context:audit_kind_context
        (TVar "AuditV") audit_source_context audit_repr_env source in
    let represented_ty = Calculus.type_of
        (("AuditV", kstarfun) :: audit_kind_context) audit_object_context represented in
    let expected_ty = pexp_ty (TVar "AuditV") source_ty in
    if not (Calculus.type_equal represented_ty expected_ty) then
      failwith ("open-type quotation property failed for " ^ label)
  ) audit_terms;
  let bool_not = Lam ("size-not", bool_ty,
      TyLam ("SizeBoolC", Star,
        Lam ("size-not-yes", TVar "SizeBoolC",
          Lam ("size-not-no", TVar "SizeBoolC",
            apps (TyApp (Var "size-not", TVar "SizeBoolC"))
              [Var "size-not-no"; Var "size-not-yes"])))) in
  let measure_size source =
    let source_ty = Calculus.type_of [] [] source in
    App (TyApp (size_exp, source_ty), quote_exp source)
  in
  let observe_bool boolean =
    let observed = apps (TyApp (boolean, bool_ty))
        [bool_term true; bool_term false] in
    Calculus.eval_weak_head_with_fuel 1_000_000 observed
  in
  let size_parity label source =
    let measured = measure_size source in
    let parity = apps (TyApp (measured, bool_ty))
        [bool_not; bool_term false] in
    try
      observe_bool parity
    with
    | Calculus.Evaluation_fuel_exhausted ->
        failwith ("object-language Exp size exhausted fuel for " ^ label)
  in
  let nested_constant = Lam ("size-outer", bool_ty,
      Lam ("size-inner", bool_ty, Var "size-outer")) in
  List.iter (fun (label, source, expected_odd) ->
    let expected = bool_term expected_odd in
    let actual = size_parity label source in
    if actual <> expected then
      failwith ("object-language Exp size parity failed for " ^ label
        ^ ": " ^ string_of_term actual)
  ) ["term abstraction and variable", source_identity, false;
     "nested abstractions", nested_constant, true;
     "term application", source_application, true;
     "type abstraction", source_poly_identity, true;
     "type application", source_type_application, false;
     "fold", source_fold, true;
     "unfold", source_unfold, false];
  let nat_pair first second =
    apps (tyapps pair_constructor [exp_nat_ty; exp_nat_ty]) [first; second]
  in
  let nat_second pair =
    App (tyapps (pair_project false) [exp_nat_ty; exp_nat_ty], pair)
  in
  let nat_predecessor =
    let pair_type = pair_ty exp_nat_ty exp_nat_ty in
    let next = Lam ("nat-pair-state", pair_type,
        let second = nat_second (Var "nat-pair-state") in
        nat_pair second (App (exp_nat_succ, second))) in
    let start = nat_pair exp_nat_zero exp_nat_zero in
    Lam ("nat-number", exp_nat_ty,
      let shifted = apps (TyApp (Var "nat-number", exp_nat_ty)) [next; start] in
      App (tyapps (pair_project true) [exp_nat_ty; exp_nat_ty], shifted))
  in
  let nat_is_zero number =
    apps (TyApp (number, bool_ty))
      [Lam ("nat-zero-step", bool_ty, bool_term false); bool_term true]
  in
  let nat_subtract left right =
    apps (TyApp (right, exp_nat_ty)) [nat_predecessor; left]
  in
  let bool_and left right =
    apps (TyApp (left, bool_ty)) [right; bool_term false]
  in
  let exact_nat_equal left right =
    bool_and (nat_is_zero (nat_subtract left right))
      (nat_is_zero (nat_subtract right left))
  in
  let two = App (exp_nat_succ, App (exp_nat_succ, exp_nat_zero)) in
  let exact_size_two = observe_bool (exact_nat_equal
      (measure_size source_identity) two) in
  if exact_size_two <> bool_term true then
    failwith ("object-language Exp size did not count identity as two nodes: "
      ^ string_of_term exact_size_two);
  let check_normality label source expected =
    let source_ty = Calculus.type_of [] [] source in
    let represented = quote_exp source in
    let result = App (TyApp (normal_form_exp, source_ty), represented) in
    if observe_bool result <> bool_term expected then
      failwith ("object-language Exp normal-form check failed for " ^ label)
  in
  let redex_under_abs = Lam ("normal-outer", base,
      App (source_identity, Var "normal-outer")) in
  let redex_under_tabs = TyLam ("NormalX", Star,
      TyApp (TyLam ("NormalY", Star,
        Lam ("normal-x", TVar "NormalY", Var "normal-x")),
        TVar "NormalX")) in
  List.iter (fun (label, source, expected) ->
    check_normality label source expected
  ) ["identity", source_identity, true;
     "application redex", source_application, false;
     "polymorphic identity", source_poly_identity, true;
     "type-application redex", source_type_application, false;
     "redex beneath abstraction", redex_under_abs, false;
     "type-application redex beneath type abstraction", redex_under_tabs, false;
     "fold", source_fold, true;
     "unfold-of-fold redex", source_unfold, false];
  print_endline "matchExp, matchAbs, Exp size and normal-form analysis, typed application elaboration, library let/if/when, Church pair, iso-recursive Maybe/List, seven Exp cases, quotation, and isAbs checks passed."
