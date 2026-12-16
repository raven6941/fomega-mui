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
  Printf.sprintf {|#define _XOPEN_SOURCE 700
#define _POSIX_C_SOURCE 200809L
#include <stddef.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

typedef struct Value Value;
typedef struct Env Env;
typedef Value *(*Code)(Env *, Value *);
extern char **environ;
static Value *runtime_string_after_type_code(Env *, Value *);
static Value *result_after_type_code(Env *, Value *);
static Value *list_after_type_code(Env *, Value *);
enum { VALUE_CLOSURE, VALUE_MARKER, VALUE_STRING, VALUE_BYTE_NAT, VALUE_INDEX,
  VALUE_BYTE_NIL, VALUE_BYTE_NODE, VALUE_RESULT, VALUE_LIST };
struct Value { Code code; Env *environment; int is_type_lambda; int marker;
  int value_kind; unsigned char *bytes; size_t byte_count; Value *next;
  Value *head; };
struct Env { Value *value; Env *parent; };

static uint64_t remaining_fuel = UINT64_C(%Ld);
static unsigned int active_calls = 0;
static int string_collection_overflow = 0;
static int process_argument_list_overflow = 0;
static int runtime_argc = 0;
static char **runtime_argv = NULL;
#define FOMEGA_MAX_CALL_DEPTH 1024
#define FOMEGA_INDEX_MAX 1048577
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
  value->is_type_lambda = is_type_lambda; value->marker = -1;
  value->value_kind = VALUE_CLOSURE; value->bytes = NULL;
  value->byte_count = 0; value->next = NULL; value->head = NULL; return value;
}
static Value *make_marker(int marker) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL;
  value->is_type_lambda = 0; value->marker = marker;
  value->value_kind = VALUE_MARKER; value->bytes = NULL;
  value->byte_count = 0; value->next = NULL; value->head = NULL; return value;
}
static Value *make_string(const unsigned char *bytes, size_t byte_count) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->bytes = (unsigned char *)malloc(byte_count == 0 ? 1 : byte_count);
  if (value->bytes == NULL) fail("out of memory");
  if (byte_count != 0) memcpy(value->bytes, bytes, byte_count);
  value->byte_count = byte_count; value->code = NULL;
  value->environment = NULL; value->is_type_lambda = 0;
  value->marker = -1; value->value_kind = VALUE_STRING;
  value->next = NULL; value->head = NULL; return value;
}
static Value *make_byte_nil(void) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 0;
  value->marker = 0; value->value_kind = VALUE_BYTE_NIL;
  value->bytes = NULL; value->byte_count = 0; value->next = NULL;
  value->head = NULL; return value;
}
static Value *make_byte_node(int byte, Value *next) {
  if (next == NULL || (next->value_kind != VALUE_BYTE_NIL &&
      next->value_kind != VALUE_BYTE_NODE)) fail("invalid String list value");
  if (next->byte_count >= 1048576) fail("String value exceeds 1 MiB limit");
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 0;
  value->marker = byte; value->value_kind = VALUE_BYTE_NODE;
  value->bytes = NULL; value->byte_count = next->byte_count + 1;
  value->next = next; value->head = NULL; return value;
}
static Value *make_church_natural(int count) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 1;
  value->marker = count; value->value_kind = VALUE_BYTE_NAT;
  value->bytes = NULL; value->byte_count = 0; value->next = NULL;
  value->head = NULL; return value;
}
static Value *make_index_value(int count) {
  if (count < 0 || count > FOMEGA_INDEX_MAX)
    fail("Index value is outside 0..1048577");
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 1;
  value->marker = count; value->value_kind = VALUE_INDEX;
  value->bytes = NULL; value->byte_count = 0; value->next = NULL;
  value->head = NULL; return value;
}
static Value *make_result(int is_ok, Value *payload) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 0;
  value->marker = is_ok; value->value_kind = VALUE_RESULT;
  value->bytes = NULL; value->byte_count = 0; value->next = payload;
  value->head = NULL; return value;
}
static Value *make_list_nil(void) {
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 0;
  value->marker = 0; value->value_kind = VALUE_LIST; value->bytes = NULL;
  value->byte_count = 0; value->next = NULL; value->head = NULL; return value;
}
static Value *make_list_node(Value *head, Value *tail) {
  if (head == NULL || tail == NULL || tail->value_kind != VALUE_LIST)
    fail("invalid runtime List value");
  Value *value = (Value *)malloc(sizeof(Value));
  if (value == NULL) fail("out of memory");
  value->code = NULL; value->environment = NULL; value->is_type_lambda = 0;
  value->marker = 1; value->value_kind = VALUE_LIST; value->bytes = NULL;
  if (tail->byte_count == SIZE_MAX) fail("argument list length overflow");
  value->byte_count = tail->byte_count + 1;
  value->next = tail; value->head = head; return value;
}
static Value *string_type_adapter(Env *environment, Value *argument) {
  (void)argument;
  return make_closure(runtime_string_after_type_code,
    env_cons(env_at(environment, 0), NULL), 0);
}
static Value *natural_step_code(Env *, Value *);
static Value *apply(Value *function, Value *argument, int type_application) {
  if (function != NULL && (function->value_kind == VALUE_BYTE_NAT ||
      function->value_kind == VALUE_INDEX) && type_application) {
    if (active_calls == FOMEGA_MAX_CALL_DEPTH)
      fail("native call stack limit exhausted");
    ++active_calls;
    Value *result = make_closure(natural_step_code, env_cons(function, NULL), 0);
    --active_calls;
    return result;
  }
  if (function != NULL && function->value_kind == VALUE_STRING && type_application) {
    if (active_calls == FOMEGA_MAX_CALL_DEPTH)
      fail("native call stack limit exhausted");
    ++active_calls;
    Value *result = string_type_adapter(env_cons(function, NULL), argument);
    --active_calls;
    return result;
  }
  if (function != NULL && function->value_kind == VALUE_RESULT && type_application) {
    if (active_calls == FOMEGA_MAX_CALL_DEPTH)
      fail("native call stack limit exhausted");
    ++active_calls;
    Value *result = make_closure(result_after_type_code,
      env_cons(function, NULL), 0);
    --active_calls;
    return result;
  }
  if (function != NULL && function->value_kind == VALUE_LIST && type_application) {
    if (active_calls == FOMEGA_MAX_CALL_DEPTH)
      fail("native call stack limit exhausted");
    ++active_calls;
    Value *result = make_closure(list_after_type_code,
      env_cons(function, NULL), 0);
    --active_calls;
    return result;
  }
  if (function == NULL || function->value_kind != VALUE_CLOSURE ||
      function->code == NULL) fail("invalid function value");
  if (function->is_type_lambda != type_application)
    fail(type_application ? "type application of a term-level closure" :
      "term application of a type-level closure");
  if (active_calls == FOMEGA_MAX_CALL_DEPTH)
    fail("native call stack limit exhausted");
  ++active_calls;
  Value *result = function->code(function->environment, argument);
  --active_calls;
  return result;
}
static Value *result_after_error_code(Env *, Value *);
static Value *result_after_type_code(Env *environment, Value *on_error) {
  return make_closure(result_after_error_code,
    env_cons(on_error, environment), 0);
}
static Value *result_after_error_code(Env *environment, Value *on_success) {
  Value *on_error = env_at(environment, 0);
  Value *result = env_at(environment, 1);
  Value *handler = result->marker ? on_success : on_error;
  return apply(handler, result->next, 0);
}
static Value *list_after_cons_code(Env *, Value *);
static Value *list_after_type_code(Env *environment, Value *on_cons) {
  return make_closure(list_after_cons_code,
    env_cons(on_cons, environment), 0);
}
static Value *list_after_cons_code(Env *environment, Value *on_nil) {
  Value *on_cons = env_at(environment, 0);
  Value *list = env_at(environment, 1);
  if (list->value_kind != VALUE_LIST) fail("invalid runtime argument list");
  size_t count = list->byte_count;
  Value **nodes = (Value **)malloc((count == 0 ? 1 : count) * sizeof(Value *));
  if (nodes == NULL) fail("out of memory");
  Value *node = list;
  for (size_t index = 0; index < count; ++index) {
    if (node->value_kind != VALUE_LIST || node->marker != 1) {
      free(nodes); fail("invalid runtime argument list");
    }
    nodes[index] = node;
    node = node->next;
  }
  if (node == NULL || node->value_kind != VALUE_LIST || node->marker != 0) {
    free(nodes); fail("invalid runtime argument list");
  }
  Value *result = on_nil;
  for (size_t index = count; index > 0; --index) {
    tick();
    Value *after_head = apply(on_cons, nodes[index - 1]->head, 0);
    result = apply(after_head, result, 0);
  }
  free(nodes);
  return result;
}
static Value *natural_step_code(Env *, Value *);
static Value *natural_initial_code(Env *, Value *);
static Value *runtime_string_after_cons_code(Env *, Value *);
static Value *natural_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(natural_step_code, environment, 0);
}
static Value *natural_step_code(Env *environment, Value *step) {
  return make_closure(natural_initial_code, env_cons(step, environment), 0);
}
static Value *natural_initial_code(Env *environment, Value *initial) {
  Value *step = env_at(environment, 0);
  int count = env_at(environment, 1)->marker;
  Value *result = initial;
  for (int i = 0; i < count; ++i) {
    tick();
    result = apply(step, result, 0);
  }
  return result;
}
static Value *counter_step_code(Env *environment, Value *argument) {
  (void)environment;
  if (argument == NULL || argument->value_kind != VALUE_MARKER ||
      argument->marker < 0 || argument->marker >= 255)
    fail("Byte value is outside 0..255");
  return make_marker(argument->marker + 1);
}
static int decode_byte(Value *byte) {
  if (byte != NULL && byte->value_kind == VALUE_BYTE_NAT) {
    if (byte->marker < 0 || byte->marker > 255)
      fail("Byte value is outside 0..255");
    return byte->marker;
  }
  Value *after_type = apply(byte, NULL, 1);
  Value *after_step = apply(after_type,
    make_closure(counter_step_code, NULL, 0), 0);
  Value *result = apply(after_step, make_marker(0), 0);
  if (result == NULL || result->value_kind != VALUE_MARKER ||
      result->marker < 0 || result->marker > 255)
    fail("value is not a Church Byte");
  return result->marker;
}
static Value *index_counter_step_code(Env *environment, Value *argument) {
  (void)environment;
  if (argument == NULL || argument->value_kind != VALUE_MARKER ||
      argument->marker < 0 || argument->marker >= FOMEGA_INDEX_MAX)
    fail("Index value is outside 0..1048577");
  return make_marker(argument->marker + 1);
}
static int decode_index(Value *index) {
  if (index != NULL && index->value_kind == VALUE_INDEX) {
    if (index->marker < 0 || index->marker > FOMEGA_INDEX_MAX)
      fail("Index value is outside 0..1048577");
    return index->marker;
  }
  Value *after_type = apply(index, NULL, 1);
  Value *after_step = apply(after_type,
    make_closure(index_counter_step_code, NULL, 0), 0);
  Value *result = apply(after_step, make_marker(0), 0);
  if (result == NULL || result->value_kind != VALUE_MARKER ||
      result->marker < 0 || result->marker > FOMEGA_INDEX_MAX)
    fail("value is not a Church Index");
  return result->marker;
}
static Value *runtime_string_after_type_code(Env *environment, Value *cons) {
  return make_closure(runtime_string_after_cons_code,
    env_cons(cons, environment), 0);
}
static Value *runtime_string_after_cons_code(Env *environment, Value *nil) {
  Value *string = env_at(environment, 1);
  Value *cons = env_at(environment, 0);
  if (string->value_kind != VALUE_STRING) fail("invalid runtime String");
  Value *result = nil;
  if (string->byte_count > 1048576) fail("String value exceeds 1 MiB limit");
  for (size_t index = string->byte_count; index > 0; --index) {
    tick();
    Value *byte = make_church_natural((int)string->bytes[index - 1]);
    result = apply(apply(cons, byte, 0), result, 0);
  }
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
static Value *false_no_code(Env *environment, Value *argument) {
  (void)environment; return argument;
}
static Value *false_yes_code(Env *environment, Value *argument) {
  return make_closure(false_no_code, env_cons(argument, environment), 0);
}
static Value *false_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(false_yes_code, environment, 0);
}
static Value *make_false(void) { return make_closure(false_type_code, NULL, 1); }
static Value *make_boolean(int value) { return value ? make_true() : make_false(); }
static Value *exit_continuation_code(Env *environment, Value *argument) {
  (void)environment; return argument;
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
static Value *runtime_string_output_cons_tail_code(Env *environment, Value *rest) {
  if (rest->byte_count >= 1048576) {
    string_collection_overflow = 1;
    return rest;
  }
  return make_byte_node(decode_byte(env_at(environment, 0)), rest);
}
static Value *runtime_string_output_cons_code(Env *environment, Value *byte) {
  (void)environment;
  return make_closure(runtime_string_output_cons_tail_code,
    env_cons(byte, NULL), 0);
}
static int valid_utf8_bytes(const unsigned char *bytes, size_t length) {
  size_t index = 0;
  while (index < length) {
    unsigned char first = bytes[index];
    if (first <= 0x7f) { ++index; continue; }
    if (first >= 0xc2 && first <= 0xdf && index + 1 < length &&
        (bytes[index + 1] & 0xc0) == 0x80) { index += 2; continue; }
    if (first == 0xe0 && index + 2 < length && bytes[index + 1] >= 0xa0 &&
        bytes[index + 1] <= 0xbf && (bytes[index + 2] & 0xc0) == 0x80) {
      index += 3; continue;
    }
    if (((first >= 0xe1 && first <= 0xec) || (first >= 0xee && first <= 0xef)) &&
        index + 2 < length && (bytes[index + 1] & 0xc0) == 0x80 &&
        (bytes[index + 2] & 0xc0) == 0x80) { index += 3; continue; }
    if (first == 0xed && index + 2 < length && bytes[index + 1] >= 0x80 &&
        bytes[index + 1] <= 0x9f && (bytes[index + 2] & 0xc0) == 0x80) {
      index += 3; continue;
    }
    if (first == 0xf0 && index + 3 < length && bytes[index + 1] >= 0x90 &&
        bytes[index + 1] <= 0xbf && (bytes[index + 2] & 0xc0) == 0x80 &&
        (bytes[index + 3] & 0xc0) == 0x80) { index += 4; continue; }
    if (first >= 0xf1 && first <= 0xf3 && index + 3 < length &&
        (bytes[index + 1] & 0xc0) == 0x80 &&
        (bytes[index + 2] & 0xc0) == 0x80 &&
        (bytes[index + 3] & 0xc0) == 0x80) { index += 4; continue; }
    if (first == 0xf4 && index + 3 < length && bytes[index + 1] >= 0x80 &&
        bytes[index + 1] <= 0x8f && (bytes[index + 2] & 0xc0) == 0x80 &&
        (bytes[index + 3] & 0xc0) == 0x80) { index += 4; continue; }
    return 0;
  }
  return 1;
}
#define FOMEGA_MAX_ARGUMENTS 4096
#define FOMEGA_MAX_ARGUMENT_BYTES 65536
#define FOMEGA_MAX_ARGUMENT_TOTAL_BYTES 1048576
static Value *argument_error(const char *message) {
  return make_result(0, make_string((const unsigned char *)message, strlen(message)));
}
static Value *runtime_arguments_result(void) {
  if (runtime_argc < 1 || runtime_argv == NULL)
    return argument_error("argument vector is unavailable");
  size_t count = (size_t)(runtime_argc - 1);
  if (count > FOMEGA_MAX_ARGUMENTS)
    return argument_error("argument count exceeds 4096");
  Value **arguments = (Value **)calloc(count == 0 ? 1 : count, sizeof(Value *));
  if (arguments == NULL) fail("out of memory");
  size_t total_bytes = 0;
  for (size_t index = 0; index < count; ++index) {
    const unsigned char *argument =
      (const unsigned char *)runtime_argv[index + 1];
    if (argument == NULL) { free(arguments); return argument_error("argument vector contains a null entry"); }
    size_t length = 0;
    while (length <= FOMEGA_MAX_ARGUMENT_BYTES && argument[length] != 0)
      ++length;
    if (length > FOMEGA_MAX_ARGUMENT_BYTES) {
      free(arguments); return argument_error("an argument exceeds 65536 bytes");
    }
    if (length > FOMEGA_MAX_ARGUMENT_TOTAL_BYTES - total_bytes) {
      free(arguments); return argument_error("arguments exceed 1 MiB total");
    }
    total_bytes += length;
    if (!valid_utf8_bytes(argument, length)) {
      free(arguments); return argument_error("an argument is not valid UTF-8");
    }
    arguments[index] = make_string(argument, length);
  }
  Value *list = make_list_nil();
  for (size_t index = count; index > 0; --index)
    list = make_list_node(arguments[index - 1], list);
  free(arguments);
  return make_result(1, list);
}
static Value *runtime_arguments_action_code(Env *environment, Value *continuation) {
  (void)environment;
  return apply(continuation, runtime_arguments_result(), 0);
}
static Value *runtime_get_args_type_code(Env *environment, Value *argument) {
  (void)environment; (void)argument;
  return make_closure(runtime_arguments_action_code, NULL, 0);
}
static Value *runtime_get_args(void) {
  return make_closure(runtime_get_args_type_code, NULL, 1);
}
static unsigned char *collect_string_bytes(Value *value, size_t *length,
    int *too_large) {
  *too_large = 0;
  if (value != NULL && value->value_kind == VALUE_STRING) {
    *length = value->byte_count;
    if (*length > 1048576) { *too_large = 1; return NULL; }
    unsigned char *copy = (unsigned char *)malloc(*length == 0 ? 1 : *length);
    if (copy == NULL) fail("out of memory");
    if (*length != 0) memcpy(copy, value->bytes, *length);
    return copy;
  }
  string_collection_overflow = 0;
  Value *after_type = apply(value, NULL, 1);
  Value *after_cons = apply(after_type,
    make_closure(runtime_string_output_cons_code, NULL, 0), 0);
  Value *nodes = apply(after_cons, make_byte_nil(), 0);
  if (nodes == NULL || (nodes->value_kind != VALUE_BYTE_NIL &&
      nodes->value_kind != VALUE_BYTE_NODE)) fail("value is not a String");
  if (string_collection_overflow) {
    *length = 1048577; *too_large = 1; return NULL;
  }
  *length = nodes->byte_count;
  unsigned char *copy = (unsigned char *)malloc(*length == 0 ? 1 : *length);
  if (copy == NULL) fail("out of memory");
  size_t index = 0;
  for (Value *node = nodes; node->value_kind == VALUE_BYTE_NODE; node = node->next)
    copy[index++] = (unsigned char)node->marker;
  if (index != *length) fail("invalid runtime String list");
  return copy;
}
static Value *filesystem_error(const char *operation, const char *detail) {
  char message[256];
  int written = snprintf(message, sizeof(message), "%%s: %%s", operation, detail);
  if (written < 0) fail("could not format filesystem error");
  size_t length = (size_t)written;
  if (length >= sizeof(message)) length = sizeof(message) - 1;
  return make_result(0, make_string((const unsigned char *)message, length));
}
static char *filesystem_path(Value *path_value, const char **error) {
  size_t length = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(path_value, &length, &too_large);
  if (too_large) {
    free(bytes); *error = "path exceeds 1 MiB limit"; return NULL;
  }
  if (!valid_utf8_bytes(bytes, length)) {
    free(bytes);
    *error = "path is not valid UTF-8"; return NULL;
  }
  if (memchr(bytes, 0, length) != NULL) {
    free(bytes);
    *error = "path contains NUL byte"; return NULL;
  }
  char *path = (char *)malloc(length + 1);
  if (path == NULL) { free(bytes); fail("out of memory"); }
  if (length != 0) memcpy(path, bytes, length);
  path[length] = '\0';
  free(bytes);
  return path;
}
static Value *read_file_result(Value *path_value) {
  const char *path_error = NULL;
  char *path = filesystem_path(path_value, &path_error);
  if (path == NULL) return filesystem_error("readFile", path_error);
  FILE *file = fopen(path, "rb");
  int open_errno = errno;
  free(path);
  if (file == NULL) return filesystem_error("readFile", strerror(open_errno));
  const size_t limit = 1048576;
  unsigned char *bytes = (unsigned char *)malloc(limit + 1);
  if (bytes == NULL) fail("out of memory");
  size_t length = fread(bytes, 1, limit + 1, file);
  if (ferror(file)) {
    int saved_errno = errno; if (saved_errno == 0) saved_errno = EIO;
    (void)fclose(file);
    return filesystem_error("readFile", strerror(saved_errno));
  }
  if (length > limit) {
    (void)fclose(file);
    return filesystem_error("readFile", "file exceeds 1 MiB limit");
  }
  if (fclose(file) != 0) return filesystem_error("readFile", strerror(errno));
  if (!valid_utf8_bytes(bytes, length))
    return filesystem_error("readFile", "file is not valid UTF-8");
  return make_result(1, make_string(bytes, length));
}
static Value *canonicalize_path_result(Value *path_value) {
  const char *path_error = NULL;
  char *path = filesystem_path(path_value, &path_error);
  if (path == NULL) return filesystem_error("canonicalizePath", path_error);
  char *canonical = realpath(path, NULL);
  if (canonical == NULL) {
    int saved_errno = errno;
    free(path);
    return filesystem_error("canonicalizePath", strerror(saved_errno));
  }
  size_t canonical_length = strlen(canonical);
  if (canonical_length > 1048576) {
    free(canonical);
    free(path);
    return filesystem_error("canonicalizePath", "resolved path exceeds 1 MiB limit");
  }
  if (!valid_utf8_bytes((const unsigned char *)canonical, canonical_length)) {
    free(canonical);
    free(path);
    return filesystem_error("canonicalizePath", "resolved path is not valid UTF-8");
  }
  Value *result = make_result(1,
    make_string((const unsigned char *)canonical, canonical_length));
  free(canonical);
  free(path);
  return result;
}
static Value *write_file_result(Value *path_value, Value *contents_value) {
  const char *path_error = NULL;
  char *path = filesystem_path(path_value, &path_error);
  if (path == NULL) return filesystem_error("writeFile", path_error);
  size_t length = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(contents_value, &length, &too_large);
  if (too_large || length > 1048576)
    return filesystem_error("writeFile", "content exceeds 1 MiB limit");
  if (!valid_utf8_bytes(bytes, length))
    return filesystem_error("writeFile", "content is not valid UTF-8");
  FILE *file = fopen(path, "wb");
  int open_errno = errno;
  free(path);
  if (file == NULL) return filesystem_error("writeFile", strerror(open_errno));
  int failed = (length != 0 && fwrite(bytes, 1, length, file) != length);
  if (!failed && fflush(file) == EOF) failed = 1;
  int saved_errno = failed ? errno : 0;
  if (failed && saved_errno == 0) saved_errno = EIO;
  if (fclose(file) != 0 && !failed) {
    failed = 1; saved_errno = errno; if (saved_errno == 0) saved_errno = EIO;
  }
  if (failed) return filesystem_error("writeFile", strerror(saved_errno));
  return make_result(1, make_unit());
}
static int exec_without_shell(const char *program, char *const arguments[]) {
  if (strchr(program, '/') != NULL) return execve(program, arguments, environ);
  const char *search_path = getenv("PATH");
  if (search_path == NULL) search_path = "/bin:/usr/bin";
  size_t program_length = strlen(program);
  int denied = 0;
  const char *directory = search_path;
  for (;;) {
    const char *separator = strchr(directory, ':');
    size_t directory_length = separator == NULL
      ? strlen(directory) : (size_t)(separator - directory);
    size_t separator_length = directory_length == 0 ? 0 : 1;
    if (directory_length > 1048576 ||
        separator_length > 1048576 - directory_length ||
        program_length > 1048576 - directory_length - separator_length) {
      errno = ENAMETOOLONG; return -1;
    }
    size_t candidate_length = program_length + directory_length + separator_length;
    char *candidate = (char *)malloc(candidate_length + 1);
    if (candidate == NULL) { errno = ENOMEM; return -1; }
    if (directory_length == 0) {
      memcpy(candidate, program, program_length);
    } else {
      memcpy(candidate, directory, directory_length);
      candidate[directory_length] = '/';
      memcpy(candidate + directory_length + 1, program, program_length);
    }
    candidate[candidate_length] = '\0';
    (void)execve(candidate, arguments, environ);
    int saved_errno = errno;
    free(candidate);
    if (saved_errno == EACCES) denied = 1;
    else if (saved_errno != ENOENT && saved_errno != ENOTDIR) {
      errno = saved_errno; return -1;
    }
    if (separator == NULL) break;
    directory = separator + 1;
  }
  errno = denied ? EACCES : ENOENT;
  return -1;
}
static Value *process_args_after_head_code(Env *environment, Value *tail) {
  if (tail == NULL || tail->value_kind != VALUE_LIST)
    fail("invalid process argument-list accumulator");
  if (tail->byte_count >= 4096) {
    process_argument_list_overflow = 1;
    return tail;
  }
  return make_list_node(env_at(environment, 0), tail);
}
static Value *process_args_cons_code(Env *environment, Value *head) {
  (void)environment;
  return make_closure(process_args_after_head_code,
    env_cons(head, NULL), 0);
}
static Value *collect_process_args(Value *arguments) {
  process_argument_list_overflow = 0;
  if (arguments != NULL && arguments->value_kind == VALUE_LIST) {
    if (arguments->byte_count > 4096) process_argument_list_overflow = 1;
    return arguments;
  }
  Value *after_type = apply(arguments, NULL, 1);
  Value *after_cons = apply(after_type,
    make_closure(process_args_cons_code, NULL, 0), 0);
  return apply(after_cons, make_list_nil(), 0);
}
static char *process_string_to_c(Value *value, size_t maximum_bytes,
    const char *large_message, const char *utf8_message,
    const char *nul_message, const char **error) {
  size_t length = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(value, &length, &too_large);
  if (too_large || length > maximum_bytes) {
    *error = large_message; return NULL;
  }
  if (!valid_utf8_bytes(bytes, length)) {
    *error = utf8_message; return NULL;
  }
  if (memchr(bytes, 0, length) != NULL) {
    *error = nul_message; return NULL;
  }
  char *result = (char *)malloc(length + 1);
  if (result == NULL) fail("out of memory");
  if (length != 0) memcpy(result, bytes, length);
  result[length] = '\0';
  return result;
}
static int wait_for_process(pid_t child, int *status) {
  for (;;) {
    pid_t waited = waitpid(child, status, 0);
    if (waited == child) return 0;
    if (waited < 0 && errno == EINTR) continue;
    return -1;
  }
}
static Value *process_errno_result(const char *message, int error_number) {
  char detail[160];
  int length = snprintf(detail, sizeof(detail), "%%s (errno %%d)",
    message, error_number);
  if (length < 0) fail("could not format process error");
  size_t used = (size_t)length;
  if (used >= sizeof(detail)) used = sizeof(detail) - 1;
  return filesystem_error("runProcess", detail);
}
static Value *run_process_result(Value *program_value, Value *arguments_value) {
  const char *input_error = NULL;
  char *program = process_string_to_c(program_value, 1048576,
    "executable path exceeds 1 MiB", "executable path is not valid UTF-8",
    "executable path contains NUL byte", &input_error);
  if (program == NULL) return filesystem_error("runProcess", input_error);
  if (program[0] == '\0') {
    free(program); return filesystem_error("runProcess", "executable path is empty");
  }
  Value *argument_list = collect_process_args(arguments_value);
  if (process_argument_list_overflow) {
    free(program); return filesystem_error("runProcess", "argument count exceeds 4096");
  }
  size_t argument_count = argument_list->byte_count;
  char **arguments = (char **)calloc(argument_count + 2, sizeof(char *));
  if (arguments == NULL) fail("out of memory");
  arguments[0] = program;
  size_t total_bytes = 0;
  Value *node = argument_list;
  size_t converted = 0;
  while (node != NULL && node->marker == 1) {
    if (node->value_kind != VALUE_LIST || converted >= argument_count) {
      for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
      free(arguments); return filesystem_error("runProcess", "invalid Args list");
    }
    char *argument = process_string_to_c(node->head, 65536,
      "an argument exceeds 65536 bytes", "an argument is not valid UTF-8",
      "an argument contains NUL byte", &input_error);
    if (argument == NULL) {
      for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
      free(arguments); return filesystem_error("runProcess", input_error);
    }
    size_t length = strlen(argument);
    if (length > 1048576 - total_bytes) {
      free(argument);
      for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
      free(arguments); return filesystem_error("runProcess", "arguments exceed 1 MiB total");
    }
    total_bytes += length;
    arguments[converted + 1] = argument;
    ++converted;
    node = node->next;
  }
  if (node == NULL || node->value_kind != VALUE_LIST || node->marker != 0 ||
      converted != argument_count) {
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments); return filesystem_error("runProcess", "invalid Args list");
  }

  int status_pipe[2];
  if (pipe(status_pipe) != 0) {
    int saved_errno = errno;
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments); return process_errno_result("could not create launch-status pipe", saved_errno);
  }
  int descriptor_flags = fcntl(status_pipe[1], F_GETFD);
  if (descriptor_flags < 0 ||
      fcntl(status_pipe[1], F_SETFD, descriptor_flags | FD_CLOEXEC) < 0) {
    int saved_errno = errno;
    close(status_pipe[0]); close(status_pipe[1]);
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments); return process_errno_result("could not configure launch-status pipe", saved_errno);
  }
  pid_t child = fork();
  if (child < 0) {
    int saved_errno = errno;
    close(status_pipe[0]); close(status_pipe[1]);
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments); return process_errno_result("could not start process", saved_errno);
  }
  if (child == 0) {
    close(status_pipe[0]);
    exec_without_shell(program, arguments);
    int child_errno = errno;
    const unsigned char *bytes = (const unsigned char *)&child_errno;
    size_t written = 0;
    while (written < sizeof(child_errno)) {
      ssize_t count = write(status_pipe[1], bytes + written, sizeof(child_errno) - written);
      if (count > 0) written += (size_t)count;
      else if (count < 0 && errno == EINTR) continue;
      else break;
    }
    _exit(127);
  }
  close(status_pipe[1]);
  int child_errno = 0;
  size_t received = 0;
  int pipe_error = 0;
  while (received < sizeof(child_errno)) {
    ssize_t count = read(status_pipe[0],
      ((unsigned char *)&child_errno) + received, sizeof(child_errno) - received);
    if (count > 0) received += (size_t)count;
    else if (count == 0) break;
    else if (errno == EINTR) continue;
    else { pipe_error = errno; break; }
  }
  close(status_pipe[0]);
  if (pipe_error != 0 || (received != 0 && received != sizeof(child_errno))) {
    (void)kill(child, SIGKILL);
    int ignored_status = 0;
    (void)wait_for_process(child, &ignored_status);
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments);
    return process_errno_result("could not read launch status",
      pipe_error != 0 ? pipe_error : EIO);
  }
  if (received == sizeof(child_errno)) {
    int ignored_status = 0;
    (void)wait_for_process(child, &ignored_status);
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments);
    return process_errno_result("could not execute program", child_errno);
  }
  int status = 0;
  if (wait_for_process(child, &status) != 0) {
    int saved_errno = errno;
    for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
    free(arguments); return process_errno_result("could not wait for process", saved_errno);
  }
  for (size_t i = 0; i <= converted; ++i) free(arguments[i]);
  free(arguments);
  if (WIFEXITED(status)) {
    if (WEXITSTATUS(status) == 0) return make_result(1, make_unit());
    char detail[96];
    int length = snprintf(detail, sizeof(detail), "process exited with status %%d",
      WEXITSTATUS(status));
    if (length < 0) fail("could not format process status");
    size_t used = (size_t)length;
    if (used >= sizeof(detail)) used = sizeof(detail) - 1;
    return filesystem_error("runProcess", detail);
  }
  if (WIFSIGNALED(status)) {
    char detail[96];
    int length = snprintf(detail, sizeof(detail), "process terminated by signal %%d",
      WTERMSIG(status));
    if (length < 0) fail("could not format process status");
    size_t used = (size_t)length;
    if (used >= sizeof(detail)) used = sizeof(detail) - 1;
    return filesystem_error("runProcess", detail);
  }
  return filesystem_error("runProcess", "process ended with an unknown status");
}
static Value *runtime_process_action_code(Env *environment, Value *continuation) {
  Value *arguments = env_at(environment, 0);
  Value *program = env_at(environment, 1);
  return apply(continuation, run_process_result(program, arguments), 0);
}
static Value *runtime_process_io_type_code(Env *environment, Value *argument) {
  (void)argument;
  return make_closure(runtime_process_action_code, environment, 0);
}
static Value *runtime_process_args_code(Env *environment, Value *arguments) {
  return make_closure(runtime_process_io_type_code,
    env_cons(arguments, environment), 1);
}
static Value *runtime_process_program_code(Env *environment, Value *program) {
  (void)environment;
  return make_closure(runtime_process_args_code, env_cons(program, NULL), 0);
}
static Value *runtime_run_process(void) {
  return make_closure(runtime_process_program_code, NULL, 0);
}
static Value *runtime_io_string_action_code(Env *environment, Value *continuation) {
  Value *value = env_at(environment, 0);
  size_t byte_count = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(value, &byte_count, &too_large);
  if (too_large) fail("String value exceeds 1 MiB limit");
  if (!valid_utf8_bytes(bytes, byte_count)) fail("String contains invalid UTF-8");
  if ((byte_count != 0 && fwrite(bytes, 1, byte_count, stdout) != byte_count) ||
      fflush(stdout) == EOF)
    fail("stdout write failed");
  return apply(continuation, make_unit(), 0);
}
static Value *runtime_io_string_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(runtime_io_string_action_code, environment, 0);
}
static Value *runtime_write_string_code(Env *environment, Value *argument) {
  (void)environment;
  return make_closure(runtime_io_string_type_code, env_cons(argument, NULL), 1);
}
static Value *runtime_write_string(void) {
  return make_closure(runtime_write_string_code, NULL, 0);
}
static Value *runtime_io_read_file_action_code(Env *environment, Value *continuation) {
  Value *result = read_file_result(env_at(environment, 0));
  return apply(continuation, result, 0);
}
static Value *runtime_io_read_file_type_code(Env *environment, Value *argument) {
  (void)argument; return make_closure(runtime_io_read_file_action_code, environment, 0);
}
static Value *runtime_read_file_code(Env *environment, Value *path) {
  (void)environment;
  return make_closure(runtime_io_read_file_type_code, env_cons(path, NULL), 1);
}
static Value *runtime_read_file(void) {
  return make_closure(runtime_read_file_code, NULL, 0);
}
static Value *runtime_io_canonicalize_path_action_code(Env *environment,
    Value *continuation) {
  Value *result = canonicalize_path_result(env_at(environment, 0));
  return apply(continuation, result, 0);
}
static Value *runtime_io_canonicalize_path_type_code(Env *environment,
    Value *argument) {
  (void)argument;
  return make_closure(runtime_io_canonicalize_path_action_code, environment, 0);
}
static Value *runtime_canonicalize_path_code(Env *environment, Value *path) {
  (void)environment;
  return make_closure(runtime_io_canonicalize_path_type_code,
    env_cons(path, NULL), 1);
}
static Value *runtime_canonicalize_path(void) {
  return make_closure(runtime_canonicalize_path_code, NULL, 0);
}
static Value *runtime_io_write_file_action_code(Env *environment, Value *continuation) {
  Value *path = env_at(environment, 1);
  Value *contents = env_at(environment, 0);
  return apply(continuation, write_file_result(path, contents), 0);
}
static Value *runtime_io_write_file_type_code(Env *environment, Value *argument) {
  (void)argument;
  return make_closure(runtime_io_write_file_action_code, environment, 0);
}
static Value *runtime_write_file_contents_code(Env *environment, Value *contents) {
  return make_closure(runtime_io_write_file_type_code,
    env_cons(contents, environment), 1);
}
static Value *runtime_write_file_code(Env *environment, Value *path) {
  (void)environment;
  return make_closure(runtime_write_file_contents_code, env_cons(path, NULL), 0);
}
static Value *runtime_write_file(void) {
  return make_closure(runtime_write_file_code, NULL, 0);
}
static Value *runtime_bytes_fold_state_code(Env *environment, Value *initial) {
  Value *step = env_at(environment, 0);
  Value *string = env_at(environment, 1);
  size_t byte_count = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(string, &byte_count, &too_large);
  if (too_large) fail("String value exceeds 1 MiB limit");
  if (!valid_utf8_bytes(bytes, byte_count))
    fail("String contains invalid UTF-8");
  Value *state = initial;
  for (size_t index = 0; index < byte_count; ++index) {
    tick();
    Value *after_state = apply(step, state, 0);
    state = apply(after_state, make_church_natural((int)bytes[index]), 0);
  }
  free(bytes);
  return state;
}
static Value *runtime_bytes_fold_step_code(Env *environment, Value *step) {
  Value *string = env_at(environment, 0);
  return make_closure(runtime_bytes_fold_state_code,
    env_cons(step, env_cons(string, NULL)), 0);
}
static Value *runtime_bytes_fold_string_code(Env *environment, Value *string) {
  (void)environment;
  return make_closure(runtime_bytes_fold_step_code, env_cons(string, NULL), 0);
}
static Value *runtime_bytes_fold_type_code(Env *environment, Value *state_type) {
  (void)environment; (void)state_type;
  return make_closure(runtime_bytes_fold_string_code, NULL, 0);
}
static Value *runtime_fold_bytes_left(void) {
  return make_closure(runtime_bytes_fold_type_code, NULL, 1);
}
static Value *runtime_byte_equal_second_code(Env *environment, Value *right) {
  int left_value = decode_byte(env_at(environment, 0));
  int right_value = decode_byte(right);
  return make_boolean(left_value == right_value);
}
static Value *runtime_byte_equal_first_code(Env *environment, Value *left) {
  (void)environment;
  return make_closure(runtime_byte_equal_second_code,
    env_cons(left, NULL), 0);
}
static Value *runtime_byte_equal_native(void) {
  return make_closure(runtime_byte_equal_first_code, NULL, 0);
}
static Value *runtime_string_contains_byte_second_code(Env *environment, Value *byte) {
  Value *string = env_at(environment, 0);
  int expected = decode_byte(byte);
  size_t byte_count = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(string, &byte_count, &too_large);
  if (too_large) fail("String value exceeds 1 MiB limit");
  int found = 0;
  for (size_t index = 0; index < byte_count && !found; ++index) {
    tick();
    found = bytes[index] == expected;
  }
  free(bytes);
  return make_boolean(found);
}
static Value *runtime_string_contains_byte_first_code(Env *environment, Value *string) {
  (void)environment;
  return make_closure(runtime_string_contains_byte_second_code,
    env_cons(string, NULL), 0);
}
static Value *runtime_string_contains_byte_native(void) {
  return make_closure(runtime_string_contains_byte_first_code, NULL, 0);
}
static Value *runtime_path_equal_second_code(Env *environment, Value *right) {
  Value *left = env_at(environment, 0);
  size_t left_length = 0, right_length = 0;
  int left_too_large = 0, right_too_large = 0;
  unsigned char *left_bytes = collect_string_bytes(left, &left_length,
    &left_too_large);
  unsigned char *right_bytes = collect_string_bytes(right, &right_length,
    &right_too_large);
  if (left_too_large || right_too_large) fail("String value exceeds 1 MiB limit");
  int equal = left_length == right_length;
  for (size_t index = 0; equal && index < left_length; ++index) {
    tick();
    if (left_bytes[index] != right_bytes[index]) equal = 0;
  }
  free(left_bytes); free(right_bytes);
  return make_boolean(equal);
}
static Value *runtime_path_equal_first_code(Env *environment, Value *left) {
  (void)environment;
  return make_closure(runtime_path_equal_second_code, env_cons(left, NULL), 0);
}
static Value *runtime_path_equal_native(void) {
  return make_closure(runtime_path_equal_first_code, NULL, 0);
}
static Value *runtime_string_starts_with_second_code(Env *environment, Value *text) {
  Value *prefix = env_at(environment, 0);
  size_t prefix_length = 0, text_length = 0;
  int prefix_too_large = 0, text_too_large = 0;
  unsigned char *prefix_bytes = collect_string_bytes(prefix, &prefix_length,
    &prefix_too_large);
  unsigned char *text_bytes = collect_string_bytes(text, &text_length,
    &text_too_large);
  if (prefix_too_large || text_too_large)
    fail("String value exceeds 1 MiB limit");
  int matches = prefix_length <= text_length;
  for (size_t index = 0; matches && index < prefix_length; ++index) {
    tick();
    matches = prefix_bytes[index] == text_bytes[index];
  }
  free(prefix_bytes); free(text_bytes);
  return make_boolean(matches);
}
static Value *runtime_string_starts_with_first_code(Env *environment, Value *prefix) {
  (void)environment;
  return make_closure(runtime_string_starts_with_second_code,
    env_cons(prefix, NULL), 0);
}
static Value *runtime_string_starts_with_native(void) {
  return make_closure(runtime_string_starts_with_first_code, NULL, 0);
}
static Value *runtime_index_zero(void) { return make_index_value(0); }
static Value *runtime_index_limit(void) { return make_index_value(FOMEGA_INDEX_MAX); }
static Value *runtime_index_succ_code(Env *environment, Value *index) {
  (void)environment;
  int count = decode_index(index);
  if (count == FOMEGA_INDEX_MAX) fail("Index limit exceeded");
  tick();
  return make_index_value(count + 1);
}
static Value *runtime_index_succ(void) {
  return make_closure(runtime_index_succ_code, NULL, 0);
}
static Value *runtime_index_equal_second_code(Env *environment, Value *right) {
  int left_value = decode_index(env_at(environment, 0));
  int right_value = decode_index(right);
  tick();
  return make_boolean(left_value == right_value);
}
static Value *runtime_index_equal_first_code(Env *environment, Value *left) {
  (void)environment;
  return make_closure(runtime_index_equal_second_code,
    env_cons(left, NULL), 0);
}
static Value *runtime_index_equal(void) {
  return make_closure(runtime_index_equal_first_code, NULL, 0);
}
static int utf8_boundary(const unsigned char *bytes, size_t length, size_t offset) {
  return offset == 0 || offset == length || (bytes[offset] & 0xc0) != 0x80;
}
static Value *runtime_slice_string_end_code(Env *environment, Value *end_value) {
  Value *source = env_at(environment, 1);
  int start = decode_index(env_at(environment, 0));
  int end = decode_index(end_value);
  if (start > end) fail("String slice start exceeds end");
  size_t byte_count = 0;
  int too_large = 0;
  unsigned char *bytes = collect_string_bytes(source, &byte_count, &too_large);
  if (too_large) fail("String value exceeds 1 MiB limit");
  if ((size_t)end > byte_count) {
    free(bytes);
    fail("String slice end exceeds byte length");
  }
  for (size_t index = 0; index < byte_count; ++index) tick();
  if (!valid_utf8_bytes(bytes, byte_count)) {
    free(bytes);
    fail("String contains invalid UTF-8");
  }
  if (!utf8_boundary(bytes, byte_count, (size_t)start) ||
      !utf8_boundary(bytes, byte_count, (size_t)end)) {
    free(bytes);
    fail("String slice splits a UTF-8 code point");
  }
  size_t slice_length = (size_t)(end - start);
  for (size_t index = 0; index < slice_length; ++index) tick();
  Value *slice = make_string(bytes + start, slice_length);
  free(bytes);
  return slice;
}
static Value *runtime_slice_string_start_code(Env *environment, Value *start) {
  return make_closure(runtime_slice_string_end_code,
    env_cons(start, env_cons(env_at(environment, 0), NULL)), 0);
}
static Value *runtime_slice_string_code(Env *environment, Value *source) {
  (void)environment;
  return make_closure(runtime_slice_string_start_code, env_cons(source, NULL), 0);
}
static Value *runtime_slice_string(void) {
  return make_closure(runtime_slice_string_code, NULL, 0);
}
|} fuel

