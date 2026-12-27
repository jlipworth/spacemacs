;;; syntax-checking-utest.el --- Tests for the syntax-checking layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
;; Flycheck and lsp-mode are not needed, a stub stands in for them.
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

(defvar flycheck-deferred-syntax-check)
(defvar flycheck-annotate-current-line-style)
(defvar lsp--buffer-deferred)
(defvar lsp-diagnostics-provider)
(defvar lsp-diagnostics-disabled-modes)
(defvar flycheck-check-syntax-automatically)
(defvar flycheck-checker)
(defvar flycheck-annotate-mode)
(defvar flycheck-mode)
(defvar lsp-mode)
(defvar lsp-ui-sideline-mode)
(defvar lsp-ui-sideline-show-diagnostics)
(defvar flycheck-mode-hook nil)
(defvar lsp-ui-sideline-mode-hook nil)

(defconst syntax-checking-test--flycheck
  '(progn
     (defvar syntax-checking-test-checks 0)
     (defvar syntax-checking-test-hidden nil)
     (defvar syntax-checking-test-idle-check nil)
     (defvar-local flycheck-deferred-syntax-check nil)
     (defvar-local flycheck-mode nil)
     (defvar flycheck-annotate-current-line-style 'below)
     (defvar flycheck-error-list-mode-map (make-sparse-keymap))
     (defun flycheck-redefine-standard-error-levels (&rest _))
     (defun global-flycheck-annotate-mode (&rest _))
     (define-minor-mode flycheck-annotate-mode "")
     (defun flycheck-annotate--refresh ())
     (defun flycheck-clean-deferred-check ()
       (setq flycheck-deferred-syntax-check nil))
     (defvar-local flycheck-checker nil)
     (defvar flycheck-check-syntax-automatically '(save mode-enabled))
     (defun flycheck-buffer ()
       (flycheck-clean-deferred-check)
       (setq syntax-checking-test-checks (1+ syntax-checking-test-checks)))
     (defun flycheck-may-check-automatically (&optional condition)
       (and (not buffer-read-only)
            (or (not condition)
                (memq condition flycheck-check-syntax-automatically))))
     (defun flycheck-buffer-automatically (&optional condition)
       (when (flycheck-may-check-automatically condition)
         (setq syntax-checking-test-idle-check nil)
         (if syntax-checking-test-hidden
             (setq flycheck-deferred-syntax-check t)
           (flycheck-buffer))))
     (defun flycheck-perform-deferred-syntax-check ()
       (when flycheck-deferred-syntax-check
         (flycheck-clean-deferred-check)
         (flycheck-buffer-automatically)))
     (provide 'flycheck))
  "The parts of Flycheck that the layer uses.")

(syntax-checking/init-flycheck)

(defconst syntax-checking-test--undefined
  (cl-remove-if #'commandp
                (cons 'flycheck-get-error-list-window ; used by the commands
                      (cl-remove-if #'stringp syntax-checking-test--keys)))
  "Commands of the layer that do not exist before Flycheck is loaded.")

(ert-deftest syntax-checking-keys-work-before-flycheck-is-loaded ()
  (should syntax-checking-test--keys)
  (should-not syntax-checking-test--undefined))

(defun syntax-checking-test--load-flycheck ()
  (unless (featurep 'flycheck)
    (eval syntax-checking-test--flycheck t)
    (run-hook-with-args 'after-load-functions "flycheck.el")
    (do-after-load-evaluation "flycheck.el")))

(defmacro syntax-checking-test--with-lsp-buffer (&rest body)
  "Run BODY in a buffer with a deferred check, in which LSP is to start.
`timers' holds the timers that were started."
  (declare (indent 0))
  `(with-temp-buffer
     (syntax-checking-test--load-flycheck)
     (setq-local flycheck-deferred-syntax-check t
                 flycheck-mode t
                 lsp--buffer-deferred t)
     (let ((syntax-checking-test-checks 0) timers)
       (cl-letf (((symbol-function 'get-buffer-window)
                  (lambda (&rest _) (not syntax-checking-test-hidden)))
                 ((symbol-function 'run-with-idle-timer)
                  (lambda (_secs _repeat function &rest args)
                    (push (cons function args) timers)))
                 ((symbol-function 'run-with-timer)
                  (lambda (_secs _repeat function &rest args)
                    (push (cons function args) timers))))
         ,@body))))
(defvar syntax-checking-test-checks)
(defvar syntax-checking-test-hidden)
(defvar syntax-checking-test-idle-check)

(ert-deftest syntax-checking-first-check-waits-for-lsp ()
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    (should (= 0 syntax-checking-test-checks))
    (should (= 1 (length timers)))
    ;; LSP is starting
    (setq-local lsp-mode t)
    (apply (pop timers))
    (should (= 0 syntax-checking-test-checks))
    (should (= 1 (length timers)))
    ;; LSP took over, the check does not start another program
    (setq-local flycheck-checker 'lsp)
    (apply (pop timers))
    (should (= 1 syntax-checking-test-checks))
    ;; later checks are not delayed
    (setq flycheck-deferred-syntax-check t)
    (flycheck-perform-deferred-syntax-check)
    (should (= 2 syntax-checking-test-checks))
    (should-not timers)))

(ert-deftest syntax-checking-first-check-runs-if-lsp-does-not-connect ()
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    (setq-local lsp-mode t)
    (apply (pop timers))
    (apply (pop timers))
    (should (= 1 syntax-checking-test-checks))
    (should-not timers)))

(ert-deftest syntax-checking-first-check-is-not-repeated ()
  "A check that ran while waiting for LSP replaces the first one."
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    (setq-local lsp-mode t)
    (apply (pop timers))
    ;; LSP took over and checked the buffer
    (setq-local flycheck-checker 'lsp)
    (setq flycheck-deferred-syntax-check t)
    (flycheck-perform-deferred-syntax-check)
    (should (= 1 syntax-checking-test-checks))
    (apply (pop timers))
    (should (= 1 syntax-checking-test-checks)))
  ;; without LSP, the buffer was saved
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    (flycheck-buffer-automatically 'save)
    (apply (pop timers))
    (should (= 1 syntax-checking-test-checks))))

(ert-deftest syntax-checking-first-check-survives-a-read-only-buffer ()
  (dolist (checker '(nil lsp))
    (syntax-checking-test--with-lsp-buffer
      (flycheck-perform-deferred-syntax-check)
      (setq-local buffer-read-only t
                  flycheck-checker checker)
      ;; commands while waiting
      (flycheck-perform-deferred-syntax-check)
      (should (= 0 syntax-checking-test-checks))
      (apply (pop timers))
      (should (= 1 syntax-checking-test-checks))
      (setq buffer-read-only nil)
      (flycheck-perform-deferred-syntax-check)
      (should (= 1 syntax-checking-test-checks)))))

(ert-deftest syntax-checking-first-check-stays-deferred-in-a-hidden-buffer ()
  (dolist (read-only '(nil t))
    (syntax-checking-test--with-lsp-buffer
      (flycheck-perform-deferred-syntax-check)
      (let ((syntax-checking-test-hidden t)
            (buffer-read-only read-only))
        (apply (pop timers))
        (should (= 0 syntax-checking-test-checks)))
      (flycheck-perform-deferred-syntax-check)
      (should (= 1 syntax-checking-test-checks)))))

(ert-deftest syntax-checking-first-check-replaces-the-idle-check ()
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    ;; the user is typing
    (let ((syntax-checking-test-idle-check t))
      (apply (pop timers))
      (should (= 1 syntax-checking-test-checks))
      (should-not syntax-checking-test-idle-check))))

(ert-deftest syntax-checking-postponed-check-needs-no-new-condition ()
  "A check deferred by saving a hidden buffer is not lost."
  (syntax-checking-test--with-lsp-buffer
    (setq-local flycheck-check-syntax-automatically '(save))
    (flycheck-perform-deferred-syntax-check)
    (apply (pop timers))
    (should (= 1 syntax-checking-test-checks))))

(ert-deftest syntax-checking-first-check-runs-without-a-server ()
  (syntax-checking-test--with-lsp-buffer
    (flycheck-perform-deferred-syntax-check)
    (apply (car timers))
    (should (= 1 syntax-checking-test-checks)))
  ;; the buffer was killed in the meantime
  (let (timer)
    (syntax-checking-test--with-lsp-buffer
      (flycheck-perform-deferred-syntax-check)
      (setq timer (car timers)))
    (apply timer)))

(ert-deftest syntax-checking-first-check-is-immediate-unless-lsp-reports ()
  (dolist (provider '(:none :flymake))
    (syntax-checking-test--with-lsp-buffer
      (setq-local lsp-diagnostics-provider provider)
      (flycheck-perform-deferred-syntax-check)
      (should (= 1 syntax-checking-test-checks))))
  (syntax-checking-test--with-lsp-buffer
    (setq-local lsp-diagnostics-disabled-modes (list major-mode))
    (flycheck-perform-deferred-syntax-check)
    (should (= 1 syntax-checking-test-checks)))
  (syntax-checking-test--with-lsp-buffer
    (setq-local lsp--buffer-deferred nil)
    (flycheck-perform-deferred-syntax-check)
    (should (= 1 syntax-checking-test-checks))
    (should-not timers)))

(ert-deftest syntax-checking-annotations-follow-flycheck-mode ()
  (syntax-checking-test--load-flycheck)
  (with-temp-buffer
    (setq-local flycheck-mode t)
    (run-hooks 'flycheck-mode-hook)
    (should flycheck-annotate-mode)
    ;; LSP enables Flycheck again after the user turned annotations off
    (flycheck-annotate-mode -1)
    (run-hooks 'flycheck-mode-hook)
    (should-not flycheck-annotate-mode)))

(ert-deftest syntax-checking-annotations-keep-the-style-of-the-buffer ()
  (syntax-checking-test--load-flycheck)
  (dolist (style '(eol nil))
    (with-temp-buffer
      (setq-local flycheck-annotate-current-line-style style
                  lsp-ui-sideline-show-diagnostics t)
      ;; enabled twice, then disabled twice
      (dolist (enabled '(t t nil nil))
        (setq-local lsp-ui-sideline-mode enabled)
        (run-hooks 'lsp-ui-sideline-mode-hook)
        (should (eq flycheck-annotate-current-line-style
                    (unless enabled style))))
      (should (local-variable-p 'flycheck-annotate-current-line-style)))))

(ert-deftest syntax-checking-annotations-yield-to-lsp-ui-at-point ()
  (syntax-checking-test--load-flycheck)
  (with-temp-buffer
    (setq-local lsp-ui-sideline-mode t
                lsp-ui-sideline-show-diagnostics t)
    (run-hooks 'lsp-ui-sideline-mode-hook)
    (should-not flycheck-annotate-current-line-style)
    (setq-local lsp-ui-sideline-mode nil)
    (run-hooks 'lsp-ui-sideline-mode-hook)
    (should (eq flycheck-annotate-current-line-style 'below))
    ;; lsp-ui is on, but does not show errors
    (setq-local lsp-ui-sideline-mode t
                lsp-ui-sideline-show-diagnostics nil)
    (run-hooks 'lsp-ui-sideline-mode-hook)
    (should (eq flycheck-annotate-current-line-style 'below))))

;;; syntax-checking-utest.el ends here
