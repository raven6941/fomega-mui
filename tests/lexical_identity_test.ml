open Syntax

let parsed source =
  Parser.parse source |> Parser.resolve_lexical_ids |> Parser.term

let () =
  let type_shadowing = parsed
      "(tlam (A *) (lam (x A) (tlam (A *) x)))" in
  let actual = Calculus.type_of [] [] type_shadowing in
  let expected = Forall ("Outer", Star,
      Arrow (TVar "Outer", Forall ("Inner", Star, TVar "Outer"))) in
  if not (Calculus.type_equal actual expected) then
    failwith "type binder identity was not preserved across nested shadowing";
  (match parsed "(lam (x (forall (A *) A)) (lam (x (forall (B *) B)) x))" with
   | Lam (outer, _, Lam (inner, _, Var body))
     when outer <> inner && body = inner -> ()
   | _ -> failwith "term references did not resolve to the nearest binder");
  (match parsed "(tlam (A *) (lam (A A) A))" with
   | TyLam (type_name, _, Lam (term_name, TVar annotation, Var body))
     when type_name = annotation && term_name = body -> ()
   | _ -> failwith "term and type namespaces were not resolved independently");
  (match parsed "(lam (x (forall (A *) A)) (let (x (forall (A *) A) x) x))" with
   | Lam (outer, _, App (Lam (inner, _, Var body), Var rhs))
     when outer <> inner && rhs = outer && body = inner -> ()
   | _ -> failwith "let scope incorrectly included its right-hand side");
  print_endline "Lexical identifier resolution checks passed."
