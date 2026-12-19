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
(require 'core-fonts-support)

(ert-deftest test-diminish-hook--skips-unchanged-and-scans-incremental ()
  "Steady-state loads do zero work; newly prepended modes are diminished in O(1)."
  (let ((calls nil))
    (dlet ((dotspacemacs-mode-line-unicode-symbols nil)
           (spacemacs--diminished-minor-modes
            (list (list 'alpha-mode " α" " a")
                  (list 'beta-mode " β" nil)))
           (spacemacs--diminished-minor-modes-version 1)
           (spacemacs--diminish-minor-mode-alist-head nil)
           (spacemacs--diminish-specs-head nil)
           (spacemacs--diminish-specs-version -1)
           (spacemacs--diminish-unicode-state 'unset)
           (spacemacs--diminish-specs-table (make-hash-table :test 'eq))
           (minor-mode-alist (list (list 'alpha-mode " Alpha")
                                   (list 'other-mode " Other"))))
      (cl-letf (((symbol-function 'diminish)
                 (lambda (mode &optional lighter)
                   (push (cons mode lighter) calls))))
        ;; First call processes existing `alpha-mode'
        (spacemacs/diminish-hook "first.el")
        (should (equal calls '((alpha-mode . " a"))))
        ;; Repeated calls with unchanged `minor-mode-alist' do nothing
        (setq calls nil)
        (spacemacs/diminish-hook "second.el")
        (spacemacs/diminish-hook "third.el")
        (should (null calls))
        ;; Prepending `beta-mode' only visits the new cons cell and falls back to unicode when ascii is nil
        (push (list 'beta-mode " Beta") minor-mode-alist)
        (spacemacs/diminish-hook "beta.el")
        (should (equal calls '((beta-mode . " β"))))
        ;; Updating an existing spec in place via `spacemacs|diminish' bumps version and re-applies
        (setq calls nil)
        (spacemacs|diminish alpha-mode " Α" " A")
        (spacemacs/diminish-hook "updated.el")
        (should (equal (assq 'alpha-mode calls) '(alpha-mode . " A")))))))
