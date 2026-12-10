type kind =
  | Star
  | KArrow of kind * kind

type ty =
  | TVar of string
  | Arrow of ty * ty
  | Forall of string * kind * ty
  | TLam of string * kind * ty
  | TApp of ty * ty
  | TMu of ty * ty
  | Typecase of ty * ty * ty * ty * ty
  | TMuOp
  | TTypecase

type term =
  | Var of string
  | Lam of string * ty * term
  | App of term * term
  | TyLam of string * kind * term
  | TyApp of term * ty
  | Fold of ty * ty * term
  | Unfold of ty * ty * term

type expr =
  | EVar of string
  | EList of expr list
  | EAtom of string

type object_syntax_operand =
  | Object_expression_operand of string * ty
  | Object_binding_operand of string * string * ty * ty

let rec string_of_kind = function
  | Star -> "*"
  | KArrow (a, b) -> "(" ^ string_of_kind a ^ " -> " ^ string_of_kind b ^ ")"

let rec string_of_ty = function
  | TVar x -> x
  | Arrow (a, b) -> "(" ^ string_of_ty a ^ " -> " ^ string_of_ty b ^ ")"
  | Forall (x, k, t) -> "(forall " ^ x ^ ":" ^ string_of_kind k ^ ". " ^ string_of_ty t ^ ")"
  | TLam (x, k, t) -> "(type-lambda " ^ x ^ ":" ^ string_of_kind k ^ ". " ^ string_of_ty t ^ ")"
  | TApp (f, a) -> "(" ^ string_of_ty f ^ " " ^ string_of_ty a ^ ")"
  | TMu (f, a) -> "(mu " ^ string_of_ty f ^ " " ^ string_of_ty a ^ ")"
  | Typecase (arr, out, inside, rec_case, t) ->
      "(Typecase " ^ String.concat " " (List.map string_of_ty [arr; out; inside; rec_case; t]) ^ ")"
  | TMuOp -> "mu"
  | TTypecase -> "Typecase"

let rec string_of_term = function
  | Var x -> x
  | Lam (x, ty, body) -> "(lambda (" ^ x ^ " : " ^ string_of_ty ty ^ ") " ^ string_of_term body ^ ")"
  | App (f, a) -> "(" ^ string_of_term f ^ " " ^ string_of_term a ^ ")"
  | TyLam (x, k, body) -> "(Λ(" ^ x ^ " : " ^ string_of_kind k ^ "). " ^ string_of_term body ^ ")"
  | TyApp (f, a) -> "(" ^ string_of_term f ^ " [" ^ string_of_ty a ^ "])"
  | Fold (f, a, e) -> "(fold " ^ string_of_ty f ^ " " ^ string_of_ty a ^ " " ^ string_of_term e ^ ")"
  | Unfold (f, a, e) -> "(unfold " ^ string_of_ty f ^ " " ^ string_of_ty a ^ " " ^ string_of_term e ^ ")"

(* Canonical surface-compatible serialization of the explicitly typed core.
   Keep this separate from [string_of_term], which is intended for humans. *)
let rec string_of_core_kind = function
  | Star -> "*"
  | KArrow (left, right) -> "(" ^ string_of_core_kind left ^ " -> " ^
      string_of_core_kind right ^ ")"

let rec string_of_core_ty = function
  | TVar name -> name
  | Arrow (left, right) -> "(-> " ^ string_of_core_ty left ^ " " ^
      string_of_core_ty right ^ ")"
  | Forall (name, kind, body) -> "(forall (" ^ name ^ " " ^
      string_of_core_kind kind ^ ") " ^ string_of_core_ty body ^ ")"
  | TLam (name, kind, body) -> "(tlam (" ^ name ^ " " ^
      string_of_core_kind kind ^ ") " ^ string_of_core_ty body ^ ")"
  | TApp (fn, argument) -> "(tapp " ^ string_of_core_ty fn ^ " " ^
      string_of_core_ty argument ^ ")"
  | TMu (family, argument) -> "(mu " ^ string_of_core_ty family ^ " " ^
      string_of_core_ty argument ^ ")"
  | Typecase (arr, out, inside, recursive, ty) ->
      "(Typecase " ^ String.concat " " (List.map string_of_core_ty
        [arr; out; inside; recursive; ty]) ^ ")"
  | TMuOp -> "mu"
  | TTypecase -> "Typecase"

let rec string_of_core_term = function
  | Var name -> name
  | Lam (name, ty, body) -> "(lam (" ^ name ^ " " ^
      string_of_core_ty ty ^ ") " ^ string_of_core_term body ^ ")"
  | App (fn, argument) -> "(app " ^ string_of_core_term fn ^ " " ^
      string_of_core_term argument ^ ")"
  | TyLam (name, kind, body) -> "(tlam (" ^ name ^ " " ^
      string_of_core_kind kind ^ ") " ^ string_of_core_term body ^ ")"
  | TyApp (fn, argument) -> "(tapp " ^ string_of_core_term fn ^ " " ^
      string_of_core_ty argument ^ ")"
  | Fold (family, index, body) -> "(fold " ^ string_of_core_ty family ^ " " ^
      string_of_core_ty index ^ " " ^ string_of_core_term body ^ ")"
  | Unfold (family, index, body) -> "(unfold " ^ string_of_core_ty family ^ " " ^
      string_of_core_ty index ^ " " ^ string_of_core_term body ^ ")"
