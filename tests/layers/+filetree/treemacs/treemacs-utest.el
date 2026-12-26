;;; treemacs-utest.el --- Unit tests for the treemacs layer -*- lexical-binding: t; -*-

;; Run in an isolated `emacs -Q --batch'.  Treemacs itself is not needed.
(require 'cl-lib)
(require 'ert)

(defconst treemacs-test--layer-dir
  (expand-file-name "../../../../layers/+filetree/treemacs/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name file treemacs-test--layer-dir) nil t))

(defvar ranger-override-dired)

(defun treemacs-test--toggle (package)
  "Evaluate the `:toggle' form of PACKAGE in `treemacs-packages'."
  (eval (plist-get (cdr (assq package treemacs-packages)) :toggle) t))

(ert-deftest treemacs-icons-dired-yields-to-dirvish ()
  (let ((treemacs-use-icons-dired t))
    (should (treemacs-test--toggle 'treemacs-icons-dired))
    (let ((ranger-override-dired 'ranger))
      (should (treemacs-test--toggle 'treemacs-icons-dired)))
    (let ((ranger-override-dired 'dirvish))
      (should-not (treemacs-test--toggle 'treemacs-icons-dired))))
  (let ((treemacs-use-icons-dired nil))
    (should-not (treemacs-test--toggle 'treemacs-icons-dired))))

(ert-deftest treemacs-persp-is-only-used-for-perspective-scope ()
  (let ((treemacs-use-scope-type 'Frames))
    (should-not (treemacs-test--toggle 'treemacs-persp)))
  (let ((treemacs-use-scope-type 'Perspectives))
    (should (treemacs-test--toggle 'treemacs-persp))))
