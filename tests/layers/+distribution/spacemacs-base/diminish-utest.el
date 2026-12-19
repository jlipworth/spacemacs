;;; diminish-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

(require 'ert)
(require 'cl-lib)
(require 'core-fonts-support)

(ert-deftest test-diminish-hook--add-minor-mode-setcdr-nconc-and-immediate ()
  "Verify `add-minor-mode' (push/setcdr/nconc), deferred `:config', and O(1) steady state."
  (let ((calls nil)
        (had-advice (advice-member-p #'spacemacs//note-minor-mode-alist-change
                                     #'add-minor-mode)))
    (dlet ((dotspacemacs-mode-line-unicode-symbols nil)
           (spacemacs--diminished-minor-modes nil)
           (spacemacs--diminished-minor-modes-version 0)
           (spacemacs--minor-mode-alist-version 0)
           (spacemacs--diminish-alist-version -1)
           (spacemacs--diminish-minor-mode-alist-head nil)
           (spacemacs--diminish-specs-head nil)
           (spacemacs--diminish-specs-version -1)
           (spacemacs--diminish-unicode-state 'unset)
           (spacemacs--diminish-specs-table (make-hash-table :test 'eq))
           (minor-mode-alist (list (list 'alpha-mode " Alpha")
                                   (list 'other-mode " Other"))))
      (unless had-advice
        (advice-add 'add-minor-mode :after #'spacemacs//note-minor-mode-alist-change))
      (unwind-protect
          (cl-letf (((symbol-function 'diminish)
                     (lambda (mode &optional lighter)
                       (let ((val (spacemacs//diminish-normalize-lighter lighter)))
                         (push (cons mode val) calls)
                         (when-let* ((cell (assq mode minor-mode-alist)))
                           (setcdr cell (list val)))))))
            ;; Registering spec for an already-loaded mode applies immediately (deferred `:config' case)
            (spacemacs|diminish alpha-mode " α" " a")
            (should (equal (cadr (assq 'alpha-mode minor-mode-alist)) " a"))
            ;; Registering spec for not-yet-loaded mode stores spec without error
            (spacemacs|diminish beta-mode " β" nil)
            (spacemacs|diminish gamma-mode nil nil)
            (setq calls nil)
            (spacemacs/diminish-hook "sync.el")
            ;; Already diminished alpha-mode is not re-diminished
            (should (null calls))
            ;; Repeated calls with no changes are O(1) no-ops
            (spacemacs/diminish-hook "noop.el")
            (should (null calls))
            ;; `add-minor-mode' updating existing entry via `setcdr'
            (add-minor-mode 'alpha-mode " Reloaded")
            (spacemacs/diminish-hook "reload.el")
            (should (equal (cadr (assq 'alpha-mode minor-mode-alist)) " a"))
            (should (equal calls '((alpha-mode . " a"))))
            ;; `add-minor-mode' inserting after another mode via `nconc'
            (setq calls nil)
            (add-minor-mode 'beta-mode " Beta" nil nil 'alpha-mode)
            (spacemacs/diminish-hook "beta.el")
            (should (equal (cadr (assq 'beta-mode minor-mode-alist)) " β"))
            (should (equal calls '((beta-mode . " β"))))
            ;; Hidden lighter (nil -> "") is not re-applied on next scan
            (setq calls nil)
            (add-minor-mode 'gamma-mode " Gamma")
            (spacemacs/diminish-hook "gamma.el")
            (should (equal (cadr (assq 'gamma-mode minor-mode-alist)) ""))
            (setq calls nil)
            (spacemacs//apply-diminish t)
            (should (null calls))
            ;; Runtime unicode toggle updates lighters on next apply
            (setq dotspacemacs-mode-line-unicode-symbols t)
            (spacemacs//apply-diminish)
            (should (equal (cadr (assq 'alpha-mode minor-mode-alist)) " α")))
        (unless had-advice
          (advice-remove 'add-minor-mode #'spacemacs//note-minor-mode-alist-change))))))
