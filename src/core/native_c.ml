open Syntax

exception Unsupported of string

let boolean_type = Forall ("C", Star,
  Arrow (TVar "C", Arrow (TVar "C", TVar "C")))

type generated_function = { name : string; body : string; is_type_lambda : bool }

type state = {
  mutable next_function : int;
  mutable functions : generated_function list;
  mutable next_temporary : int;
}

let fresh state prefix =
  let index = state.next_temporary in
  state.next_temporary <- index + 1;
  Printf.sprintf "%s%d" prefix index

let find_depth name names =
  let rec loop depth = function
    | [] -> raise (Unsupported ("free variable " ^ name))
    | current :: rest -> if current = name then depth else loop (depth + 1) rest
  in
  loop 0 names

let c_prelude fuel =
  Printf.sprintf {|#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct Value Value;
typedef struct Env Env;
typedef Value *(*Code)(Env *, Value *);
struct Value { Code code; Env *environment; int is_type_lambda; int marker; };
struct Env { Value *value; Env *parent; };

static uint64_t remaining_fuel = UINT64_C(%Ld);
static unsigned int active_calls = 0;
#define FOMEGA_MAX_CALL_DEPTH 1024
static Value *unit_value;

static void fail(const char *message) {
  fprintf(stderr, "fomega runtime error: %%s\n", message);
  exit(70);
}
static void tick(void) {
  if (remaining_fuel == 0) fail("evaluation fuel exhausted");
  --remaining_fuel;
}
static Env *env_cons(Value *value, Env *parent) {
  Env *entry = (Env *)malloc(sizeof(Env));
  if (entry == NULL) fail("out of memory");
  entry->value = value; entry->parent = parent; return entry;
}
static Value *env_at(Env *environment, size_t depth) {
  while (depth != 0 && environment != NULL) {
    environment = environment->parent; --depth;
  }
  if (environment == NULL) fail("invalid compiled environment");
  return environment->value;
}
static Value *make_closure(Code code, Env *environment, int is_type_lambda) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = code; value->environment = environment;
  value->is_type_lambda = is_type_lambda; value->marker = -1; return value;
}
static Value *make_marker(int marker) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL;
  value->is_type_lambda = 0; value->marker = marker; return value;
}
static Value *apply(Value *function, Value *argument, int type_application) {
  if (function == NULL || function->code == NULL) fail("invalid function value");
  if (function->is_type_lambda != type_application)
    fail("application kind does not match function");
  if (active_calls == FOMEGA_MAX_CALL_DEPTH)
    fail("native call stack limit exhausted");
  ++active_calls;
  Value *result = function->code(function->environment, argument);
  --active_calls;
  return result;
}
|} fuel

let emit_c ?(fuel = 1_000_000L) ?(observe_bool = false) term =
  if fuel < 0L then invalid_arg "native C fuel must be nonnegative";
  let state = { next_function = 0; functions = []; next_temporary = 0 } in
  let rec expression names term =
    let code, result = match term with
    | Var name ->
        let value = fresh state "value" in
        Printf.sprintf "  Value *%s = env_at(environment, %d);\n" value
          (find_depth name names), value
    | App (function_term, argument_term) ->
        let function_code, function_value = expression names function_term in
        let argument_code, argument_value = expression names argument_term in
        let result = fresh state "value" in
        function_code ^ argument_code ^
        Printf.sprintf "  Value *%s = apply(%s, %s, 0);\n" result
          function_value argument_value, result
    | TyApp (function_term, _) ->
        let function_code, function_value = expression names function_term in
        let result = fresh state "value" in
        function_code ^ Printf.sprintf "  Value *%s = apply(%s, unit_value, 1);\n"
          result function_value, result
    | Fold (_, _, payload) | Unfold (_, _, payload) -> expression names payload
    | Lam (name, _, body) -> closure names name false body
    | TyLam (_, _, body) -> closure names "" true body
    in
    "  tick();\n" ^ code, result
  and closure names binder is_type_lambda body =
    let id = state.next_function in
    state.next_function <- id + 1;
    let function_name = Printf.sprintf "code_%d" id in
    let body_names = if is_type_lambda then names else binder :: names in
    let body_code, body_value = expression body_names body in
    let bind_environment = if is_type_lambda then "" else
      "  environment = env_cons(argument, environment);\n" in
    let generated = Printf.sprintf
      "static Value *%s(Env *environment, Value *argument) {\n  (void)argument;\n%s%s  return %s;\n}\n"
      function_name bind_environment
      (String.concat "" (String.split_on_char '\n' body_code
        |> List.map (fun line -> if line = "" then "" else "  " ^ line ^ "\n")))
      body_value in
    state.functions <- { name = function_name; body = generated;
      is_type_lambda } :: state.functions;
    let value = fresh state "value" in
    Printf.sprintf "  Value *%s = make_closure(%s, environment, %d);\n"
      value function_name (if is_type_lambda then 1 else 0), value
  in
  let body_code, result = expression [] term in
  let prototypes = state.functions |> List.rev |> List.map (fun fn ->
    Printf.sprintf "static Value *%s(Env *, Value *);\n" fn.name)
    |> String.concat "" in
  let functions = state.functions |> List.rev |> List.map (fun fn -> fn.body)
    |> String.concat "\n" in
  c_prelude fuel ^ "\n" ^ prototypes ^ "\n" ^ functions ^
  "\nint main(void) {\n  (void)unit_value;\n  Env *environment = NULL;\n" ^
  body_code ^ (if observe_bool then
    Printf.sprintf "  Value *boolean_function = apply(%s, unit_value, 1);\n\
  Value *boolean_yes = apply(boolean_function, make_marker(1), 0);\n\
  Value *boolean_no = apply(boolean_yes, make_marker(0), 0);\n\
  if (boolean_no->marker < 0) fail(\"entry value is not a Church Bool\");\n\
  return boolean_no->marker ? 0 : 1;\n" result
    else "  (void)" ^ result ^ ";\n  return 0;\n") ^ "}\n"
