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

(ert-deftest spacemacs-helm-search-tool-has-a-command ()
  (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t)))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-file-do" '("rg" "ack" "ag" "grep") nil)
                'spacemacs/helm-file-do-ag))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-files-do" '("rg" "ag") t)
                'spacemacs/helm-files-do-rg-region-or-symbol))
    (should-error (spacemacs//helm-do-search-find-tool
                   "helm-file-do" '("rg") nil)
                  :type 'user-error))
  (cl-letf (((symbol-function 'executable-find)
             (lambda (tool &rest _) (equal tool "ag"))))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-dir-do" '("rg" "ag") nil)
                'spacemacs/helm-dir-do-ag))))

;;; helm-funcs-utest.el ends here
