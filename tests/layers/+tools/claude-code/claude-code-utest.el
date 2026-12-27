;;; claude-code-utest.el --- Claude Code layer tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs, claude-code-ide is not needed:
;; emacs -Q --batch -l FILE -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(defconst claude-code-test--layer-dir
  (expand-file-name "../../../../layers/+tools/claude-code/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defvar claude-code-test--keys nil
  "Alist of the leader keys and commands bound by the layer.")

(defalias 'spacemacs/declare-prefix #'ignore)
(defun spacemacs/set-leader-keys (&rest bindings)
  "Record BINDINGS."
  (cl-loop for (key command) on bindings by #'cddr
           do (push (cons key command) claude-code-test--keys)))

(dolist (file '("funcs.el" "packages.el"))
  (load (expand-file-name file claude-code-test--layer-dir) t t))
(claude-code/init-claude-code-ide)

(ert-deftest claude-code-every-key-is-bound-once ()
  (let ((keys (mapcar #'car claude-code-test--keys)))
    (should (equal keys (delete-dups (copy-sequence keys)))))
  (should (eq (cdr (assoc "$db" claude-code-test--keys))
              'claude-code-ide-switch-to-buffer))
  (should (eq (cdr (assoc "$dt" claude-code-test--keys))
              'claude-code-ide-toggle)))

(ert-deftest claude-code-commands-without-package-autoloads-are-available ()
  (dolist (key '("$dC" "$ddd" "$ddm" "$ddp" "$ddv"))
    (should (commandp (cdr (assoc key claude-code-test--keys))))))
