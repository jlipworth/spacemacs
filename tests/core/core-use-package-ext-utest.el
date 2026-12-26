;;; core-use-package-ext-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'cl-lib)
(require 'core-use-package-ext)

(ert-deftest test-use-package-ext--spacebind-binds-before-deferred-load ()
  "`:spacebind' keys of a deferred package must be bound right away."
  (spacemacs/use-package-extend)
  (let (bound)
    (cl-letf (((symbol-function 'spacemacs//test-spacebind-called)
               (lambda () (setq bound t)))
              ((symbol-function 'spacemacs|spacebind)
               (cons 'macro (lambda (&rest _)
                              '(spacemacs//test-spacebind-called)))))
      (eval '(use-package spacemacs-test-not-installed
               :defer t
               :spacebind (:global (("a" ignore "nothing"))))
            t)
      (should bound))))
