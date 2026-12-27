;;; rust-utest.el --- Unit tests for the Rust layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch'.  The tests of Rustic itself need `rustic',
;; `flycheck' and `use-package' with their dependencies on the `load-path',
;; and are skipped otherwise.  The fake programs need `/bin/sh'.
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

(ert-deftest rust-dap-setup-commands-exist-before-dap-mode ()
  "The commands that install the debug adapters can be called at any time."
  (rust-test--run-isolated
   '(progn
      (test-provide 'dap-cpptools '(defun dap-cpptools-setup () (interactive) 1))
      (test-provide 'dap-gdb-lldb '(defun dap-gdb-lldb-setup () (interactive) 2))
      (defvar spacemacs--dap-supported-modes nil)
      (test-load-layer)
      (rust/pre-init-dap-mode)
      (should (commandp 'dap-cpptools-setup))
      (should (commandp 'dap-gdb-lldb-setup))
      (should-not (featurep 'dap-cpptools))
      (should (equal 1 (call-interactively 'dap-cpptools-setup)))
      (should (equal 2 (call-interactively 'dap-gdb-lldb-setup))))))

;;; Formatting

(defun rust-test--run-with-rustfmt (form)
  "Run FORM in a Rust buffer, with fake versions of cargo and rustfmt.
The fake rustfmt adds a line with its arguments to the file."
  (rust-test--run-isolated
   `(let* ((dir (file-truename user-emacs-directory))
           (file (expand-file-name "main.rs" dir))
           (script (lambda (name text)
                     (let ((path (expand-file-name name dir)))
                       (write-region (concat "#!/bin/sh\n" text "\n") nil path)
                       (set-file-modes path #o755)
                       path))))
      (setq test-layers nil)
      (defvar rustic-lsp-client nil)
      (require 'use-package)
      (test-load-layer)
      (rust/init-rustic)
      (require 'rustic)
      (write-region "" nil (expand-file-name "Cargo.toml" dir))
      (write-region "" nil file)
      (setq rustic-format-trigger 'on-save
            make-backup-files nil
            rustic-cargo-bin
            (funcall script "cargo"
                     (format "echo \"$*\" >> '%s'; echo '%s'"
                             (expand-file-name "cargo.log" dir)
                             (json-serialize
                              `((root . ,(expand-file-name "Cargo.toml" dir))
                                (packages . [((manifest_path
                                               . ,(expand-file-name "Cargo.toml" dir))
                                              (edition . "2024"))])))))
            rustic-rustfmt-bin
            (funcall script "rustfmt"
                     "for f; do :; done; echo \"// $*\" | sed 's, -- .*,,' >> \"$f\""))
      (find-file file)
      (rustic-mode)
      (cl-flet ((save (text)
                  (erase-buffer)
                  (insert text)
                  (save-buffer)
                  (should-not (buffer-modified-p))
                  (should (equal (buffer-string)
                                 (with-temp-buffer
                                   (insert-file-contents file)
                                   (buffer-string))))
                  (buffer-string)))
        ,form))))

(ert-deftest rust-format-on-save-leaves-cargo-alone ()
  "Saving formats beside a running program, and does not ask to kill it."
  (skip-unless (and (rust-test--rustic-p) (file-executable-p "/bin/sh")))
  (rust-test--run-with-rustfmt
   '(let (questions
          (program (make-process :name rustic-run-process-name :noquery t
                                 :command '("sleep" "30"))))
      (cl-letf (((symbol-function 'yes-or-no-p)
                 (lambda (question) (push question questions) nil)))
        (should (equal (save "fn a() {}\n") "fn a() {}\n//\n"))
        (should-not questions)
        (should (process-live-p program))
        ;; Commands that need cargo still ask.
        (should-error (rustic-compilation-process-live t))
        (delete-process program)))))

(ert-deftest rust-format-on-save-still-asks-if-it-does-not-wait ()
  "Without waiting, the result of rustfmt would erase what is typed meanwhile."
  (skip-unless (and (rust-test--rustic-p) (file-executable-p "/bin/sh")))
  (rust-test--run-with-rustfmt
   '(cl-flet ((questions-with (name)
                (let ((program (make-process :name name :noquery t
                                             :command '("sleep" "30")))
                      questions)
                  (cl-letf (((symbol-function 'yes-or-no-p)
                             (lambda (question) (push question questions) nil)))
                    (erase-buffer)
                    (insert "fn a() {}\n")
                    (ignore-errors (rustic-before-save-hook))
                    (delete-process program)
                    (should (equal (buffer-string) "fn a() {}\n"))
                    (length questions)))))
      (let ((rustic-format-on-save-method 'rustic-format-buffer))
        (should (= 1 (questions-with rustic-run-process-name))))
      ;; A `rustic-format-buffer' that is still running.
      (should (= 1 (questions-with rustic-format-process-name))))))

(ert-deftest rust-format-on-save-stops-rustfmt-on-quit ()
  "Quitting a slow rustfmt must not erase what is typed afterwards."
  (skip-unless (and (rust-test--rustic-p) (file-executable-p "/bin/sh")))
  (rust-test--run-with-rustfmt
   '(let ((rustic-rustfmt-bin
           (funcall script "slow-rustfmt"
                    "for f; do :; done; sleep 0.5; echo '// late' >> \"$f\"")))
      (insert "fn a() {}\n")
      (should (eq 'quit (condition-case nil
                            (progn (cl-letf (((symbol-function 'sit-for)
                                              (lambda (&rest _)
                                                (accept-process-output nil 0.05)
                                                (when (get-process rustic-format-process-name)
                                                  (signal 'quit nil)))))
                                     (rustic-before-save-hook))
                                   'finished)
                          (quit 'quit))))
      (should-not (process-live-p (get-process rustic-format-process-name)))
      (insert "// typed\n")
      (let ((end (time-add nil 1)))
        (while (time-less-p nil end) (accept-process-output nil 0.1)))
      (should (equal (buffer-string) "fn a() {}\n// typed\n"))
      (should (buffer-modified-p))
      (should-not (with-temp-buffer
                    (insert-file-contents file)
                    (search-forward "late" nil t))))))

(ert-deftest rust-format-on-save-runs-only-rustfmt ()
  "Saving asks cargo for no metadata, and rustfmt gets the user's arguments."
  (skip-unless (and (rust-test--rustic-p) (file-executable-p "/bin/sh")))
  (rust-test--run-with-rustfmt
   '(progn
      ;; The configuration file of rustfmt decides about the edition.
      (write-region "edition = \"2021\"\n" nil (expand-file-name "rustfmt.toml" dir))
      (should (equal (save "fn a() {}\n") "fn a() {}\n//\n"))
      (let ((rustic-rustfmt-args "--edition 2018"))
        (should (equal (save "fn b() {}\n") "fn b() {}\n// --edition 2018\n")))
      (should-not (with-temp-buffer
                    (insert-file-contents (expand-file-name "cargo.log" dir))
                    (search-forward "metadata" nil t))))))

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
