;;; tide-utest.el --- Unit tests for the tide layer -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(load (expand-file-name "../../../../layers/+tools/tide/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(defvar tide-node-executable)

(ert-deftest tide-starts-only-when-node-is-installed ()
  (let (calls)
    (cl-letf (((symbol-function 'executable-find)
               (lambda (name &rest _) (equal name "/opt/node")))
              ((symbol-function 'tide-hl-identifier-mode) #'ignore)
              ((symbol-function 'tide-setup) (lambda () (push 'tide calls))))
      (let ((inhibit-message t))
        (spacemacs//tide-setup))
      (should-not calls)
      (let ((tide-node-executable "/opt/node"))
        (spacemacs//tide-setup))
      (should (equal calls '(tide))))))

;;; tide-utest.el ends here
