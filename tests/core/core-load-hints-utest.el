;;; core-load-hints-utest.el --- Unit tests for Spacemacs load-hints -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'cl-lib)
(require 'core-spacemacs)

(defmacro test-load-hints--with-dirs (dirs &rest body)
  "Bind DIRS to new directories and run BODY with load hints enabled.
None of DIRS is in `load-path'."
  (declare (indent 1))
  `(let* ((root (make-temp-file "spacemacs-lh-" t))
          ,@(mapcar (lambda (dir)
                      `(,dir (expand-file-name ,(symbol-name dir) root)))
                    dirs)
          (load-path load-path)
          (features features)
          (enabled (advice-member-p #'spacemacs//require-load-hints 'require))
          (spacemacs--load-hints-table (make-hash-table :test 'equal))
          (spacemacs--load-hints-listings (make-hash-table :test 'equal))
          (spacemacs--load-hints-path nil))
     (unwind-protect
         (progn
           (mapc #'make-directory (list ,@dirs))
           (spacemacs//activate-load-hints)
           ,@body)
       (unless enabled
         (advice-remove 'require #'spacemacs//require-load-hints)
         (advice-remove 'package-unpack #'spacemacs//without-load-hints))
       (delete-directory root t))))

(defun test-load-hints--write (dir library &optional value)
  "Write LIBRARY to DIR, setting `test-load-hints--from' to VALUE."
  (with-temp-file (expand-file-name (concat library ".el") dir)
    (insert ";;; -*- lexical-binding: t -*-\n"
            (format "(setq test-load-hints--from '%S)\n(provide '%s)\n"
                    value library))))

(defvar test-load-hints--from nil)

(ert-deftest test-load-hints--skips-loaded-features-and-explicit-filename ()
  "Already-loaded features and explicit filenames bypass hint lookup."
  (test-load-hints--with-dirs ()
    (cl-letf (((symbol-function 'spacemacs//lookup-load-hints)
               (lambda (_) (error "Unexpected lookup"))))
      (should (equal (spacemacs//require-load-hints '(cl-lib)) '(cl-lib)))
      (should (equal (spacemacs//require-load-hints
                      '(unloaded-feat "/explicit/path.el" t))
                     '(unloaded-feat "/explicit/path.el" t))))))

(ert-deftest test-load-hints--package-activated-later-wins ()
  "A package shadows a built-in library even if hints were built before.
Its autoloads file only changes `load-path', like those generated while load
hints were disabled."
  (test-load-hints--with-dirs (builtin package)
    (test-load-hints--write builtin "lh-shadowed" 'builtin)
    (test-load-hints--write package "lh-shadowed" 'package)
    (push builtin load-path)
    (should (equal (spacemacs//lookup-load-hints "lh-shadowed") builtin))
    (add-to-list 'load-path package)
    (should (equal (spacemacs//lookup-load-hints "lh-shadowed") package))
    (require 'lh-shadowed)
    (should (eq test-load-hints--from 'package))))

(ert-deftest test-load-hints--follows-load-path-changes ()
  "Hints follow `load-path' when entries are appended, removed or let-bound."
  (test-load-hints--with-dirs (dir1 dir2)
    (test-load-hints--write dir1 "lh-dup")
    (test-load-hints--write dir2 "lh-dup")
    (push dir1 load-path)
    (should (equal (spacemacs//lookup-load-hints "lh-dup") dir1))
    (let ((load-path (cons dir2 load-path)))
      (should (equal (spacemacs//lookup-load-hints "lh-dup") dir2)))
    (should (equal (spacemacs//lookup-load-hints "lh-dup") dir1))
    (add-to-list 'load-path dir2 'append)
    (should (equal (spacemacs//lookup-load-hints "lh-dup") dir1))
    (setq load-path (remove dir1 load-path))
    (should (equal (spacemacs//lookup-load-hints "lh-dup") dir2))
    (setq load-path (remove dir2 load-path))
    (should-not (spacemacs//lookup-load-hints "lh-dup"))))

(ert-deftest test-load-hints--stale-and-missing-libraries ()
  "Stale hints fall back to `load-path' and `require' keeps NOERROR."
  (test-load-hints--with-dirs (dir1 dir2)
    (test-load-hints--write dir1 "lh-stale" 'dir1)
    (test-load-hints--write dir2 "lh-stale" 'dir2)
    (setq load-path (append (list dir1 dir2 "/nonexistent") load-path))
    (should (equal (spacemacs//lookup-load-hints "lh-stale") dir1))
    (delete-file (expand-file-name "lh-stale.el" dir1))
    (should (equal (spacemacs//require-load-hints '(lh-stale nil t))
                   '(lh-stale nil t)))
    (should (eq (require 'lh-stale) 'lh-stale))
    (should (eq test-load-hints--from 'dir2))
    (should-not (require 'lh-does-not-exist-xyz nil t))
    (should-error (require 'lh-does-not-exist-xyz) :type 'file-missing)))

(ert-deftest test-load-hints--respects-load-prefer-newer ()
  "A hinted library is loaded from its source if that is newer."
  (test-load-hints--with-dirs (dir)
    (let ((load-prefer-newer t)
          (elc (expand-file-name "lh-newer.elc" dir)))
      (test-load-hints--write dir "lh-newer" 'source)
      (with-temp-file elc
        (insert "(setq test-load-hints--from 'compiled)\n(provide 'lh-newer)\n"))
      (set-file-times elc (time-subtract nil 3600))
      (push dir load-path)
      (require 'lh-newer)
      (should (eq test-load-hints--from 'source)))))

(ert-deftest test-load-hints--follows-destructive-load-path-changes ()
  "A directory removed with `delete' from the middle is no longer used."
  (test-load-hints--with-dirs (dir1 dir2 dir3)
    (test-load-hints--write dir2 "lh-delete")
    (test-load-hints--write dir3 "lh-delete")
    (setq load-path (append (list dir1 dir2 dir3) load-path))
    (should (equal (spacemacs//lookup-load-hints "lh-delete") dir2))
    (setq load-path (delete dir2 load-path))
    (should (equal (spacemacs//lookup-load-hints "lh-delete") dir3))))

(ert-deftest test-load-hints--ignores-libraries-after-a-dynamic-entry ()
  "An entry relative to `default-directory' can shadow the ones after it."
  (test-load-hints--with-dirs (cwd dir1 dir2)
    (test-load-hints--write cwd "lh-cwd" 'cwd)
    (test-load-hints--write dir2 "lh-cwd" 'dir2)
    (test-load-hints--write dir1 "lh-before")
    (setq load-path (append (list dir1 nil dir2) load-path))
    (should (equal (spacemacs//lookup-load-hints "lh-before") dir1))
    (should-not (spacemacs//lookup-load-hints "lh-cwd"))
    (let ((default-directory (file-name-as-directory cwd)))
      (require 'lh-cwd))
    (should (eq test-load-hints--from 'cwd))))

(ert-deftest test-load-hints--package-installation-loads-new-files ()
  "Installing a package adds files to its directory and loads them.
The directory may already have been listed."
  (test-load-hints--with-dirs (builtin source elpa)
    (require 'package)
    (let* ((package-user-dir elpa)
           (package-alist nil)
           (package-activated-list nil)
           (package-load-list '(all))
           (package-native-compile nil)
           (dir (expand-file-name "lh-pkg-1.0" elpa)))
      (test-load-hints--write builtin "lh-added" 'builtin)
      (make-directory dir)
      (setq load-path (append (list dir builtin) load-path))
      (should (equal (spacemacs//lookup-load-hints "lh-added") builtin))
      ;; the package is activated, and its autoloads evaluated, while it is
      ;; being installed
      (let ((file (expand-file-name "lh-pkg.el" source)))
        (with-temp-file file
          (insert ";;; lh-pkg.el --- Test  -*- lexical-binding: t -*-\n"
                  ";; Version: 1.0\n;;; Commentary:\n;; Test\n;;; Code:\n"
                  ";;;###autoload\n(require 'lh-added)\n"
                  "(provide 'lh-pkg)\n;;; lh-pkg.el ends here\n"))
        (cl-letf* ((generate (symbol-function 'package--make-autoloads-and-stuff))
                   ((symbol-function 'package--make-autoloads-and-stuff)
                    (lambda (desc pkg-dir)
                      (test-load-hints--write pkg-dir "lh-added" 'package)
                      (funcall generate desc pkg-dir))))
          (package-install-file file)))
      (should (eq test-load-hints--from 'package))
      (should (file-equal-p (spacemacs//lookup-load-hints "lh-added") dir)))))
