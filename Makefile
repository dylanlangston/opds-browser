SHELL := /bin/bash
PY := .venv/bin/python
PIP := .venv/bin/pip
STYLUA := tools/bin/stylua
SELENE := tools/bin/selene
LUAMIN := node_modules/.bin/luamin
LUA55 := tools/bin/lua5.5
LUA32 := tools/bin/lua32

STYLUA_VERSION := 2.7.0
SELENE_VERSION := 0.33.0
LUA_VERSION := 5.5.1
LUA_FILES := $(shell find src tests -name '*.lua' -not -path 'src/vendor/*')
PACKAGE := dist/opdsbrowser.xtapp
VERSION ?=
VERSION_ARG := $(if $(VERSION),--version $(VERSION),)

.PHONY: help setup bundle minify icon version format format-check lint test test-min test-lua55 test-lua32 bench bench-images bench-formats check shots flows package all clean distclean vendor-audit ci-local

help: ## Show this help.
	@grep -E '^[a-zA-Z0-9_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

setup: .venv tools/bin/stylua tools/bin/selene tools/bin/lua5.5 node_modules ## Install the pinned tools.

.venv:
	python3 -m venv .venv
	$(PIP) install -q --upgrade pip
	$(PIP) install -q -r requirements.txt

tools/bin/stylua:
	mkdir -p tools/bin /tmp/opds-tools
	curl -sSL -o /tmp/opds-tools/stylua.zip https://github.com/JohnnyMorganz/StyLua/releases/download/v$(STYLUA_VERSION)/stylua-linux-x86_64.zip
	unzip -o -q /tmp/opds-tools/stylua.zip -d /tmp/opds-tools
	mv /tmp/opds-tools/stylua $@
	chmod +x $@

tools/bin/selene:
	mkdir -p tools/bin /tmp/opds-tools
	curl -sSL -o /tmp/opds-tools/selene.zip https://github.com/KampfKarren/selene/releases/download/$(SELENE_VERSION)/selene-$(SELENE_VERSION)-linux.zip
	unzip -o -q /tmp/opds-tools/selene.zip -d /tmp/opds-tools
	mv /tmp/opds-tools/selene $@
	chmod +x $@

node_modules: package.json
	npm install --no-fund --no-audit

tools/bin/lua5.5:
	mkdir -p tools/bin /tmp/opds-tools
	curl -sSL -o /tmp/opds-tools/lua-$(LUA_VERSION).tar.gz https://www.lua.org/ftp/lua-$(LUA_VERSION).tar.gz
	tar -xzf /tmp/opds-tools/lua-$(LUA_VERSION).tar.gz -C /tmp/opds-tools
	$(MAKE) -C /tmp/opds-tools/lua-$(LUA_VERSION) -j4 posix
	cp /tmp/opds-tools/lua-$(LUA_VERSION)/src/lua $(LUA55)
	chmod +x $(LUA55)

tools/bin/lua32:
	rm -rf /tmp/opds-tools/lua32
	mkdir -p tools/bin /tmp/opds-tools/lua32
	curl -sSL -o /tmp/opds-tools/lua-$(LUA_VERSION).tar.gz https://www.lua.org/ftp/lua-$(LUA_VERSION).tar.gz
	tar -xzf /tmp/opds-tools/lua-$(LUA_VERSION).tar.gz -C /tmp/opds-tools/lua32
	$(MAKE) -C /tmp/opds-tools/lua32/lua-$(LUA_VERSION) -j4 posix CC="gcc -DLUA_32BITS"
	cp /tmp/opds-tools/lua32/lua-$(LUA_VERSION)/src/lua $(LUA32)
	chmod +x $(LUA32)

icon: ## Redraw icon.png (a book with a globe).
	$(PY) tools/icon.py

version: ## Print this build's date-based semver.
	$(PY) tools/version.py $(VERSION_ARG)

bundle: ## Build the Lua bundle from src/ into build/.
	$(PY) bundle.py

RAW_LAZY := lazy_img_svg lazy_img_webp

