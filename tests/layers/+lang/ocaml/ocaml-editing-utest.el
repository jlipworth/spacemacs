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

(ert-deftest ocaml-merlin-skips-non-file-buffers ()
  (with-temp-buffer
    (cl-letf (((symbol-function 'configuration-layer/package-used-p) #'identity)
              ((symbol-function 'merlin-mode) (lambda (_) (ert-fail "Started Merlin"))))
      (spacemacs//ocaml-setup-backend)
      (should-not (memq #'spacemacs/merlin-locate spacemacs-jump-handlers)))))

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
