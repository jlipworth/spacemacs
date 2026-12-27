;;; kubernetes-utest.el --- Unit tests for the kubernetes layer -*- lexical-binding: t; -*-

;; CI: full configuration

;; No kubectl is run: the command is made to find none.
(require 'cl-lib)
(require 'ert)

(ert-deftest kubernetes-overview-key-loads-the-package-with-evil-keys ()
  (should-not (featurep 'kubernetes-overview))
  (let ((command (lookup-key spacemacs-default-map (kbd "a t k")))
        (find (symbol-function 'executable-find)))
    (should (eq command 'kubernetes-overview))
    (cl-letf (((symbol-function 'executable-find)
               (lambda (program &rest args)
                 (unless (equal program "kubectl")
                   (apply find program args)))))
      (should (string-match-p
               "kubectl"
               (error-message-string
                (should-error (call-interactively command))))))
    (should (featurep 'kubernetes-overview))
    (with-temp-buffer
      (save-window-excursion
        (switch-to-buffer (current-buffer))
        (kubernetes-overview-mode)
        (should (eq evil-state 'motion))
        (dolist (binding '(("d" . kubernetes-describe)
                           ("l" . kubernetes-logs)
                           ("x" . kubernetes-execute-marks)
                           ("?" . kubernetes-dispatch)
                           ("g r" . kubernetes-refresh)
                           ("v" . kubernetes-overview-set-sections)))
          (should (eq (key-binding (kbd (car binding))) (cdr binding))))))))

;;; kubernetes-utest.el ends here
