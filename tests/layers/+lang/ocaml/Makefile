## "make" runs offline unit tests without installing packages.
## "make func_tests OCAML_ELPA=/path/to/elpa/VERSION/BRANCH" also needs
## Spacemacs base and OCaml packages there, and dune and utop in the
## current opam switch or on PATH.
## "make merlin_tests OCAML_ELPA=..." also checks completion and diagnostics
## with ocamlmerlin, dune, auto-completion and syntax-checking.
## "make client_tests OCAML_ELPA=..." uses dune, ocamllsp, auto-completion
## and both client layers. Use lsp_tests or eglot_tests for just one.
EMACS ?= emacs
ROOT := ../../../..
LAYER := $(ROOT)/layers/+lang/ocaml
OCAML_CLIENT :=
OCAML_TEST_SWITCH :=

.PHONY: test unit_tests func_tests merlin_tests client_tests lsp_tests eglot_tests
test: unit_tests
client_tests: lsp_tests eglot_tests

unit_tests: LOAD = $(ROOT)/core/core-jump.el $(LAYER)/config.el $(LAYER)/funcs.el $(wildcard *-utest.el)
# Avoid querying a real opam installation in tests of switch-specific state.
unit_tests: OCAML_TEST_SWITCH = ocaml-unit-test
func_tests: LOAD = $(ROOT)/early-init.el $(ROOT)/init.el $(wildcard *-ftest.el)
merlin_tests: LOAD = $(ROOT)/early-init.el $(ROOT)/init.el ocaml-merlin-itest.el
merlin_tests: OCAML_CLIENT = merlin
lsp_tests eglot_tests: LOAD = $(ROOT)/early-init.el $(ROOT)/init.el ocaml-client-itest.el
lsp_tests: OCAML_CLIENT = lsp
eglot_tests: OCAML_CLIENT = eglot

# A variable, since newer GNU Make passes the backslashes of a quoted multi-line
# recipe argument on to Emacs.
SETUP = (progn \
  (setenv "DUNE_BUILD_DIR" nil) \
  (setq user-emacs-directory (file-name-as-directory (getenv "HOME")) \
        package-user-dir (expand-file-name "elpa/develop/" user-emacs-directory) \
        package-enable-at-startup nil spacemacs-sync-packages nil \
        native-comp-jit-compilation nil) \
  (unless (equal "" (getenv "OCAML_GRAMMAR_DIR")) \
    (setq treesit-extra-load-path (list (getenv "OCAML_GRAMMAR_DIR")))) \
  (when (and (boundp (quote native-comp-eln-load-path)) \
             (fboundp (quote startup-redirect-eln-cache))) \
    (startup-redirect-eln-cache (expand-file-name "eln-cache/" user-emacs-directory))) \
  (require (quote package)) (package-load-all-descriptors))

unit_tests func_tests merlin_tests lsp_tests eglot_tests:
	@set -eu; \
	tmp=$${TMPDIR:-/tmp}; \
	runtime=$$(mktemp -d "$${tmp%/}/ocaml-tests.XXXXXXXX"); \
	trap 'rm -rf "$$runtime"' EXIT; \
	mkdir -p "$$runtime/elpa/develop"; \
	set --; \
	if [ "$@" != unit_tests ]; then \
	    test -d "$(OCAML_ELPA)" || { echo "Set OCAML_ELPA to the ELPA package directory"; exit 1; }; \
	    test -z "$$(find "$(OCAML_ELPA)" -type l -print -quit)" || { echo "Use a package directory without symlinks"; exit 1; }; \
	    cp -R "$(OCAML_ELPA)/." "$$runtime/elpa/develop/"; \
	    case "$(OCAML_CLIENT)" in \
	        merlin) tool=ocamlmerlin ;; \
	        lsp|eglot) tool=ocamllsp ;; \
	        *) tool=utop ;; \
	    esac; \
	    if bin=$$(opam var bin --readonly 2>/dev/null) && \
	       test -x "$$bin/$$tool" && test -x "$$bin/dune"; then \
	        set -- opam exec --readonly --; \
	    fi; \
	fi; \
	"$$@" env HOME="$$runtime" TMPDIR="$$runtime" XDG_CACHE_HOME="$$runtime/.cache" \
	OCAML_GRAMMAR_DIR="$(OCAML_GRAMMAR_DIR)" OCAML_TEST_CLIENT="$(OCAML_CLIENT)" \
	XDG_CONFIG_HOME="$$runtime/.config" XDG_DATA_HOME="$$runtime/.local/share" \
	XDG_STATE_HOME="$$runtime/.local/state" \
	OPAMROOT="$$runtime/.opam" OPAMSWITCH="$(OCAML_TEST_SWITCH)" SPACEMACSDIR="$$PWD" \
	$(EMACS) -Q --batch --eval '$(SETUP)' \
	  -l ert $(addprefix -l ,$(LOAD)) -f ert-run-tests-batch-and-exit
