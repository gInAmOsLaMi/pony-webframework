# Build harness for the re-implementation.
#
# This avoids `corral fetch` (which needs network) by pointing ponyc at a local
# package-staging directory `_build_pkgs` whose `templates`, `mare`, and
# `valbytes` entries are symlinks to the upstream clones under
# /home/pony/aslacradio/ponylang. Run `make sandbox` once, then `make test` /
# `make examples`.
#
# The exact commands used to validate this package during reverse-engineering:
#
#   ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv code/examples/smoke
#   ponyc -Dopenssl_3.0.x -p _build_pkgs -o /tmp/lv code/examples/counter
#   /tmp/lv/smoke                       # headless: PageRenderer + router + errors
#   /tmp/lv/counter &  python3 /tmp/ws_client.py   # live WebSocket split-render

PONYLANG ?= /home/pony/aslacradio/ponylang
OUT      ?= build
P        := _build_pkgs

EXAMPLES := counter todo echo smoke

.PHONY: all sandbox examples smoke run-smoke clean

all: examples

# Create the package-staging dir from local upstream clones (no network).
sandbox:
	rm -rf $(P)
	mkdir -p $(P)
	ln -s $(PONYLANG)/templates/templates $(P)/templates
	ln -s $(PONYLANG)/mare/mare          $(P)/mare
	ln -s $(PONYLANG)/valbytes/valbytes  $(P)/valbytes

examples: $(addprefix $(OUT)/,$(EXAMPLES))

$(OUT)/%: code/examples/%/main.pony | $(OUT) sandbox
	ponyc -Dopenssl_3.0.x -p $(P) -o $(OUT) code/examples/$*

$(OUT):
	mkdir -p $(OUT)

run-smoke: $(OUT)/smoke
	$(OUT)/smoke && echo "SMOKE OK"

clean:
	rm -rf $(OUT)
