;;; early-init-utest.el --- Unit tests for early-init.el -*- lexical-binding: t -*-
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'core-load-paths)

(ert-deftest test-early-init--initial-frame-has-no-bars ()
  "The initial frame is created without the bars that Spacemacs disables."
  (let ((default-frame-alist '((tool-bar-lines . 1) (width . 90)))
        (package-enable-at-startup t))
    (load (concat spacemacs-start-directory "early-init.el") nil t)
    (should-not package-enable-at-startup)
    (should (eq 0 (alist-get 'tool-bar-lines default-frame-alist)))
    (should (equal '(vertical-scroll-bars)
                   (assq 'vertical-scroll-bars default-frame-alist)))
    (should (eq 90 (alist-get 'width default-frame-alist)))))
