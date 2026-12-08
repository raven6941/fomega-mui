OCAMLC ?= ocamlc
SOURCES = syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml main.ml

.PHONY: all clean test
all: bootstrap

bootstrap: $(SOURCES)
	$(OCAMLC) -w +a-4-70 -o $@ $(SOURCES)

quotation-tests: syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml tests/quotation_test.ml
	$(OCAMLC) -w +a-4-70 -o $@ $^

test: bootstrap quotation-tests
	sh tests/run.sh
	./quotation-tests

clean:
	rm -f bootstrap quotation-tests *.cmi *.cmo
