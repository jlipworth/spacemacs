;;; info-plus-utest.el --- Deferred info+ tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'ert)
(require 'use-package)
(require 'info)

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-navigation/packages.el"
       (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-navigation-info+-loads-with-first-info-buffer ()
  "`info+' is loaded, and its `Info-mode' used, by the first Info buffer."
  (let* ((dir (make-temp-file "info-plus-" t))
         (load-path (cons dir load-path)))
    (unwind-protect
        (progn
          (with-temp-file (expand-file-name "info+.el" dir)
            (insert ";;; -*- lexical-binding: t -*-\n"
                    "(defvar info-plus-test-calls 0)\n"
                    "(defun Info-mode ()\n"
                    "  (setq info-plus-test-calls (1+ info-plus-test-calls)))\n"
                    "(provide 'info+)\n"))
          (spacemacs-navigation/init-info+)
          (should-not (featurep 'info+))
          (with-temp-buffer (Info-mode))
          (should (featurep 'info+))
          (should (= 1 (symbol-value 'info-plus-test-calls)))
          (with-temp-buffer (Info-mode))
          (should (= 2 (symbol-value 'info-plus-test-calls))))
      (delete-directory dir t))))
