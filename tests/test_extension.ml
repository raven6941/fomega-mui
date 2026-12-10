let register_choose ?(on_rewrite = fun _ -> ()) session =
  let saw_expected_type = ref false in
  Surface_expansion.register_surface_extension session "choose"
    (fun ~fuel:_ ~label:_ ~expected_type -> function
      | Syntax.EList [Syntax.EAtom "choose"; condition; yes; no] ->
          saw_expected_type := Option.is_some expected_type || !saw_expected_type;
          on_rewrite expected_type;
          Some (Syntax.EList [Syntax.EAtom "if"; condition; yes; no])
      | _ -> None);
  saw_expected_type
