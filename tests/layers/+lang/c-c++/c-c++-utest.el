;;; c-c++-utest.el --- Unit tests for the C/C++ layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch'.  No packages or external programs are needed.
(require 'cl-lib)
(require 'ert)

(defconst c-c++-test--layer-dir
  (expand-file-name "../../../../layers/+lang/c-c++/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defvar c-c++-test--keys nil)
(defvar c-c++-backend)
(defvar c-c++-dap-adapters)
(defvar dap-lldb-debugged-program-function)
(defvar lsp-disabled-clients)
(setq c-c++-backend 'lsp-clangd)

(defun configuration-layer/layer-used-p (_layer) nil)
(defun lsp-deferred () nil)
(defun projectile-project-root () nil)
(defun spacemacs/set-leader-keys-for-major-mode (mode key command &rest bindings)
  (while key
    (push (list mode key command) c-c++-test--keys)
    (setq key (pop bindings)
          command (pop bindings))))
(defmacro spacemacs|define-jump-handlers (&rest _) nil)

(load (expand-file-name "config.el" c-c++-test--layer-dir) nil t)
(load (expand-file-name "funcs.el" c-c++-test--layer-dir) nil t)

(ert-deftest c-c++-dap-adapters-wait-for-dap-mode ()
  "Opening a C/C++ file loads no adapter; loading `dap-mode' loads them."
  (let* ((dir (make-temp-file "c-c++-utest-" t))
         (load-path (cons dir load-path)))
    (unwind-protect
        (progn
          (dolist (feature '("dap-mode" "c-c++-test-adapter"))
            (with-temp-file (expand-file-name (concat feature ".el") dir)
              (insert (format ";;; -*- lexical-binding: t; -*-\n(provide '%s)\n"
                              feature))))
          ;; The value of the buffer counts, not the one at the time of loading.
          (dolist (backend '(lsp-clangd lsp-ccls))
            (with-temp-buffer
              (setq-local c-c++-backend backend
                          c-c++-dap-adapters '(c-c++-test-adapter))
              (spacemacs//c-c++-setup-dap)))
          (should-not (featurep 'c-c++-test-adapter))
          (require 'dap-mode)
          (should (featurep 'c-c++-test-adapter)))
      (delete-directory dir t))))

(ert-deftest c-c++-dap-setup-commands-exist-from-the-start ()
  "The commands that install the adapters don't wait for `dap-mode'."
  (defvar spacemacs--dap-supported-modes)
  (let (spacemacs--dap-supported-modes
        c-mode-local-vars-hook
        c++-mode-local-vars-hook)
    (load (expand-file-name "packages.el" c-c++-test--layer-dir) nil t)
    (c-c++/pre-init-dap-mode)
    (dolist (command '(dap-codelldb-setup dap-cpptools-setup dap-gdb-lldb-setup))
      (should (commandp command)))))

(ert-deftest c-c++-lldb-asks-for-the-program ()
  "`dap-lldb' must not debug the source file, and calls commands interactively."
  (should (commandp dap-lldb-debugged-program-function))
  (let (asked)
    (cl-letf (((symbol-function 'read-file-name)
               (lambda (_prompt &optional dir &rest _)
                 (push dir asked)
                 "~/build/app")))
      (let ((default-directory "/src/"))
        (should (equal (call-interactively dap-lldb-debugged-program-function)
                       (expand-file-name "~/build/app")))
        (cl-letf (((symbol-function 'projectile-project-root)
                   (lambda (&rest _) "/project/")))
          (call-interactively dap-lldb-debugged-program-function)))
      (should (equal asked '("/project/" "/src/"))))))

(ert-deftest c-c++-lldb-program-function-can-be-customized ()
  "A value set before the layer is loaded, as a layer variable, is kept."
  (let ((dap-lldb-debugged-program-function 'ignore))
    (load (expand-file-name "config.el" c-c++-test--layer-dir) nil t)
    (should (eq dap-lldb-debugged-program-function 'ignore))))

(ert-deftest c-c++-clangd-switches-between-source-and-header ()
  "SPC m g o runs the command of `lsp-mode' in both modes."
  (let (c-c++-test--keys)
    (with-temp-buffer
      (spacemacs//c-c++-setup-backend)
      (should (equal lsp-disabled-clients '(ccls))))
    (dolist (mode '(c-mode c++-mode))
      (should (member (list mode "go" 'lsp-clangd-find-other-file)
                      c-c++-test--keys)))))

;;; c-c++-utest.el ends here
