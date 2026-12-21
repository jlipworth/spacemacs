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
                        (cdr key)))))))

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
