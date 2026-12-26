;;; info-plus-utest.el --- Deferred info+ tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)
(require 'use-package)
(require 'info)

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-navigation/packages.el"
       (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-navigation-info+-loads-with-first-info-buffer ()
  "`info+' is loaded, and its `Info-mode' used, by the first Info buffer."
  (let* ((dir (make-temp-file "info-plus-" t))
         (load-path (cons dir load-path))
         (advice-calls 0)
         (inner-calls 0)
         (inner-count (lambda (&rest _) (cl-incf inner-calls)))
         (count (lambda (&rest _) (cl-incf advice-calls))))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "info+.el" dir)
            (insert ";;; -*- lexical-binding: t -*-\n"
                    "(defvar info-plus-test-calls 0)\n"
                    "(defun Info-mode ()\n"
                    "  (setq info-plus-test-calls (1+ info-plus-test-calls)))\n"
                    "(provide 'info+)\n"))
          (advice-add 'Info-mode :before inner-count
                      '((name . info-plus-test-inner)))
          (spacemacs-navigation/init-info+)
          (should-not (featurep 'info+))
          ;; an advice of the user runs once, also for the first buffer
          (advice-add 'Info-mode :before count '((name . info-plus-test)))
          (with-temp-buffer (Info-mode))
          (should (= 1 advice-calls))
          (should (= 1 inner-calls))
          (should (featurep 'info+))
          (should (= 1 (symbol-value 'info-plus-test-calls)))
          (with-temp-buffer (Info-mode))
          (should (= 2 (symbol-value 'info-plus-test-calls)))
          (should (= 2 advice-calls))
          (should (= 2 inner-calls)))
      (advice-remove 'Info-mode 'info-plus-test)
      (advice-remove 'Info-mode 'info-plus-test-inner)
      (delete-directory dir t))))
