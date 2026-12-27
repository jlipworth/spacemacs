;;; claude-code-utest.el --- Claude Code layer tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs with claude-code-ide and its dependencies
;; on `load-path':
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

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name file claude-code-test--layer-dir) t t))
(claude-code/init-claude-code-ide)

(ert-deftest claude-code-every-key-is-bound-once ()
  (let ((keys (mapcar #'car claude-code-test--keys)))
    (should (equal keys (delete-dups (copy-sequence keys)))))
  (dolist (expected '(("$ds" . claude-code-ide)
                      ("$dc" . claude-code-ide-continue)
                      ("$dr" . claude-code-ide-resume)
                      ("$dq" . claude-code-ide-stop)
                      ("$dp" . claude-code-ide-send-prompt)
                      ("$db" . claude-code-ide-switch-to-buffer)
                      ("$dt" . claude-code-ide-toggle)))
    (should (eq (cdr (assoc (car expected) claude-code-test--keys))
                (cdr expected)))))

(ert-deftest claude-code-every-key-runs-a-command-before-loading ()
  "Also when the package renames a command or drops its autoload."
  (load "claude-code-ide-autoloads" nil t)
  (dolist (binding claude-code-test--keys)
    (ert-info ((car binding) :prefix "SPC ")
      (should (commandp (cdr binding))))))

(ert-deftest claude-code-commands-without-package-autoloads-are-available ()
  (dolist (key '("$dC" "$ddd" "$ddm" "$ddp" "$ddv"))
    (should (commandp (cdr (assoc key claude-code-test--keys))))))

(ert-deftest claude-code-diffs-hide-the-claude-window-by-default ()
  (should (boundp 'claude-code-ide-show-claude-window-in-ediff))
  (should-not (symbol-value 'claude-code-ide-show-claude-window-in-ediff))
  ;; Loading the layer again keeps the value chosen by the user.
  (cl-progv '(claude-code-ide-show-claude-window-in-ediff) '(t)
    (load (expand-file-name "config.el" claude-code-test--layer-dir) nil t)
    (should (symbol-value 'claude-code-ide-show-claude-window-in-ediff))))

(ert-deftest claude-code-explain-symbol-sends-a-question ()
  (let (sent)
    (cl-letf (((symbol-function 'claude-code-ide-send-prompt)
               (lambda (&optional prompt _session)
                 (setq sent (or prompt (read-string "Claude prompt: "))))))
      (with-temp-buffer
        (insert "foo")
        (call-interactively (cdr (assoc "$d*" claude-code-test--keys)))))
    (should (equal sent "What does foo do?"))))

(ert-deftest claude-code-explain-symbol-needs-a-symbol ()
  (let (sent)
    (cl-letf (((symbol-function 'claude-code-ide-send-prompt)
               (lambda (&rest args) (push args sent))))
      (with-temp-buffer
        (insert "  ")
        (spacemacs/claude-code-explain-symbol-at-point)))
    (should-not sent)))

(ert-deftest claude-code-is-loaded-by-its-first-command ()
  (should-not (featurep 'claude-code-ide))
  (call-interactively (cdr (assoc "$ddd" claude-code-test--keys)))
  (should (featurep 'claude-code-ide))
  (should (bound-and-true-p claude-code-ide-debug)))
