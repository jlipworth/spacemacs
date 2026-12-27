;;; javascript-utest.el --- Unit tests for the JavaScript layers -*- lexical-binding: t; -*-

;; Covers the javascript, typescript, react and json layers.
;; Run in an isolated batch Emacs with the packages of these layers, `lsp-mode'
;; and `use-package' on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst javascript-test--layers-dir
  (expand-file-name "../../../../layers/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun javascript-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "javascript-utest-" nil ".el"))
        (state (file-name-as-directory
                (make-temp-file "javascript-utest-state-" t))))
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
                (require 'use-package)
                (defvar test-keys nil)
                (defvar spacemacs-js2-mode-map (make-sparse-keymap))
                (defvar spacemacs-rjsx-mode-map (make-sparse-keymap))
                (defvar spacemacs--prettier-modes nil)
                (defmacro spacemacs|define-jump-handlers (&rest _) nil)
                (defun configuration-layer/layer-used-p (layer) (eq layer 'lsp))
                (defun configuration-layer/package-used-p (&rest _) nil)
                (defun spacemacs/declare-prefix-for-mode (&rest _) nil)
                (defun spacemacs/set-leader-keys-for-major-mode (_mode &rest keys)
                  (setq test-keys (append keys test-keys)))
                (defun test-executable (name)
                  (let ((file (expand-file-name name ,state)))
                    (write-region "#!/bin/sh\n" nil file nil 'silent)
                    (set-file-modes file #o755)))
                (dolist (layer '("+lang/javascript/" "+lang/typescript/"
                                 "+frameworks/react/" "+lang/json/"))
                  (dolist (file '("config.el" "funcs.el" "packages.el"))
                    (load (concat ,javascript-test--layers-dir layer file) nil t)))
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

(defun javascript-test--selected-servers (executables &optional setup)
  "Check which LSP server each layer selects with EXECUTABLES installed.
Evaluate SETUP first.  In the subprocess, `servers' has the result."
  `(progn
     (require 'lsp-mode)
     (require 'lsp-javascript)
     (setq exec-path (list user-emacs-directory)
           lsp-server-install-dir (expand-file-name "lsp/" user-emacs-directory))
     (mapc #'test-executable ',executables)
     ,setup
     (defalias 'lsp-deferred #'ignore)
     (defvar servers
       (mapcar
        (lambda (setup)
          (with-temp-buffer
            (setq buffer-file-name (expand-file-name "a.ts" user-emacs-directory))
            (funcall setup)
            ;; The order in which `lsp' selects a client.
            (let ((client (car (sort (lsp--filter-clients
                                      (lambda (client)
                                        (and (lsp--supports-buffer? client)
                                             (lsp--server-binary-present? client))))
                                     (lambda (a b) (> (lsp--client-priority a)
                                                      (lsp--client-priority b)))))))
              (list (and client (lsp--client-server-id client))
                    (and (boundp 'lsp-clients-tsgo-path) lsp-clients-tsgo-path)))))
        '(spacemacs//javascript-setup-lsp
          spacemacs//typescript-setup-lsp
          spacemacs//react-setup-lsp)))))

(ert-deftest javascript-typescript-7-server-replaces-ts-ls ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers '("tsc" "typescript-language-server"))
      (should (equal servers '((tsgo "tsc") (tsgo "tsc") (tsgo "tsc"))))
      ;; Other buffers are not affected.
      (should-not (memq 'ts-ls (default-value 'lsp-disabled-clients))))))

(ert-deftest javascript-installed-tsgo-is-preferred-to-tsc ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("tsc" "tsgo" "typescript-language-server"))
      (should (equal (car servers) '(tsgo "tsgo"))))))

(ert-deftest javascript-older-typescript-keeps-ts-ls ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("tsc" "tsserver" "typescript-language-server"))
      (should (equal (mapcar #'car servers) '(ts-ls ts-ls ts-ls))))))

(ert-deftest javascript-configured-lsp-servers-are-kept ()
  ;; The TypeScript version of the project.
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("tsc" "typescript-language-server")
        '(setq lsp-clients-typescript-prefer-use-project-ts-server t))
      (should (equal (caar servers) 'ts-ls))))
  ;; Deno, with ts-ls disabled by the user.
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("tsc" "typescript-language-server" "deno")
        '(setq lsp-disabled-clients '(ts-ls)))
      (should (equal (caar servers) 'deno-ls)))))

(ert-deftest javascript-dap-adapters-wait-for-dap-mode ()
  (javascript-test--run-isolated
   '(progn
      (defun dap-register-debug-template (&rest _) nil)
      (dolist (library '(dap-mode dap-firefox dap-chrome dap-js))
        (write-region (format "(provide '%s)" library) nil
                      (expand-file-name (format "%s.el" library)
                                        user-emacs-directory)
                      nil 'silent))
      (push user-emacs-directory load-path)
      (setq javascript-backend 'lsp)
      (spacemacs//javascript-setup-dap)
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-firefox))
      (require 'dap-mode)
      (should (featurep 'dap-firefox))
      (should (featurep 'dap-chrome)))))

(ert-deftest javascript-node-debugging-is-set-up-in-all-modes ()
  (javascript-test--run-isolated
   '(let (templates)
      (defvar spacemacs--dap-supported-modes nil)
      (defun spacemacs/add-to-hooks (function hooks &rest _)
        (dolist (hook hooks) (add-hook hook function)))
      (defun dap-register-debug-template (name config)
        (push (cons name config) templates))
      (dolist (library '(dap-mode dap-firefox dap-chrome dap-js))
        (provide library))
      (setq javascript-backend 'lsp
            typescript-backend 'lsp)
      (javascript/pre-init-dap-mode)
      (typescript/pre-init-dap-mode)
      (react/pre-init-dap-mode)
      (dolist (mode '(js2-mode rjsx-mode typescript-mode typescript-tsx-mode))
        (ert-info ((symbol-name mode))
          (should (memq mode spacemacs--dap-supported-modes))
          (setq templates nil)
          (run-hooks (intern (format "%s-local-vars-hook" mode)))
          (should (equal (plist-get (cdar templates) :type) "pwa-node")))))))

(ert-deftest javascript-refactoring-and-doc-packages-load-with-their-commands ()
  (javascript-test--run-isolated
   '(progn
      (load "js-doc-autoloads" nil t)
      (load "js2-refactor-autoloads" nil t)
      (javascript/init-js-doc)
      (javascript/init-js2-refactor)
      (react/post-init-js-doc)
      (react/init-rjsx-mode)
      (load "js2-mode" nil t)
      (load "rjsx-mode" nil t)
      (dolist (mode '(js2-mode rjsx-mode))
        (with-temp-buffer (funcall mode)))
      (should-not (featurep 'js2-refactor))
      (should-not (featurep 'js-doc))
      (let ((commands (cl-remove-if-not
                       (lambda (command)
                         (and (symbolp command)
                              (string-match-p "\\`js\\(?:2r\\|-doc\\)-"
                                              (symbol-name command))))
                       test-keys)))
        (should (> (length commands) 30))
        (dolist (command commands)
          (ert-info ((symbol-name command))
            (should (fboundp command))
            (autoload-do-load (symbol-function command) command)
            (should (commandp command)))))
      (should (featurep 'js2-refactor))
      (should (featurep 'js-doc)))))

(ert-deftest javascript-module-and-jsonc-files-open-in-their-modes ()
  (javascript-test--run-isolated
   '(progn
      (setq json-backend nil
            json-fmt-tool 'prettier)
      (typescript/init-typescript-mode)
      (json/init-json-mode)
      (json/pre-init-prettier-js)
      (dolist (file '(("a.mts" . typescript-mode) ("a.cts" . typescript-mode)
                      ("wrangler.jsonc" . jsonc-mode)))
        (with-temp-buffer
          (setq buffer-file-name (expand-file-name (car file) user-emacs-directory))
          (set-auto-mode)
          (should (eq major-mode (cdr file)))
          (set-buffer-modified-p nil)
          (setq buffer-file-name nil)))
      (should (memq 'jsonc-mode spacemacs--prettier-modes)))))

(ert-deftest javascript-import-tool-adds-its-layer ()
  (javascript-test--run-isolated
   `(let (layers)
      (defun configuration-layer/declare-layer-dependencies (names)
        (setq layers (append names layers)))
      (makunbound 'javascript-import-tool)
      (load ,(concat javascript-test--layers-dir "+lang/javascript/layers.el") nil t)
      (should-not (memq 'import-js layers))
      (setq javascript-import-tool 'import-js)
      (load ,(concat javascript-test--layers-dir "+lang/javascript/layers.el") nil t)
      (should (memq 'import-js layers)))))

;;; javascript-utest.el ends here
