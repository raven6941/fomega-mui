OCAMLC ?= ocamlc
SOURCES = syntax.ml parser.ml calculus.ml metaprogram.ml quotation.ml main.ml

.PHONY: all clean test
all: bootstrap

bootstrap: $(SOURCES)
	$(OCAMLC) -w +a-4-70 -o $@ $(SOURCES)

test: bootstrap
	sh tests/run.sh

clean:
	rm -f bootstrap *.cmi *.cmo
