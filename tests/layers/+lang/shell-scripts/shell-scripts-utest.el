;;; shell-scripts-utest.el --- Unit tests for the shell-scripts layer -*- lexical-binding: t -*-
;;
;; Copyright (c) 2026 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.
;;
;; License: GPLv3

(require 'cl-lib)
(require 'ert)
(require 'sh-script)

(defvar shell-scripts-backend 'lsp)
(defvar flycheck-disabled-checkers nil)

(load (expand-file-name "../../../../layers/+lang/shell-scripts/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(ert-deftest test-shell-scripts-lsp-and-bashate-only-for-sh-and-bash ()
  (pcase-dolist (`(,shell . ,supported) '((bash . t) (sh . t) (zsh . nil)))
    (with-temp-buffer
      (setq-local sh-shell shell)
      (let (started)
        (cl-letf (((symbol-function 'lsp-deferred) (lambda () (setq started t)))
                  ((symbol-function 'flycheck-bashate-setup) #'ignore))
          (spacemacs//shell-scripts-setup-backend)
          (spacemacs//shell-scripts-setup-bashate))
        (should (eq started supported))
        (should (eq (not (memq 'bashate flycheck-disabled-checkers)) supported))))))
