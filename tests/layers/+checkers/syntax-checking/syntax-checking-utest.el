;;; syntax-checking-utest.el --- Tests for the syntax-checking layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
;; Flycheck is not needed.
(require 'cl-lib)
(require 'ert)

(defconst syntax-checking-test--root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(add-to-list 'load-path (expand-file-name "core/" syntax-checking-test--root))
(add-to-list 'load-path (expand-file-name "core/libs/" syntax-checking-test--root))
(require 'core-hooks)
(require 'use-package)
(require 'core-use-package-ext)
(spacemacs/use-package-extend)

(defmacro spacemacs|defc (symbol standard doc &rest _)
  `(defvar ,symbol ,standard ,doc))
(defmacro spacemacs|add-toggle (&rest _))
(defmacro evilified-state-evilify-map (&rest _))
(defvar syntax-checking-test--keys nil)
(defun spacemacs/set-leader-keys (&rest bindings)
  (setq syntax-checking-test--keys bindings))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+checkers/syntax-checking/" file)
                          syntax-checking-test--root)
        nil t))

(syntax-checking/init-flycheck)

(defconst syntax-checking-test--undefined
  (cl-remove-if #'commandp
                (cons 'flycheck-get-error-list-window ; used by the commands
                      (cl-remove-if #'stringp syntax-checking-test--keys)))
  "Commands of the layer that do not exist before Flycheck is loaded.")

(ert-deftest syntax-checking-keys-work-before-flycheck-is-loaded ()
  (should syntax-checking-test--keys)
  (should-not syntax-checking-test--undefined))

;;; syntax-checking-utest.el ends here
