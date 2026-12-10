OCAMLC ?= ocamlc
SOURCES = syntax.ml source_origin.ml parser.ml calculus.ml metaprogram.ml quotation.ml typed_exp.ml surface_expansion.ml module_system.ml main.ml

.PHONY: all clean test
all: bootstrap

bootstrap: $(SOURCES)
	$(OCAMLC) -I +unix -w +a-4-70 -o $@ unix.cma $(SOURCES)

quotation-tests: syntax.ml source_origin.ml parser.ml calculus.ml metaprogram.ml quotation.ml tests/quotation_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

typed-exp-tests: syntax.ml source_origin.ml parser.ml calculus.ml quotation.ml typed_exp.ml surface_expansion.ml tests/typed_exp_is_abs.ml
	$(OCAMLC) -I +unix -w +a-4-70 -o $@ unix.cma $^

elaboration-tests: syntax.ml source_origin.ml parser.ml calculus.ml tests/elaboration_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

binding-tests: syntax.ml source_origin.ml parser.ml calculus.ml tests/binding_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

binding-reference-tests: syntax.ml source_origin.ml parser.ml calculus.ml quotation.ml tests/binding_reference_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

parser-spans-tests: syntax.ml source_origin.ml parser.ml tests/parser_spans_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

lexical-identity-tests: syntax.ml source_origin.ml parser.ml calculus.ml tests/lexical_identity_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

contextual-tests: syntax.ml source_origin.ml parser.ml calculus.ml quotation.ml typed_exp.ml surface_expansion.ml tests/test_extension.ml tests/contextual_elaboration.ml
	$(OCAMLC) -I +unix -I tests -w +a-4-70 -o $@ unix.cma $^

module-contextual-tests: syntax.ml source_origin.ml parser.ml calculus.ml metaprogram.ml quotation.ml typed_exp.ml surface_expansion.ml module_system.ml tests/test_extension.ml tests/module_contextual_elaboration.ml
	$(OCAMLC) -I +unix -I tests -w +a-4-70 -o $@ unix.cma $^

generated-context-tests: syntax.ml source_origin.ml parser.ml calculus.ml metaprogram.ml quotation.ml typed_exp.ml surface_expansion.ml module_system.ml tests/test_extension.ml tests/generated_extension_contexts.ml
	$(OCAMLC) -I +unix -I tests -w +a-4-70 -o $@ unix.cma $^

test: bootstrap quotation-tests typed-exp-tests elaboration-tests binding-tests binding-reference-tests parser-spans-tests lexical-identity-tests contextual-tests module-contextual-tests generated-context-tests
	sh tests/run.sh
	./quotation-tests
	./typed-exp-tests
	./elaboration-tests
	./binding-tests
	./binding-reference-tests
	./parser-spans-tests
	./lexical-identity-tests
	./contextual-tests
	./module-contextual-tests
	./generated-context-tests

clean:
	rm -f bootstrap quotation-tests typed-exp-tests elaboration-tests binding-tests binding-reference-tests parser-spans-tests lexical-identity-tests contextual-tests module-contextual-tests generated-context-tests *.cmi *.cmo
