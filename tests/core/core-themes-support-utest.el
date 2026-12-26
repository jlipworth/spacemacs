;;; core-themes-support-utest.el --- Spacemacs themes unit tests -*- lexical-binding: t -*-
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'core-themes-support)

(ert-deftest test-load-theme--warning-includes-error ()
  "The warning about a broken theme tells what went wrong."
  (let ((spacemacs-buffer--warnings nil)
        (inhibit-message t))
    (spacemacs/load-theme 'spacemacs-test-missing-theme)
    (should (= 1 (length spacemacs-buffer--warnings)))
    (should (string-match-p "Unable to find theme file"
                            (car spacemacs-buffer--warnings)))))
