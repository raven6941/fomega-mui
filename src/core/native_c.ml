open Syntax

exception Unsupported of string

let boolean_type = Forall ("C", Star,
  Arrow (TVar "C", Arrow (TVar "C", TVar "C")))
let unit_type = Forall ("A", Star, Arrow (TVar "A", TVar "A"))
let io_unit_type = Forall ("R", Star,
  Arrow (Arrow (unit_type, TVar "R"), TVar "R"))

type entrypoint = Boolean | IO_unit | Termination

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
    | [] -> None
    | current :: rest -> if current = name then Some depth else loop (depth + 1) rest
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
static int decode_bool(Value *value) {
  Value *polymorphic = apply(value, unit_value, 1);
  Value *after_yes = apply(polymorphic, make_marker(1), 0);
  Value *selected = apply(after_yes, make_marker(0), 0);
  if (selected == NULL || selected->marker < 0)
    fail("value is not a Church Bool");
  return selected->marker;
}
static Value *unit_value_code(Env *environment, Value *argument) {
  (void)environment; return argument;
}
static Value *unit_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(unit_value_code, environment, 0);
}
static Value *make_unit(void) { return make_closure(unit_type_code, NULL, 1); }
static Value *true_no_code(Env *environment, Value *argument) {
  (void)argument; return env_at(environment, 0);
}
static Value *true_yes_code(Env *environment, Value *argument) {
  return make_closure(true_no_code, env_cons(argument, environment), 0);
}
static Value *true_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(true_yes_code, environment, 0);
}
static Value *make_true(void) { return make_closure(true_type_code, NULL, 1); }
static Value *exit_continuation_code(Env *environment, Value *argument) {
  (void)environment; (void)argument; return make_true();
}
static Value *runtime_io_action_code(Env *environment, Value *continuation) {
  int value = decode_bool(env_at(environment, 0));
  if (puts(value ? "true" : "false") == EOF)
    fail("stdout write failed");
  return apply(continuation, make_unit(), 0);
}
static Value *runtime_io_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(runtime_io_action_code, environment, 0);
}
static Value *runtime_write_bool_code(Env *environment, Value *argument) {
  (void)environment;
  return make_closure(runtime_io_type_code, env_cons(argument, NULL), 1);
}
static Value *runtime_write_bool(void) {
  return make_closure(runtime_write_bool_code, NULL, 0);
}
|} fuel

let emit_c ?(fuel = 1_000_000L) ?(observe_bool = false)
    ?(runtime_symbols = []) ?entrypoint term =
  if fuel < 0L then invalid_arg "native C fuel must be nonnegative";
  let state = { next_function = 0; functions = []; next_temporary = 0 } in
  let rec expression names term =
    let code, result = match term with
    | Var name ->
        let value = fresh state "value" in
        (match find_depth name names with
         | Some depth ->
             Printf.sprintf "  Value *%s = env_at(environment, %d);\n" value depth
         | None ->
             (match List.assoc_opt name runtime_symbols with
              | Some "stdout.bool/v1" ->
                  Printf.sprintf "  Value *%s = runtime_write_bool();\n" value
              | Some symbol -> raise (Unsupported ("unknown runtime symbol " ^ symbol))
              | None -> raise (Unsupported ("free variable " ^ name)))), value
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
  let entry_code = match Option.value entrypoint
      ~default:(if observe_bool then Boolean else Termination) with
    | Boolean ->
        Printf.sprintf "  Value *boolean_function = apply(%s, unit_value, 1);\n\
  Value *boolean_yes = apply(boolean_function, make_marker(1), 0);\n\
  Value *boolean_no = apply(boolean_yes, make_marker(0), 0);\n\
  if (boolean_no->marker < 0) fail(\"entry value is not a Church Bool\");\n\
  return boolean_no->marker ? 0 : 1;\n" result
    | IO_unit ->
        Printf.sprintf "  Value *action_continuation = apply(%s, unit_value, 1);\n\
  Value *result_value = apply(action_continuation,\n\
    make_closure(exit_continuation_code, NULL, 0), 0);\n\
  return decode_bool(result_value) ? 0 : 1;\n" result
    | Termination -> "  (void)" ^ result ^ ";\n  return 0;\n"
  in
  c_prelude fuel ^ "\n" ^ prototypes ^ "\n" ^ functions ^
  "\nint main(void) {\n  (void)unit_value;\n  Env *environment = NULL;\n" ^
  body_code ^ entry_code ^ "}\n"
