;;; dap-utest.el --- Unit tests for the DAP layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with `dap-mode' and `lsp-mode' on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst dap-test--layer-dir
  (expand-file-name "../../../../layers/+tools/dap/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun dap-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "dap-utest-" nil ".el"))
        (state (make-temp-file "dap-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                ,form)
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))

(ert-deftest dap-init-stays-deferred-across-lsp-load-and-registers-keys ()
  (dap-test--run-isolated
   `(let ((global-keys nil)
          (major-keys nil)
          (global-prefixes nil)
          (major-prefixes nil))
      (defmacro spacemacs|add-toggle (name &rest _)
        `(defun ,(intern (format "spacemacs/toggle-%s-on" name)) () nil))
      (defun spacemacs/declare-prefix (&rest args) (push args global-prefixes))
      (defun spacemacs/set-leader-keys (&rest args) (push args global-keys))
      (defun spacemacs/declare-prefix-for-mode (mode prefix name)
        (push (list mode prefix name) major-prefixes))
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest args)
        (push (cons mode args) major-keys))
      (load ,(expand-file-name "config.el" dap-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" dap-test--layer-dir) nil t)
      (add-to-list 'spacemacs--dap-supported-modes 'python-mode)
      (dap/init-dap-mode)
      ;; `dap-mode' and `dap-ui' must NOT load at init.
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-ui))
      ;; Global keys and autoloads are registered immediately.
      (should global-keys)
      (should (autoloadp (symbol-function 'dap-breakpoint-toggle)))
      (should (autoloadp (symbol-function 'dap-switch-stack-frame)))
      (should (autoloadp (symbol-function 'dap-ui-breakpoints)))
      (should (autoloadp (symbol-function 'dap-ui-expressions-add)))
      ;; `evil-evilified-state' must NOT be autoloaded from `dap-mode'.
      (should-not (fboundp 'evil-evilified-state))
      ;; No duplicate `"det"` and no removed `dap-ui-inspect*` / `dap-switch-frame`.
      (let* ((flat (car global-keys))
             (pairs (cl-loop for (k v) on flat by #'cddr collect (cons k v))))
        (should (= 1 (cl-count "det" pairs :key #'car :test #'equal)))
        (should (eq (cdr (assoc "det" pairs)) #'dap-eval-thing-at-point))
        (should (eq (cdr (assoc "dea" pairs)) #'dap-ui-expressions-add))
        (should (eq (cdr (assoc "dSf" pairs)) #'dap-switch-stack-frame))
        (should-not (assoc "dIi" pairs))
        (should-not (assoc "dv" pairs)))
      ;; Loading `lsp-mode' registers major-mode DAP keys WITHOUT loading `dap-mode'/`dap-ui'.
      (let ((fake-lsp (expand-file-name "lsp-mode.el" temporary-file-directory)))
        (with-temp-file fake-lsp (insert "(provide 'lsp-mode)\n"))
        (load fake-lsp nil t))
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-ui))
      (should (assq 'python-mode major-keys))
      (should (member '(python-mode "md" "debug") major-prefixes)))))
