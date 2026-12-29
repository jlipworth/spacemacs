;;; ocaml-editing-ftest.el --- Tests for the OCaml layer -*- lexical-binding: t; -*-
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

(ert-deftest ocaml-format-on-save-respects-project-files ()
  (skip-unless (executable-find "ocamlformat"))
  ;; Merlin starts on the first change of a file.
  (skip-unless (executable-find "ocamlmerlin"))
  (ert-with-temp-directory dir
    (let ((default-directory dir)
          (ocaml-format-on-save 'project))
      (make-directory "lib")
      (with-temp-file "dune-project" (insert "(lang dune 2.0)\n"))
      (with-temp-file ".ocamlformat" (insert "profile = default\n"))
      (dolist (example '(("lib/demo.ml" "let value=  42\n" "let value = 42\n")
                         ("lib/demo.mli" "val value:int\n" "val value : int\n")))
        (let ((source (find-file-noselect (car example))))
          (unwind-protect
              (progn
                (with-current-buffer source
                  (insert (cadr example))
                  (save-buffer))
                (with-temp-buffer
                  (insert-file-contents (car example))
                  (should (equal (buffer-string) (caddr example)))))
            (with-current-buffer source (set-buffer-modified-p nil))
            (kill-buffer source)))))))

(ert-deftest ocaml-tuareg-enables-merlin-with-its-own-keys ()
  (ert-with-temp-directory dir
    (with-temp-buffer
      (setq buffer-file-name (expand-file-name "numbers.ml" dir)
            default-directory dir)
      (normal-mode)
      (should (eq major-mode 'tuareg-mode))
      (should (bound-and-true-p merlin-mode))
      (evil-normal-state)
      (should (eq (key-binding (kbd "SPC m =")) #'ocp-indent-buffer))
      (should (memq #'spacemacs/merlin-locate spacemacs-jump-handlers))
      (should (eq (lookup-key spacemacs-tuareg-mode-map (kbd "ga"))
                  #'tuareg-find-alternate-file))
      (dolist (key '(("cp" . merlin-configuration-check)
                     ("gn" . merlin-next-hole)
                     ("gN" . merlin-previous-hole)
                     ("gt" . merlin-locate-type)
                     ("gO" . merlin-project-occurrences)
                     ("ro" . merlin-refactor-open)
                     ("rO" . merlin-refactor-open-qualify)))
        (should (eq (lookup-key spacemacs-merlin-mode-map (kbd (car key)))
                    (cdr key)))
        (should-not (eq (lookup-key spacemacs-tuareg-mode-map (kbd (car key)))
                        (cdr key))))
      ;; Merlin was loaded after its keys had been bound.
      (dolist (state '(evil-insert-state evil-emacs-state))
        (funcall state)
        (should (eq (key-binding (kbd "C-M-m c p")) #'merlin-configuration-check))
        (should (eq (key-binding (kbd "M-m m g t")) #'merlin-locate-type))
        (should (eq (key-binding (kbd "C-M-m =")) #'ocp-indent-buffer))))))

(ert-deftest ocaml-project-root-follows-dune-outside-version-control ()
  (require 'project)
  (ert-with-temp-directory root
    (let ((before (default-value 'project-find-functions)))
      (make-directory (expand-file-name "lib" root))
      (with-temp-file (expand-file-name "dune-project" root)
        (insert "(lang dune 2.0)\n"))
      (dolist (file '("lib/example.ml" "lib/dune"))
        (with-temp-buffer
          (setq buffer-file-name (expand-file-name file root)
                default-directory (file-name-directory buffer-file-name))
          (normal-mode)
          (should (local-variable-p 'project-find-functions))
          (should (file-equal-p root (project-root (project-current))))))
      (should (equal before (default-value 'project-find-functions))))))

(ert-deftest ocaml-debugger-keys-use-tuareg ()
  (should (eq (lookup-key spacemacs-tuareg-mode-map (kbd "dd")) #'spacemacs/ocaml-debug))
  (require 'ocamldebug)
  (dolist (map (list spacemacs-tuareg-mode-map spacemacs-ocamldebug-mode-map))
    (dolist (key '("db" "dB" "dc" "df" "dl" "dn" "dp" "dq" "dr" "ds" "dS" "dt" "du" "dU"))
      (should (commandp (lookup-key map (kbd key)))))))

(ert-deftest ocaml-debugger-keeps-the-environment-and-rejects-another-target ()
  (require 'ocamldebug)
  (ert-with-temp-directory root
    (let* ((file (expand-file-name "main.bc" root))
           (other (expand-file-name "other/main.bc" root))
           (source (generate-new-buffer "main.ml"))
           (name "*ocamldebug-main.bc*")
           (ocamldebug-current-buffer nil)
           proc)
      (make-directory (file-name-directory other))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer source)
            (setq-local process-environment (cons "OPAMSWITCH=first" process-environment)
                        exec-path (cons root exec-path))
            (cl-letf (((symbol-function 'read-from-minibuffer)
                       (lambda (_prompt initial &rest _) initial))
                      ((symbol-function 'make-comint)
                       (lambda (process-name &rest _)
                         (should (equal (getenv "OPAMSWITCH") "first"))
                         (should (equal (car exec-path) root))
                         (setq proc (make-pipe-process :name process-name
                                                       :buffer (current-buffer)))
                         (current-buffer))))
              (spacemacs/ocaml-debug file)
              (should (eq major-mode 'ocamldebug-mode))
              (should (equal (getenv "OPAMSWITCH") "first"))
              (switch-to-buffer source)
              (should-error (spacemacs/ocaml-debug other) :type 'user-error)
              (setenv "OPAMSWITCH" "second")
              (should-error (spacemacs/ocaml-debug file) :type 'user-error)
              (should (process-live-p proc))))
        (when proc
          (set-process-sentinel proc #'ignore)
          (delete-process proc))
        (when (get-buffer name) (kill-buffer name))
        (kill-buffer source)))))
