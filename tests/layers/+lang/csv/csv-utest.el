;;; csv-utest.el --- Unit tests for the CSV layer -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(defconst csv-test--keys
  '(("a" . csv-align-fields)
    ("d" . csv-kill-fields)
    ("h" . csv-header-line)
    ("i" . csv-toggle-invisibility)
    ("n" . csv-forward-field)
    ("p" . csv-backward-field)
    ("r" . csv-reverse-region)
    ("sf" . csv-sort-fields)
    ("sn" . csv-sort-numeric-fields)
    ("so" . csv-toggle-descending)
    ("t" . csv-transpose)
    ("u" . csv-unalign-fields)
    ("vf" . csv-yank-fields)
    ("vt" . csv-yank-as-new-table))
  "The major mode leader keys documented in the README of the layer.")

(defun csv-test--check (name mode)
  "Check the mode and the leader keys of a new file called NAME."
  (let* ((root (make-temp-file "csv-utest" t))
         (buffer (find-file-noselect (expand-file-name name root))))
    (unwind-protect
        (save-window-excursion
          (switch-to-buffer buffer)
          (should (eq major-mode mode))
          (should (eq evil-state 'normal))
          (should (eq (key-binding (kbd "TAB")) 'csv-tab-command))
          (should (eq (key-binding [backtab]) 'csv-backtab-command))
          (dolist (binding csv-test--keys)
            (let ((keys (mapconcat #'string (car binding) " ")))
              (dolist (leader '("SPC m " ", "))
                (should (equal (cons keys (key-binding (kbd (concat leader keys))))
                               (cons keys
                                     ;; TSV has no delimiter to hide.
                                     (if (and (eq mode 'tsv-mode)
                                              (equal (car binding) "i"))
                                         'undefined
                                       (cdr binding)))))))))
      (kill-buffer buffer)
      (delete-directory root t))))

;; TSV first: its keys must work when no CSV file was opened before.
(ert-deftest csv-leader-keys-work-in-tsv-and-csv-files ()
  (should-not (featurep 'csv-mode))
  (csv-test--check "a.tsv" 'tsv-mode)
  (csv-test--check "a.csv" 'csv-mode))

;;; csv-utest.el ends here