minify: bundle ## Minify the bundle and lazy modules into build/*.min.lua.
	rm -f build/lazy_img_svg.min.lua build/lazy_img_webp.min.lua
	node tools/minify.js build/index.lua > build/index.min.lua
	@for src in build/lazy_*.lua; do \
		[ -e "$$src" ] || continue; \
		case "$$src" in *.min.lua) continue;; esac; \
		base=$$(basename "$$src" .lua); \
		case " $(RAW_LAZY) " in *" $$base "*) continue;; esac; \
		node tools/minify.js "$$src" > "$${src%.lua}.min.lua" || exit 1; \
	done
	@wc -c build/index.lua build/index.min.lua build/lazy_*.lua build/lazy_*.min.lua

format: tools/bin/stylua ## Format the Lua sources.
	$(STYLUA) $(LUA_FILES)

format-check: tools/bin/stylua ## Fail if the Lua sources are not formatted.
	$(STYLUA) --check $(LUA_FILES)

lint: tools/bin/selene ## Lint the Lua sources.
	$(SELENE) src tests

test: bundle ## Lua unit tests and emulator UI tests.
	$(PY) tests/run_tests.py
	$(PY) tests/test_ui.py
	$(PY) tests/test_images.py
	$(PY) tests/test_site.py

test-min: minify ## Run the UI tests against the minified bundle.
	INKAPP_ENTRY=build/index.min.lua $(PY) tests/test_ui.py

test-lua32: $(LUA32) bundle ## Run the Lua unit tests on the 32-bit Lua number model (LUA_32BITS).
	$(LUA32) tests/run_tests.lua

test-lua55: $(LUA55) bundle ## Run the Lua unit tests on the device's Lua version.
	$(LUA55) tests/run_tests.lua

bench-images: bundle $(LUA55) ## Time the JPEG decoder and PNG encoder on a fixture.
	@$(LUA55) tools/bench_images.lua fixtures/bench_cover.jpg 20

bench-formats: bundle $(LUA55) ## Time the decode path for every image format.
	@$(PY) tools/bench_formats.py

bench: bundle minify $(LUA55) ## Load-time benchmark: unminified vs minified source.
	@$(LUA55) tools/bench.lua build/index.lua 20
	@$(LUA55) tools/bench.lua build/index.min.lua 20
	@if [ -x $(LUA32) ]; then $(LUA32) tools/bench.lua build/index.min.lua 20; fi

check: format-check lint test test-lua55 test-lua32 ## What CI runs.

shots: ## Screenshots of the app against live Project Gutenberg.
	$(PY) tools/shot.py

flows: ## Animated GIFs of the main user stories.
	$(PY) tools/record.py

package: test-min ## Build the installable .xtapp from the minified bundle.
	mkdir -p build/app dist
	cp icon.png build/app/
	$(PY) tools/version.py $(VERSION_ARG) --stamp manifest.json build/app/manifest.json
	cp build/index.min.lua build/app/index.lua
	rm -f build/app/lazy_*.lua
	@for src in build/lazy_*.lua; do \
		[ -e "$$src" ] || continue; \
		case "$$src" in *.min.lua) continue;; esac; \
		base=$$(basename "$$src" .lua); \
		case " $(RAW_LAZY) " in *" $$base "*) cp "$$src" "build/app/$$base.lua";; *) cp "$${src%.lua}.min.lua" "build/app/$$base.lua";; esac; \
	done
	$(PY) tools/xtpack.py build/app -o $(PACKAGE)

all: check package ## Everything.

ci-local: ## Run the GitHub Actions workflow locally with local-ci (needs Docker and Node 22+).
	npx --yes run-local-ci run --workflow .github/workflows/ci.yml

vendor-audit: ## Report which vendored libraries the bundle references.
	@grep -oE "VENDOR[.\[]['\"]?[A-Za-z]+" build/index.lua | sort | uniq -c | sort -rn

clean:
	rm -rf build dist

distclean: clean
	rm -rf tools/bin node_modules .venv
