;;; ocaml-editing-utest.el --- Tests for the OCaml layer -*- lexical-binding: t; -*-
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

(require 'ert-x)

(ert-deftest ocaml-format-on-save-is-buffer-local ()
  (ert-with-temp-directory root
    (let ((before (default-value 'before-save-hook)))
      (dolist (case '((nil "a.ml" nil) (t "a.ml" t) (t "a.mli" t)
                      (t "a.mll" nil) (project "a.ml" nil)))
        (with-temp-buffer
          (let ((ocaml-format-on-save (nth 0 case))
                (buffer-file-name (expand-file-name (nth 1 case) root)))
            (spacemacs//ocaml-setup-format-on-save)
            (should (eq (nth 2 case)
                        (and (memq #'ocamlformat-before-save before-save-hook) t))))))
      (with-temp-file (expand-file-name ".ocamlformat" root))
      (with-temp-buffer
        (let ((ocaml-format-on-save 'project)
              (buffer-file-name (expand-file-name "lib/a.ml" root)))
          (make-directory (file-name-directory buffer-file-name))
          (spacemacs//ocaml-setup-format-on-save)
          (should (memq #'ocamlformat-before-save before-save-hook))))
      (should (equal before (default-value 'before-save-hook))))))

(ert-deftest ocaml-backend-dispatch ()
  (dolist (backend '(merlin lsp eglot))
    (with-temp-buffer
      (setq buffer-file-name (expand-file-name "example.ml"))
      (let ((ocaml-backend backend)
            calls)
        (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'identity)
                  ((symbol-function 'configuration-layer/package-used-p) #'identity)
                  ((symbol-function 'merlin-mode)
                   (lambda (arg)
                     (should (= arg 1))
                     (setq-local merlin-mode t)
                     (push 'merlin calls)))
                  ((symbol-function 'eglot-ensure) (lambda () (push 'eglot calls)))
                  ((symbol-function 'lsp-deferred) (lambda () (push 'lsp calls))))
          (spacemacs//ocaml-setup-backend)
          (should (equal calls (list backend)))
          (should (eq (eq backend 'merlin)
                      (and (memq #'spacemacs/merlin-locate spacemacs-jump-handlers) t))))))))

(ert-deftest ocaml-lsp-leaves-the-legacy-opam-checker-out-of-source-buffers ()
  (let ((global (and (boundp 'flymake-diagnostic-functions)
                     (default-value 'flymake-diagnostic-functions))))
    (with-temp-buffer
      (setq-local ocaml-backend 'lsp
                  flymake-diagnostic-functions '(custom-checker flymake-proc-legacy-flymake))
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'identity)
                ((symbol-function 'lsp-deferred) #'ignore))
        (spacemacs//ocaml-setup-backend))
      (should (equal flymake-diagnostic-functions '(custom-checker)))
      (should (equal global (default-value 'flymake-diagnostic-functions))))))

(ert-deftest ocaml-merlin-skips-non-file-buffers ()
  (with-temp-buffer
    (let ((ocaml-backend 'merlin))
      (cl-letf (((symbol-function 'configuration-layer/package-used-p) #'identity)
                ((symbol-function 'merlin-mode) (lambda (_) (ert-fail "Started Merlin"))))
        (spacemacs//ocaml-setup-backend)
        (should-not (memq #'spacemacs/merlin-locate spacemacs-jump-handlers))))))

(ert-deftest ocaml-unavailable-client-does-not-enable-another-backend ()
  (dolist (ocaml-backend '(lsp eglot))
    (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'ignore)
              ((symbol-function 'lsp-deferred) (lambda () (ert-fail "Started LSP")))
              ((symbol-function 'eglot-ensure) (lambda () (ert-fail "Started Eglot")))
              ((symbol-function 'merlin-mode) (lambda (_) (ert-fail "Started Merlin"))))
      (spacemacs//ocaml-setup-backend))))

(ert-deftest ocaml-flycheck-needs-an-active-merlin-buffer ()
  (with-temp-buffer
    (setq major-mode 'tuareg-mode)
    (let ((calls 0) usable)
      (cl-letf (((symbol-function 'flycheck-may-use-checker)
                 (lambda (checker)
                   (should (eq checker 'ocaml-merlin))
                   (should-not (bound-and-true-p merlin-error-after-save))
                   usable))
                ((symbol-function 'flycheck-mode)
                 (lambda (arg) (should (= arg 1)) (cl-incf calls)))
                ((symbol-function 'configuration-layer/package-used-p) #'identity))
        (setq-local syntax-checking-enable-by-default t
                    merlin-mode nil)
        (spacemacs//ocaml-setup-flycheck)
        (should (zerop calls))
        (setq-local merlin-mode t
                    merlin-error-after-save t)
        (spacemacs//ocaml-setup-flycheck)
        (should (zerop calls))
        (should merlin-error-after-save)
        (setq usable t)
        (cl-letf (((symbol-function 'configuration-layer/package-used-p) #'ignore))
          (spacemacs//ocaml-setup-flycheck)
          (should (zerop calls))
          (should merlin-error-after-save))
        (spacemacs//ocaml-setup-flycheck)
        (should (= 1 calls))
        (should (local-variable-p 'merlin-error-after-save))
        (should-not merlin-error-after-save)))))

;; Merlin reads a lexer as plain OCaml and reports a syntax error in every one.
(ert-deftest ocaml-flycheck-stays-off-in-lexers ()
  (dolist (case '(("lexer.mll" 0) ("demo.ml" 1) ("demo.mli" 1)))
    (with-temp-buffer
      (let ((calls 0))
        (cl-letf (((symbol-function 'flycheck-may-use-checker) #'identity)
                  ((symbol-function 'flycheck-mode) (lambda (_) (cl-incf calls)))
                  ((symbol-function 'configuration-layer/package-used-p) #'identity))
          (setq major-mode 'tuareg-mode)
          (setq buffer-file-name (expand-file-name (car case)))
          (setq-local syntax-checking-enable-by-default t
                      merlin-mode t)
          (spacemacs//ocaml-setup-flycheck)
          (setq buffer-file-name nil)
          (should (equal (cdr case) (list calls))))))))

;; Merlin checks on save whenever the variable is non-nil. It does not
;; compare the list with the extension there, despite its documentation.
(ert-deftest ocaml-merlin-checks-on-save-except-in-lexers ()
  (dolist (case '(("lexer.mll" ("ml" "mli") nil) ("lexer.mll" t t) ("lexer.mll" nil nil)
                  ("lexer.mll" ("ml" "mll") ("ml" "mll"))
                  ("demo.ml" ("ml" "mli") ("ml" "mli")) ("demo.mli" ("ml" "mli") ("ml" "mli"))))
    (with-temp-buffer
      (let ((ocaml-backend 'merlin)
            spacemacs-jump-handlers)
        (cl-letf (((symbol-function 'configuration-layer/package-used-p) #'identity)
                  ((symbol-function 'merlin-mode) (lambda (_) (setq-local merlin-mode t))))
          (setq-local merlin-error-after-save (nth 1 case))
          (setq buffer-file-name (expand-file-name (car case)))
          (spacemacs//ocaml-setup-backend)
          (setq buffer-file-name nil)
          (should (equal (nth 2 case) merlin-error-after-save)))))))

(ert-deftest ocaml-iedit-uses-the-iedit-state-in-all-but-emacs-state ()
  (dolist (case '((t normal t) (t visual t) (t insert t) (t replace t)
                  (t hybrid t) (t emacs nil) (t nil nil)
                  (nil normal nil) (nil visual nil)))
    (with-temp-buffer
      (let (iedit-state)
        (setq-local iedit-mode nil
                    evil-state (nth 1 case))
        (cl-letf (((symbol-function 'merlin-iedit-occurrences)
                   (lambda ()
                     (interactive)
                     ;; Point is after the selection until visual state ends.
                     (should-not (eq evil-state 'visual))
                     (setq iedit-mode (car case))))
                  ((symbol-function 'evil-exit-visual-state)
                   (lambda () (setq evil-state 'normal)))
                  ((symbol-function 'evil-iedit-state)
                   (lambda () (setq iedit-state t))))
          (spacemacs/ocaml-iedit-occurrences)
          (should (eq iedit-state (nth 2 case))))))))

(ert-deftest ocaml-opam-switch-is-opt-in-and-buffer-local ()
  (ert-with-temp-directory root
    (let ((original (getenv "OPAMSWITCH"))
          (bin (expand-file-name "_opam/bin" root))
          (config (expand-file-name "_opam/.opam-switch/switch-config" root))
          (calls 0))
      (cl-letf (((symbol-function 'process-file)
                 (lambda (program _in out _display &rest args)
                   (cl-incf calls)
                   (should (equal "opam" program))
                   (should (member (concat "--switch=" (directory-file-name root)) args))
                   (prin1 `(("OPAMSWITCH" ,root) ("PATH" ,bin)) (car out))
                   0)))
        (with-temp-buffer
          (let ((default-directory (file-name-as-directory root))
                (ocaml-opam-switch nil))
            (spacemacs//ocaml-setup-opam-switch)
            (setq ocaml-opam-switch 'local)
            (spacemacs//ocaml-setup-opam-switch)
            (should (zerop calls))
            (make-directory (file-name-directory config) t)
            (with-temp-file config)
            (spacemacs//ocaml-setup-opam-switch)
            (should (= calls 1))
            (should (equal root (getenv "OPAMSWITCH")))
            (should (equal bin (directory-file-name (car exec-path)))))))
      (should (equal original (getenv "OPAMSWITCH"))))))

(ert-deftest ocaml-opam-switch-preserves-utf8-and-literal-escapes ()
  (let ((output (concat "(\n  (\"OPAMSWITCH\" \"/na\\195\\175ve \\228\\184\\150\\231\\149\\140\")\n"
                        "  (\"PATH\" \"/x\\\\123/\\\"q\\\"/\\195\\1699\")\n)\n")))
    (should (equal (spacemacs//ocaml-opam-env output)
                   '(("OPAMSWITCH" "/naïve 世界") ("PATH" "/x\\123/\"q\"/é9"))))))

(ert-deftest ocaml-opam-switch-rejects-failures-before-changing-the-environment ()
  (with-temp-buffer
    (let ((ocaml-opam-switch "test name"))
      (dolist (case '((1 . "") (0 . "broken") (0 . "((\"PATH\" \"wrong\") (42 nil))")
                      (0 . "((\"PATH\" \"\\999\"))") (0 . "((\"PATH\" \"x\")) junk")
                      (0 . "((\"KEY=VAL\" \"bad\"))") (0 . "((\"PATH\" \"\\000\"))")))
        (cl-letf (((symbol-function 'process-file)
                   (lambda (_program _in out _display &rest args)
                     (should (member "--switch=test name" args))
                     (princ (cdr case) (car out))
                     (car case))))
          (should-error (spacemacs//ocaml-setup-opam-switch) :type 'user-error)
          (should-not (local-variable-p 'process-environment))
          (should-not (local-variable-p 'exec-path)))))))
