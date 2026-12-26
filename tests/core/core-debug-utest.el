;;; core-debug-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'cl-lib)
(require 'core-debug)

(ert-deftest test-debug--describe-commands-accept-percent-signs ()
  "Collected text containing `%' must not be used as a format string."
  (let (killed)
    (cl-letf (((symbol-function 'kill-new) (lambda (s &rest _) (setq killed s)))
              ((symbol-function 'recent-keys) (lambda (&rest _) [?d ?% ?s]))
              ((symbol-function 'spacemacs//describe-system-info-string)
               (lambda () "layers: %s %d")))
      (spacemacs/describe-last-keys)
      (should (string-match-p "d % s" killed))
      (spacemacs/describe-system-info)
      (should (equal "layers: %s %d" killed)))))
