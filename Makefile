OCAMLC ?= ocamlc
CORE_SOURCES = $(addprefix src/core/,syntax.ml source_origin.ml parser.ml calculus.ml runtime_evaluator.ml native_c.ml metaprogram.ml quotation.ml typed_exp.ml surface_expansion.ml module_system.ml main.ml)

.PHONY: all clean test
all: bootstrap

bootstrap: $(CORE_SOURCES)
	$(OCAMLC) -I +unix -I src/core -w +a-4-70 -o $@ unix.cma $(CORE_SOURCES)

quotation-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/metaprogram.ml src/core/quotation.ml tests/quotation_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

typed-exp-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/quotation.ml src/core/typed_exp.ml src/core/surface_expansion.ml tests/typed_exp_is_abs.ml
	$(OCAMLC) -I +unix -I src/core -w +a-4-70 -o $@ unix.cma $^

elaboration-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml tests/elaboration_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

binding-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml tests/binding_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

binding-reference-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/quotation.ml tests/binding_reference_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

parser-spans-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml tests/parser_spans_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

sexp-reader-corpus-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml tests/sexp_reader_corpus_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

lexical-identity-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml tests/lexical_identity_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

contextual-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/quotation.ml src/core/typed_exp.ml src/core/surface_expansion.ml tests/test_extension.ml tests/contextual_elaboration.ml
	$(OCAMLC) -I +unix -I src/core -I tests -w +a-4-70 -o $@ unix.cma $^

module-contextual-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/metaprogram.ml src/core/quotation.ml src/core/typed_exp.ml src/core/surface_expansion.ml src/core/module_system.ml tests/test_extension.ml tests/module_contextual_elaboration.ml
	$(OCAMLC) -I +unix -I src/core -I tests -w +a-4-70 -o $@ unix.cma $^

generated-context-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/metaprogram.ml src/core/quotation.ml src/core/typed_exp.ml src/core/surface_expansion.ml src/core/module_system.ml tests/test_extension.ml tests/generated_extension_contexts.ml
	$(OCAMLC) -I +unix -I src/core -I tests -w +a-4-70 -o $@ unix.cma $^

runtime-semantics-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/runtime_evaluator.ml tests/runtime_semantics_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

native-c-tests: src/core/syntax.ml src/core/source_origin.ml src/core/parser.ml src/core/calculus.ml src/core/runtime_evaluator.ml src/core/native_c.ml tests/native_c_test.ml
	$(OCAMLC) -I src/core -w +a-4-70 -o $@ $^

test: bootstrap quotation-tests typed-exp-tests elaboration-tests binding-tests binding-reference-tests parser-spans-tests sexp-reader-corpus-tests lexical-identity-tests contextual-tests module-contextual-tests generated-context-tests runtime-semantics-tests native-c-tests
	sh tests/run.sh
	./quotation-tests
	./typed-exp-tests
	./elaboration-tests
	./binding-tests
	./binding-reference-tests
	./parser-spans-tests
	./sexp-reader-corpus-tests
	./lexical-identity-tests
	./contextual-tests
	./module-contextual-tests
	./generated-context-tests
	./runtime-semantics-tests
	./native-c-tests

clean:
	rm -f bootstrap quotation-tests typed-exp-tests elaboration-tests binding-tests binding-reference-tests parser-spans-tests sexp-reader-corpus-tests lexical-identity-tests contextual-tests module-contextual-tests generated-context-tests runtime-semantics-tests native-c-tests *.cmi *.cmo src/core/*.cmi src/core/*.cmo tests/*.cmi tests/*.cmo
