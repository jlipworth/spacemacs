;;; core-dotspacemacs-types-utest.el --- Dotfile variable types -*- lexical-binding: t -*-
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'core-dotspacemacs)

(ert-deftest test-dotspacemacs-types--accept-documented-values ()
  "Validating the dotfile accepts the values that the home buffer supports."
  (pcase-dolist (`(,var . ,values)
                 '((dotspacemacs-startup-buffer-show-icons
                    nil t display-graphic-p)
                   (dotspacemacs-startup-banner
                    official random random* doge doge-inverted cat 3 "a.png" nil)))
    (dolist (value values)
      (ert-info ((format "%s: %S" var value))
        (should (progn (validate-value value (custom-variable-type var))
                       t))))))
