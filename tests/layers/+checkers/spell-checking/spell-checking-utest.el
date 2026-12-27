;;; spell-checking-utest.el --- Tests for the spell-checking layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)

(defconst spell-checking-test--root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(add-to-list 'load-path (expand-file-name "core/" spell-checking-test--root))
(add-to-list 'load-path (expand-file-name "core/libs/" spell-checking-test--root))
(require 'use-package)
(require 'core-funcs)
(defun spacemacs//create-key-binding-form (&rest _))
(require 'core-toggle)
(defmacro spacemacs|diminish (&rest _))
(defun spacemacs/declare-prefix (&rest _))
(defvar spell-checking-test--keys nil)
(defun spacemacs/set-leader-keys (&rest bindings)
  (setq spell-checking-test--keys (append bindings spell-checking-test--keys)))
(defvar spell-checking-test--state nil)
(defmacro spacemacs|define-transient-state (_name &rest props)
  `(setq spell-checking-test--state ',props))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+checkers/spell-checking/" file)
                          spell-checking-test--root)
        nil t))
(setq spell-checking-enable-by-default nil)
(spell-checking/init-flyspell)

(defconst spell-checking-test--undefined
  (cl-remove-if
   (lambda (command)
     (or (commandp command)
         ;; defined by other packages
         (string-match-p "correct\\|transient-state" (symbol-name command))))
   (cl-remove-if #'stringp spell-checking-test--keys))
  "Commands of the layer that do not exist before Flyspell is loaded.")

(defconst spell-checking-test--add-word-error
  ;; there is no word at point, so no spell checker is needed
  (with-temp-buffer
    (condition-case err
        (ignore (spacemacs/add-word-to-dict-session))
      (error err)))
  "Error from adding a word before Flyspell is loaded.")

(ert-deftest spell-checking-keys-work-before-flyspell-is-loaded ()
  (should spell-checking-test--keys)
  (should-not spell-checking-test--undefined)
  (should-not spell-checking-test--add-word-error))

;;; spell-checking-utest.el ends here