let emit_c ?(fuel = 1_000_000L) ?(observe_bool = false)
    ?(runtime_symbols = []) ?(runtime_literals = []) ?entrypoint term =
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
             (match List.assoc_opt name runtime_literals with
              | Some bytes ->
                  let literal = if bytes = "" then "\"\"" else
                    "\"" ^ String.concat "" (List.init (String.length bytes)
                      (fun index -> Printf.sprintf "\\%03o"
                        (Char.code bytes.[index]))) ^ "\"" in
                  Printf.sprintf
                    "  Value *%s = make_string((const unsigned char *)%s, %d);\n"
                    value literal (String.length bytes)
              | None ->
                  (match List.assoc_opt name runtime_symbols with
                   | Some "stdout.bool/v1" ->
                       Printf.sprintf "  Value *%s = runtime_write_bool();\n" value
                   | Some "stdout.utf8/v1" ->
                       Printf.sprintf "  Value *%s = runtime_write_string();\n" value
                   | Some "filesystem.read-utf8/v1" ->
                       Printf.sprintf "  Value *%s = runtime_read_file();\n" value
                   | Some "filesystem.canonicalize-path/v1" ->
                       Printf.sprintf "  Value *%s = runtime_canonicalize_path();\n" value
                   | Some "filesystem.path-equal/v1" ->
                       Printf.sprintf "  Value *%s = runtime_path_equal_native();\n" value
                   | Some "filesystem.write-utf8/v1" ->
                       Printf.sprintf "  Value *%s = runtime_write_file();\n" value
                   | Some "args.utf8-list/v1" ->
                       Printf.sprintf "  Value *%s = runtime_get_args();\n" value
                   | Some "process.direct/v1" ->
                       Printf.sprintf "  Value *%s = runtime_run_process();\n" value
                   | Some "bytes.string-fold-left/v1" ->
                       Printf.sprintf "  Value *%s = runtime_fold_bytes_left();\n" value
                   | Some "bytes.byte-equal/v1" ->
                       Printf.sprintf "  Value *%s = runtime_byte_equal_native();\n" value
                   | Some "bytes.string-equal/v1" ->
                       Printf.sprintf "  Value *%s = runtime_path_equal_native();\n" value
                   | Some "bytes.string-starts-with/v1" ->
                       Printf.sprintf "  Value *%s = runtime_string_starts_with_native();\n" value
                   | Some "bytes.string-contains-byte/v1" ->
                       Printf.sprintf "  Value *%s = runtime_string_contains_byte_native();\n" value
                   | Some "index.zero/v1" ->
                       Printf.sprintf "  Value *%s = runtime_index_zero();\n" value
                   | Some "index.limit/v1" ->
                       Printf.sprintf "  Value *%s = runtime_index_limit();\n" value
                   | Some "index.succ/v1" ->
                       Printf.sprintf "  Value *%s = runtime_index_succ();\n" value
                   | Some "index.equal/v1" ->
                       Printf.sprintf "  Value *%s = runtime_index_equal();\n" value
                   | Some "text.utf8-slice/v1" ->
                       Printf.sprintf "  Value *%s = runtime_slice_string();\n" value
                   | Some symbol -> raise (Unsupported ("unknown runtime symbol " ^ symbol))
                   | None -> raise (Unsupported ("free variable " ^ name))))), value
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
  (void)result_value;\n\
  return 0;\n" result
    | Termination -> "  (void)" ^ result ^ ";\n  return 0;\n"
  in
  c_prelude fuel ^ "\n" ^ prototypes ^ "\n" ^ functions ^
  "\nint main(int argc, char **argv) {\n  runtime_argc = argc;\n  runtime_argv = argv;\n  (void)unit_value;\n  Env *environment = NULL;\n" ^
  body_code ^ entry_code ^ "}\n"
