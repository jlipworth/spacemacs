;;; helm-ag-utest.el --- Helm search results tests -*- lexical-binding: t; -*-

;; Run after initializing the Helm layer in an isolated Emacs.
;; Helm before ab09703 leaves read-only handling to the process sentinel.
;; Newer Helm also binds inhibit-read-only inside with-helm-window.

(require 'ert)
(require 'helm-ag)

(ert-deftest spacemacs-helm-ag-propertizes-read-only-results ()
  (save-window-excursion
    (with-temp-buffer
      (let ((helm-buffer (buffer-name))
            (helm-ag--buffer-search nil)
            (helm-ag--default-target nil)
            (helm-ag-show-status-function nil)
            (inhibit-read-only nil))
        (switch-to-buffer (current-buffer))
        (insert "Search results\na.txt:1:needle one\na.txt:3:needle two\n")
        (setq buffer-read-only t)
        (helm-ag--do-ag-propertize "needle")
        (goto-char (point-min))
        (dolist (number '(1 2))
          (search-forward "needle")
          (should (eq (get-text-property (1- (point)) 'face) 'helm-match))
          (should (equal (get-text-property (1- (point)) 'helm-cand-num)
                         number)))
        (should-error (insert "x") :type 'buffer-read-only)))))
