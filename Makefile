OCAMLC ?= ocamlc
SOURCES = syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml main.ml

.PHONY: all clean test
all: bootstrap

bootstrap: $(SOURCES)
	$(OCAMLC) -w +a-4-70 -o $@ $(SOURCES)

quotation-tests: syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml tests/quotation_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

typed-exp-tests: syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml tests/typed_exp_is_abs.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

test: bootstrap quotation-tests typed-exp-tests
	sh tests/run.sh
	./quotation-tests
	./typed-exp-tests

clean:
	rm -f bootstrap quotation-tests typed-exp-tests *.cmi *.cmo
