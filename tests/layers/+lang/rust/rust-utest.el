;;; rust-utest.el --- Unit tests for the Rust layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch'.  The tests of Rustic itself need `rustic',
;; `flycheck' and `use-package' with their dependencies on the `load-path',
;; and are skipped otherwise.  No external programs are needed.
(require 'cl-lib)
(require 'ert)

(defconst rust-test--layer-dir
  (expand-file-name "../../../../layers/+lang/rust/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun rust-test--run-isolated (form)
  "Run FORM with the layer loaded in a fresh `emacs -Q --batch'."
  (let ((script (make-temp-file "rust-utest-" nil ".el"))
        (state (file-name-as-directory (make-temp-file "rust-utest-" t))))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,state
                      temporary-file-directory ,state
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (defvar test-layers '(lsp))
                (defun configuration-layer/layer-used-p (layer)
                  (memq layer test-layers))
                (defmacro spacemacs|define-jump-handlers (&rest _) nil)
                (defun spacemacs/declare-prefix-for-mode (&rest _))
                (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
                (defun lsp-deferred ())
                (defun test-load-layer ()
                  (dolist (file '("config.el" "funcs.el" "packages.el"))
                    (load (expand-file-name file ,rust-test--layer-dir) nil t)))
                (defun test-provide (feature &rest body)
                  (with-temp-file (expand-file-name (format "%s.el" feature)
                                                    user-emacs-directory)
                    (insert ";;; -*- lexical-binding: t; -*-\n")
                    (dolist (form body) (prin1 form (current-buffer)))
                    (prin1 (list 'provide (list 'quote feature))
                           (current-buffer)))
                  (add-to-list 'load-path user-emacs-directory))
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

(defun rust-test--rustic-p ()
  "Return non-nil if Rustic and Flycheck are on the `load-path'."
  (cl-every #'locate-library '("rustic" "flycheck" "use-package")))

;;; dap

(ert-deftest rust-dap-adapters-wait-for-dap-mode ()
  "A Rust file loads no adapter; `lsp-rust-analyzer-debug' finds them loaded."
  (rust-test--run-isolated
   '(let (templates)
      (test-provide 'dap-mode)
      (test-provide 'dap-cpptools)
      (test-provide 'dap-lldb)
      (test-provide 'dap-gdb-lldb)
      (defun dap-register-debug-template (name _conf) (push name templates))
      (defvar spacemacs--dap-supported-modes nil)
      (test-load-layer)
      (rust/pre-init-dap-mode)
      (run-hooks 'rustic-mode-local-vars-hook)
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-cpptools))
      (defun lsp-rust-analyzer-debug (_runnable) (featurep 'dap-cpptools))
      (should (lsp-rust-analyzer-debug nil))
      (should (member "Rust::GDB Run Configuration" templates)))))

;;; Formatting

(ert-deftest rust-format-on-save-uses-the-language-server ()
  "Rustic formats only without a server, or if its own options are set."
  (rust-test--run-isolated
   '(progn
      (defvar rustic-format-on-save-method 'rustic-format-file)
      (defvar rustic-rustfmt-args "")
      (defvar rustic-rustfmt-config-alist nil)
      (defvar rustic-cargo-clippy-trigger-fix nil)
      (defvar lsp-managed-mode t)
      (defvar test-format-p t)
      (defvar test-calls nil)
      (defun rustic-format-on-save-p () test-format-p)
      (defun lsp-feature? (_method) t)
      (defun lsp-format-buffer () (push 'lsp test-calls))
      (defun test-rustic (&rest args) (push (cons 'rustic args) test-calls))
      (test-load-layer)
      (cl-flet ((calls (&rest args)
                  (setq test-calls nil)
                  (apply #'spacemacs//rust-format-with-lsp #'test-rustic args)
                  test-calls))
        (should (equal (calls) '(lsp)))
        (let ((buffer (current-buffer)))
          (with-temp-buffer
            (should (equal (calls buffer) '(lsp)))))
        (let ((lsp-managed-mode nil))
          (should (equal (calls) '((rustic))))
          (should (equal (calls (current-buffer))
                         `((rustic ,(current-buffer))))))
        (let ((test-format-p nil))
          (should (equal (calls) '((rustic)))))
        (let ((rustic-rustfmt-args "+nightly"))
          (should (equal (calls) '((rustic)))))
        (let ((rustic-cargo-clippy-trigger-fix 'on-save))
          (should (equal (calls) '((rustic)))))))))

(ert-deftest rust-format-after-a-cargo-save-saves-the-result ()
  "The edits of the server are written if the buffer was saved already."
  (rust-test--run-isolated
   '(let* ((file (expand-file-name "main.rs" user-emacs-directory))
           (buffer (progn (write-region "fn main(){}\n" nil file)
                          (find-file-noselect file))))
      (defvar rustic-format-on-save-method 'rustic-format-file)
      (defvar rustic-rustfmt-args "")
      (defvar rustic-rustfmt-config-alist nil)
      (defvar rustic-cargo-clippy-trigger-fix nil)
      (defvar lsp-managed-mode t)
      (defun rustic-format-on-save-p () t)
      (defun lsp-feature? (_method) t)
      (defun lsp-format-buffer ()
        (goto-char (point-min))
        (when (search-forward "(){" nil t) (replace-match "() {")))
      (test-load-layer)
      (with-temp-buffer
        (spacemacs//rust-format-with-lsp #'ignore buffer))
      (should-not (buffer-modified-p buffer))
      (with-temp-buffer
        (insert-file-contents file)
        (should (equal (buffer-string) "fn main() {}\n"))))))

;;; Loading Rustic

(ert-deftest rust-rustic-loads-without-org ()
  "Everything but Org Babel loads with Rustic; Babel follows Org."
  (skip-unless (rust-test--rustic-p))
  (rust-test--run-isolated
   '(progn
      (require 'use-package)
      (test-load-layer)
      (rust/init-rustic)
      (require 'rustic)
      (should-not (featurep 'org))
      (should-not (featurep 'rustic-babel))
      (dolist (command '(rustic-cargo-clippy-fix rustic-popup rustic-format-file
                         rustic-doc-search rustic-setup-lsp))
        (should (fboundp command)))
      (dolist (function '(rustic-before-save-hook rustic-maybe-format-after-save))
        (should (advice-member-p #'spacemacs//rust-format-with-lsp function)))
      (require 'org)
      (should (featurep 'rustic-babel)))))

(ert-deftest rust-flycheck-does-not-run-cargo-metadata ()
  "Flycheck has the clippy checker once, and no hook that calls cargo."
  (skip-unless (rust-test--rustic-p))
  (rust-test--run-isolated
   '(progn
      (require 'use-package)
      (test-load-layer)
      (rust/init-rustic)
      (require 'rustic)
      (require 'flycheck)
      (rust/init-rustic)
      (should (flycheck-valid-checker-p 'rustic-clippy))
      (should (= 1 (cl-count 'rustic-clippy flycheck-checkers)))
      (should-not (memq 'rustic-flycheck-setup flycheck-mode-hook)))))

(ert-deftest rust-no-backend-starts-no-client ()
  "Rustic starts LSP only for the `lsp' backend, or if the user asks for it."
  (rust-test--run-isolated
   '(progn
      (setq test-layers nil)
      (test-load-layer)
      (should-not rust-backend)
      (should-not rustic-lsp-client)))
  (rust-test--run-isolated
   '(progn
      (test-load-layer)
      (should (eq rustic-lsp-client 'lsp-mode))))
  (rust-test--run-isolated
   '(progn
      (setq test-layers nil)
      (defvar rustic-lsp-client 'eglot)
      (test-load-layer)
      (should (eq rustic-lsp-client 'eglot)))))

;;; rust-utest.el ends here
