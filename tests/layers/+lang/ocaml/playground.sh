#!/bin/sh
# Fork-only playground. Launch a new editor with a disposable Dune project.
# Run from a separate Spacemacs worktree with a complete local ELPA install.
set -eu

here=$(cd "$(dirname "$0")" && pwd -P)
tree=$(cd "$here/../../../.." && pwd -P)
if [ ! -f "$tree/.git" ] || [ "$tree" -ef "$HOME/.emacs.d" ]; then
    echo "Run this script from a separate Spacemacs worktree." >&2
    exit 1
fi

# Import the compiler environment before isolating HOME and opam state.
if [ "$#" -eq 0 ] && bin=$(opam var bin --readonly 2>/dev/null) &&
   [ -x "$bin/utop" ] && [ -x "$bin/dune" ]; then
    exec opam exec --readonly -- sh "$here/playground.sh" --in-switch
fi
editor=emacs
app=
if [ "$(uname -s)" = Darwin ]; then
    # Probe the same app that Launch Services will start.
    app=${OCAML_EMACS_APP:-/Applications/Emacs.app}
    editor=$app/Contents/MacOS/Emacs
fi
for tool in "$editor" utop dune ocamlmerlin; do
    command -v "$tool" >/dev/null || { echo "Missing $tool in the active switch or PATH" >&2; exit 1; }
done

original_home=$HOME
runtime=$(mktemp -d "${TMPDIR:-/tmp}/ocaml-play.XXXXXXXX")
runtime=$(cd "$runtime" && pwd -P)
trap 'rm -rf "$runtime"' EXIT
trap 'exit 1' HUP INT TERM
export HOME="$runtime" TMPDIR="$runtime/tmp" SPACEMACSDIR="$runtime/dot"
export OPAMROOT="$runtime/.opam" OPAMSWITCH='' OCAML_TEST_CLIENT=''
export XDG_CACHE_HOME="$runtime/.cache" XDG_CONFIG_HOME="$runtime/.config"
export XDG_DATA_HOME="$runtime/.local/share" XDG_STATE_HOME="$runtime/.local/state"
unset DUNE_BUILD_DIR
mkdir -p "$TMPDIR" "$SPACEMACSDIR" "$runtime/elpa/develop"
version=$("$editor" -Q --batch --eval '(princ (format "%s.%s" emacs-major-version emacs-minor-version))')
elpa=${OCAML_ELPA:-"$original_home/.emacs.d/elpa/$version/develop"}
if [ ! -d "$elpa" ] || [ -L "${elpa%/}" ] || [ -n "$(find "$elpa" -type l -print -quit)" ]; then
    echo "Set OCAML_ELPA to a complete package directory without symlinks." >&2
    exit 1
fi
cp -R "$elpa/." "$runtime/elpa/develop/"
cp "$here/init.el" "$SPACEMACSDIR/init.el"
cat >> "$SPACEMACSDIR/init.el" <<'ELISP'

(defun dotspacemacs/layers ()
  (setq-default dotspacemacs-distribution 'spacemacs-base
                dotspacemacs-configuration-layers
                '(auto-completion (ocaml :variables ocaml-utop-per-project t))))
ELISP

mkdir -p "$runtime/demo/lib" "$runtime/demo/bin" "$runtime/demo/test"
cd "$runtime/demo"
printf '(lang dune 3.0)\n(name demo)\n' > dune-project
printf '(library (name demo))\n' > lib/dune
cat > lib/demo.ml <<'ML'
(* This playground is deleted on exit. Save anything you want to keep elsewhere.
   Try SPC m s p on double, then SPC m s P on answer. Expect 42 in UTop.
   Press Escape and SPC m ' to return. Build with SPC m c b or test with SPC m t a.
   SPC m g a switches to the interface. SPC m h i previews inferred types. *)
let double x = x * 2
let answer = double 21
ML
printf 'val double : int -> int\nval answer : int\n' > lib/demo.mli
printf '(executable (name main) (modes byte exe) (libraries demo))\n' > bin/dune
printf 'let () = Printf.printf "%%d\\n" Demo.answer\n' > bin/main.ml
printf '(test (name check) (libraries demo))\n' > test/dune
printf 'let () = assert (Demo.answer = 42)\n' > test/check.ml
dune build

cat > "$runtime/start.el" <<'ELISP'
;;; start.el --- Disposable OCaml editor -*- lexical-binding: t; -*-
(let* ((home (file-name-directory load-file-name))
       (tree (file-name-as-directory (getenv "OCAML_TREE"))))
  (unless (and (not (featurep 'core-spacemacs))
               (file-equal-p home (getenv "HOME"))
               (file-in-directory-p (getenv "SPACEMACSDIR") home))
    (error "Expected a fresh, isolated Emacs"))
  (setq user-emacs-directory home
        default-directory (expand-file-name "demo/" home)
        temporary-file-directory (expand-file-name "tmp/" home)
        package-user-dir (expand-file-name "elpa/develop/" home)
        package-enable-at-startup nil spacemacs-sync-packages nil
        native-comp-jit-compilation nil utop-edit-command nil)
  (setenv "DUNE_BUILD_DIR" nil)
  (when (and (boundp 'native-comp-eln-load-path)
             (fboundp 'startup-redirect-eln-cache))
    (startup-redirect-eln-cache (expand-file-name "eln-cache/" home)))
  (require 'package)
  (package-load-all-descriptors)
  (load (expand-file-name "early-init.el" tree) nil t)
  (load (expand-file-name "init.el" tree) nil t)
  (add-hook 'emacs-startup-hook
            (lambda ()
              (find-file (expand-file-name "demo/lib/demo.ml" home))
              (goto-char (point-min))
              (re-search-forward "^let double")
              (beginning-of-line)
              (message "Disposable OCaml project. Try SPC m s p here.")) 100))
ELISP

export OCAML_TREE="$tree"
echo "Disposable OCaml playground at $runtime. Quit its Emacs to remove it."
if [ -n "$app" ]; then
    # The app runs outside the terminal's process group. Keep waiting if
    # the terminal closes so the exit trap cannot remove a live editor's HOME.
    trap '' HUP INT TERM
    open -n -W -a "$app" --env HOME="$HOME" --env TMPDIR="$TMPDIR" \
        --env OCAML_TREE="$tree" --env SPACEMACSDIR="$SPACEMACSDIR" --env PATH="$PATH" \
        --env OPAMROOT="$OPAMROOT" --env OPAMSWITCH= --env OCAML_TEST_CLIENT= \
        --env OPAM_SWITCH_PREFIX="${OPAM_SWITCH_PREFIX-}" \
        --env OCAML_TOPLEVEL_PATH="${OCAML_TOPLEVEL_PATH-}" \
        --env CAML_LD_LIBRARY_PATH="${CAML_LD_LIBRARY_PATH-}" \
        --env XDG_CONFIG_HOME="$XDG_CONFIG_HOME" --env XDG_CACHE_HOME="$XDG_CACHE_HOME" \
        --env XDG_STATE_HOME="$XDG_STATE_HOME" --env XDG_DATA_HOME="$XDG_DATA_HOME" \
        --args --init-directory="$tree" -Q -l "$runtime/start.el"
else
    "$editor" --init-directory="$tree" -Q -l "$runtime/start.el"
fi
