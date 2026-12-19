;;; core-load-hints-utest.el --- Unit tests for Spacemacs load-hints -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'cl-lib)
(require 'core-spacemacs)

(ert-deftest test-load-hints--skips-loaded-features-and-explicit-filename ()
  "Already-loaded features and explicit filenames bypass hint lookup."
  (let ((had-req-adv (advice-member-p #'require@LOAD-HINTS #'require))
        (had-auto-adv (advice-member-p #'package-generate-autoloads@LOAD-HINTS
                                       #'package-generate-autoloads)))
    (dlet ((load-hints '(("/nonexistent" "cl-lib"))))
      (let ((spacemacs--load-hints-table nil)
            (spacemacs--load-hints-head nil)
            (locate-calls 0))
        (unwind-protect
            (progn
              (unless (fboundp 'require@LOAD-HINTS)
                (spacemacs//activate-load-hints)
                (unless had-req-adv
                  (advice-remove #'require #'require@LOAD-HINTS)))
              (cl-letf (((symbol-function 'locate-file)
                         (lambda (&rest _) (setq locate-calls (1+ locate-calls)) nil)))
                ;; Loaded feature: returns original args without locate-file.
                (should (equal (require@LOAD-HINTS '(cl-lib)) '(cl-lib)))
                (should (= 0 locate-calls))
                ;; Explicit filename: passed through untouched.
                (should (equal (require@LOAD-HINTS '(unloaded-feat "/explicit/path.el" t))
                               '(unloaded-feat "/explicit/path.el" t)))
                (should (= 0 locate-calls))))
          (unless had-req-adv
            (advice-remove #'require #'require@LOAD-HINTS))
          (unless had-auto-adv
            (advice-remove #'package-generate-autoloads
                           #'package-generate-autoloads@LOAD-HINTS)))))))

(ert-deftest test-load-hints--precedence-stale-and-noerror ()
  "Load-hints respects precedence, rebuilds on prepend, survives stale hints, and keeps noerror."
  (let ((had-req-adv (advice-member-p #'require@LOAD-HINTS #'require))
        (had-auto-adv (advice-member-p #'package-generate-autoloads@LOAD-HINTS
                                       #'package-generate-autoloads)))
    (dlet ((load-hints nil))
      (let* ((root (make-temp-file "spacemacs-lh-" t))
             (dir1 (expand-file-name "d1" root))
             (dir2 (expand-file-name "d2" root))
             (dir3 (expand-file-name "d3" root))
             (load-path (cons dir1 (cons dir2 load-path)))
             (spacemacs--load-hints-table nil)
             (spacemacs--load-hints-head nil))
        (unwind-protect
            (progn
              (make-directory dir1)
              (make-directory dir2)
              (make-directory dir3)
              (with-temp-file (expand-file-name "lh-dup.el" dir1)
                (insert "(defvar lh-dup-from 'dir1) (provide 'lh-dup)\n"))
              (with-temp-file (expand-file-name "lh-dup.el" dir2)
                (insert "(defvar lh-dup-from 'dir2) (provide 'lh-dup)\n"))
              (with-temp-file (expand-file-name "lh-stale.el" dir1)
                (insert "(provide 'lh-stale)\n"))
              (with-temp-file (expand-file-name "lh-stale.el" dir2)
                (insert "(defvar lh-stale-from 'dir2) (provide 'lh-stale)\n"))
              (with-temp-file (expand-file-name "lh-new.el" dir3)
                (insert "(provide 'lh-new)\n"))
              (spacemacs//activate-load-hints)
              ;; Duplicate library precedence: dir1 precedes dir2.
              (should (equal (spacemacs//lookup-load-hints "lh-dup") dir1))
              (should (equal (cadr (require@LOAD-HINTS '(lh-dup)))
                             (expand-file-name "lh-dup.el" dir1)))
              ;; Prepending to `load-hints' (as autoloads do) invalidates cache.
              (add-to-list 'load-hints (cons dir3 '("lh-new")))
              (should (equal (spacemacs//lookup-load-hints "lh-new") dir3))
              ;; Stale hint: deleting dir1's file falls back cleanly to load-path (dir2).
              (delete-file (expand-file-name "lh-stale.el" dir1))
              (should (equal (require@LOAD-HINTS '(lh-stale nil t)) '(lh-stale nil t)))
              (should (eq (require 'lh-stale nil t) 'lh-stale))
              (should (eq (symbol-value 'lh-stale-from) 'dir2))
              ;; Missing library with noerror returns nil instead of signaling.
              (should-not (require 'lh-does-not-exist-xyz nil t)))
          (unless had-req-adv
            (advice-remove #'require #'require@LOAD-HINTS))
          (unless had-auto-adv
            (advice-remove #'package-generate-autoloads
                           #'package-generate-autoloads@LOAD-HINTS))
          (setq features (delq 'lh-stale features))
          (delete-directory root t))))))
