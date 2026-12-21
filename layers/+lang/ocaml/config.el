;;; config.el --- ocaml Layer Configuration File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.


;; variables

(spacemacs|define-jump-handlers tuareg-mode)

(defvar ocaml-enable-tree-sitter nil
  "Use built-in tree-sitter for OCaml phrase boundaries when available.
Keep Tuareg's major mode, indentation and fontification. No grammar is
downloaded by the layer.")
(put 'ocaml-enable-tree-sitter 'safe-local-variable #'booleanp)

(defvar ocaml-utop-per-project nil
  "When non-nil, keep a UTop session for each project and opam switch.
The default uses the shared UTop buffer and checks its owner before sending.")
(put 'ocaml-utop-per-project 'safe-local-variable #'booleanp)

(defvar ocaml-opam-switch nil
  "Optional opam switch for OCaml and Dune buffers.
Use `local' to follow a project's _opam directory, or a switch name.
The default nil keeps the environment inherited by Emacs.")

(defvar ocaml-backend 'merlin
  "Backend for OCaml navigation, completion and diagnostics.
Use `merlin' (default), `lsp' or `eglot'. Both LSP clients use ocamllsp.")
(put 'ocaml-backend 'safe-local-variable
     (lambda (backend) (memq backend '(merlin lsp eglot))))

(defvar ocaml-lsp-server-settings nil
  "Optional plist of ocamllsp workspace settings for lsp-mode.
If non-nil, send the full configuration when opening an OCaml document.
For Eglot use `eglot-workspace-configuration' instead.")

(define-obsolete-variable-alias 'ocaml-format-before-save 'ocaml-format-on-save "May 2021")
(defvar ocaml-format-on-save nil
  "Whether to run ocamlformat before saving OCaml source files.
Use t to enable it, or `project' to require a .ocamlformat file.")
(put 'ocaml-format-on-save 'safe-local-variable
     (lambda (value) (memq value '(nil t project))))
