;;; helm-funcs-utest.el --- Helm layer tests -*- lexical-binding: t; -*-

;; Run after initializing the Helm layer in an isolated Emacs.

(require 'ert)
(require 'helm)

(defun helm-funcs-test--key (keys)
  (lookup-key spacemacs-default-map (kbd keys)))

(ert-deftest spacemacs-helm-search-current-buffer-keys ()
  (dolist (binding '(("s s" . lazy-helm/spacemacs/helm-occur)
                     ("s S" . lazy-helm/spacemacs/helm-occur-region-or-symbol)))
    (should (eq (helm-funcs-test--key (car binding)) (cdr binding)))
    (should (evil-get-command-property (cdr binding) :jump))))

;;; helm-funcs-utest.el ends here
