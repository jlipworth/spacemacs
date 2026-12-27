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

(defmacro spell-checking-test--with-flyspell (&rest body)
  "Run BODY without a spell checker; `mode' records how Flyspell was started."
  (declare (indent 0))
  `(progn
     (require 'flyspell)
     (let (mode)
       (cl-letf (((symbol-function 'flyspell-mode)
                  (lambda (&optional arg)
                    (interactive)
                    (setq mode 'all
                          flyspell-mode (not (and (numberp arg) (< arg 0))))))
                 ((symbol-function 'flyspell-prog-mode)
                  (lambda () (setq mode 'prog flyspell-mode t)))
                 ((symbol-function 'flyspell-mode-off)
                  (lambda () (setq flyspell-mode nil))))
         ,@body))))

(ert-deftest spell-checking-transient-state-checks-only-comments-in-code ()
  (spell-checking-test--with-flyspell
    (let ((enter (plist-get spell-checking-test--state :on-enter)))
      (with-temp-buffer
        (prog-mode)
        (eval enter t)
        (should flyspell-mode)
        (should (eq mode 'prog)))
      (with-temp-buffer
        (text-mode)
        (eval enter t)
        (should flyspell-mode)
        (should (eq mode 'all))))))

(ert-deftest spell-checking-transient-state-Q-always-disables ()
  (spell-checking-test--with-flyspell
    (let ((quit (nth 1 (assoc "Q" (spacemacs/mplist-get-values
                                   spell-checking-test--state :bindings)))))
      (dolist (enabled '(t nil))
        (with-temp-buffer
          (setq-local flyspell-mode enabled)
          (cl-letf (((symbol-function 'flyspell-mode)
                     (lambda (&optional _) (interactive)
                       (setq flyspell-mode (not flyspell-mode)))))
            (call-interactively quit))
          (should-not flyspell-mode))))))

;;; spell-checking-utest.el ends here
