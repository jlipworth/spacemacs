;;; core-compilation-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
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
(require 'core-compilation)

(ert-deftest test-dir-byte-compile-state--states ()
  "Verify `spacemacs//dir-byte-compile-state' reports 0, 1, and -1 states."
  (let ((dir (make-temp-file "spacemacs-compile-test-" t))
        (spacemacs--dir-byte-compile-status (make-hash-table :test 'equal)))
    (unwind-protect
        (let ((el (expand-file-name "sample.el" dir))
              (elc (expand-file-name "sample.elc" dir))
              (orphan (expand-file-name "orphan.elc" dir)))
          (should (null (spacemacs//dir-byte-compile-state dir t)))
          ;; Only .el -> 0
          (write-region ";; el\n" nil el)
          (should (equal 0 (spacemacs//dir-byte-compile-state dir t)))
          ;; Up-to-date .elc -> 1
          (write-region ";; elc\n" nil elc)
          (set-file-times el '(25000 0))
          (set-file-times elc '(26000 0))
          (should (equal 1 (spacemacs//dir-byte-compile-state dir t)))
          ;; Stale .elc -> -1
          (set-file-times el '(27000 0))
          (should (equal -1 (spacemacs//dir-byte-compile-state dir t)))
          ;; Orphan .elc -> -1
          (set-file-times el '(25000 0))
          (write-region ";; orphan\n" nil orphan)
          (should (equal -1 (spacemacs//dir-byte-compile-state dir t))))
      (delete-directory dir t))))
