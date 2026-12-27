;;; helm-variants-utest.el --- Helm settings of spacemacs-completion -*- lexical-binding: t; -*-

;; CI: full configuration

;; A file of its own, as it configures Helm again.
(require 'ert)

(ert-deftest spacemacs-completion-helm-fuzzy-setting-picks-the-style ()
  (require 'helm)
  (dolist (case '((always . helm-fuzzy) (source . helm) (nil . helm)))
    (let ((helm-use-fuzzy (car case))
          (helm-completion-style nil))
      (spacemacs-completion/init-default-helm-config)
      (should (eq helm-completion-style (cdr case))))))
