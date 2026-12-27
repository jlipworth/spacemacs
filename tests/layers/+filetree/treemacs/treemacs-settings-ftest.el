;;; treemacs-settings-ftest.el --- Settings of the treemacs layer -*- lexical-binding: t; -*-

;; CI: full configuration

;; A file of its own, as it loads treemacs with other settings.
(require 'ert)

(ert-deftest treemacs-layer-variables-apply-when-treemacs-loads ()
  ;; A dotfile sets the variables long before the first use of treemacs.
  (should-not (featurep 'treemacs))
  (setq treemacs-use-follow-mode 'tag
        treemacs-use-filewatch-mode nil
        treemacs-use-git-mode 'simple)
  (require 'treemacs)
  (should (bound-and-true-p treemacs-tag-follow-mode))
  (should-not (bound-and-true-p treemacs-follow-mode))
  (should-not (bound-and-true-p treemacs-filewatch-mode))
  (should (eq treemacs--git-mode 'simple)))
