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
                (defvar test-keys nil "Bindings of each major mode.")
                (defvar spacemacs-js2-mode-map (make-sparse-keymap))
                (defvar spacemacs-rjsx-mode-map (make-sparse-keymap))
                (defvar spacemacs--prettier-modes nil)
                (defmacro spacemacs|define-jump-handlers (&rest _) nil)
                (defun configuration-layer/layer-used-p (layer) (eq layer 'lsp))
                (defun configuration-layer/package-used-p (&rest _) nil)
                (defun spacemacs/declare-prefix-for-mode (&rest _) nil)
                (defun spacemacs/set-leader-keys-for-major-mode (mode &rest keys)
                  (setf (alist-get mode test-keys)
                        (append keys (alist-get mode test-keys))))
                (defun test-executable (name)
                  (let ((file (expand-file-name name ,state)))
                    (make-directory (file-name-directory file) t)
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
The names of EXECUTABLES are relative to the state directory; those in \"bin\"
are installed globally, and the edited file is in \"project\".  Evaluate SETUP
first.  In the subprocess, `servers' has the result."
  `(progn
     (require 'lsp-mode)
     (require 'lsp-javascript)
     (setq exec-path (list (expand-file-name "bin/" user-emacs-directory))
           lsp-server-install-dir (expand-file-name "lsp/" user-emacs-directory))
     (mapc #'test-executable ',executables)
     (defvar project (expand-file-name "project/" user-emacs-directory))
     (make-directory project t)
     (defvar test-buffer-setup #'ignore)
     ,setup
     (defalias 'lsp-deferred #'ignore)
     (defvar servers
       (mapcar
        (lambda (setup)
          (with-temp-buffer
            (setq default-directory project
                  buffer-file-name (expand-file-name "a.ts" project))
            (funcall test-buffer-setup)
            (funcall setup)
            ;; The order in which `lsp' selects a client.
            (let ((client (car (sort (lsp--filter-clients
                                      (lambda (client)
                                        (and (lsp--supports-buffer? client)
                                             (lsp--server-binary-present? client))))
                                     (lambda (a b) (> (lsp--client-priority a)
                                                      (lsp--client-priority b)))))))
              (list (and client (lsp--client-server-id client))
                    (and (boundp 'lsp-clients-tsgo-path)
                         (file-relative-name lsp-clients-tsgo-path
                                             user-emacs-directory))))))
        '(spacemacs//javascript-setup-lsp
          spacemacs//typescript-setup-lsp
          spacemacs//react-setup-lsp)))))

(ert-deftest javascript-typescript-7-server-replaces-ts-ls ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers '("bin/tsc" "bin/typescript-language-server"))
      (should (equal servers '((tsgo "bin/tsc") (tsgo "bin/tsc") (tsgo "bin/tsc"))))
      ;; Other buffers are not affected.
      (should-not (memq 'ts-ls (default-value 'lsp-disabled-clients))))))

(ert-deftest javascript-installed-tsgo-is-preferred-to-tsc ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("bin/tsc" "bin/tsgo" "bin/typescript-language-server"))
      (should (equal (car servers) '(tsgo "bin/tsgo"))))))

(ert-deftest javascript-older-typescript-keeps-ts-ls ()
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("bin/tsc" "bin/tsserver" "bin/typescript-language-server"))
      (should (equal (mapcar #'car servers) '(ts-ls ts-ls ts-ls))))))

(ert-deftest javascript-configured-lsp-servers-are-kept ()
  ;; The TypeScript version of the project.
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("bin/tsc" "bin/typescript-language-server")
        '(setq lsp-clients-typescript-prefer-use-project-ts-server t))
      (should (equal (caar servers) 'ts-ls))))
  ;; Deno, with ts-ls disabled by the user.
  (javascript-test--run-isolated
   `(progn
      ,(javascript-test--selected-servers
        '("bin/tsc" "bin/typescript-language-server" "bin/deno")
        '(setq lsp-disabled-clients '(ts-ls)))
      (should (equal (caar servers) 'deno-ls)))))

(ert-deftest javascript-programs-of-the-project-are-not-run ()
  ;; What `add-node-modules-path' does, and a project directory on the PATH.
  (dolist (setup '((setq test-buffer-setup
                         (lambda ()
                           (setq-local exec-path
                                       (cons (expand-file-name
                                              "node_modules/.bin/" project)
                                             exec-path))))
                   (setq exec-path
                         (append (list (expand-file-name "node_modules/.bin/" project)
                                       (expand-file-name "tools/" project)
                                       "tools/")
                                 exec-path))))
    (let ((local '("project/node_modules/.bin/tsc" "project/node_modules/.bin/tsgo"
                   "project/tools/tsc" "project/tools/tsgo")))
      ;; The global compiler is used instead.
      (javascript-test--run-isolated
       `(progn
          ,(javascript-test--selected-servers
            (append '("bin/tsc" "bin/typescript-language-server") local) setup)
          (should (equal servers '((tsgo "bin/tsc") (tsgo "bin/tsc")
                                   (tsgo "bin/tsc"))))))
      ;; Without one, the default server is kept.
      (javascript-test--run-isolated
       `(progn
          ,(javascript-test--selected-servers
            (cons "bin/typescript-language-server" local) setup)
          (should (equal (mapcar #'car servers) '(ts-ls ts-ls ts-ls))))))))

(ert-deftest javascript-links-into-the-project-are-not-run ()
  (dolist (case '(("project/node_modules/typescript/bin/tsc" ts-ls)
                  ;; A normal global installation, for example of Homebrew.
                  ("lib/node_modules/typescript/bin/tsc" tsgo)))
    (ert-info ((car case))
      (javascript-test--run-isolated
       `(progn
          ,(javascript-test--selected-servers
            (list (car case) "bin/typescript-language-server")
            `(make-symbolic-link (expand-file-name ,(car case) user-emacs-directory)
                                 (expand-file-name "bin/tsc" user-emacs-directory)))
          (should (equal (mapcar #'car servers)
                         ',(make-list 3 (cadr case)))))))))

(ert-deftest javascript-dap-setup-commands-exist-before-dap-mode ()
  (javascript-test--run-isolated
   '(progn
      (defvar spacemacs--dap-supported-modes nil)
      (setq javascript-backend 'lsp)
      (javascript/pre-init-dap-mode)
      (dolist (command '(dap-js-setup dap-firefox-setup dap-chrome-setup))
        (ert-info ((symbol-name command))
          (should (commandp command))
          (should (locate-library (cadr (symbol-function command))))))
      (should-not (featurep 'dap-mode)))))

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
      (let (all)
        ;; The keys of js2-mode work in rjsx-mode too, which may add some.
        (pcase-dolist (`(,mode . ,count) '((js2-mode . 31) (rjsx-mode . 0)))
          (let ((commands (cl-remove-if-not
                           (lambda (command)
                             (and (symbolp command)
                                  (string-match-p "\\`js\\(?:2r\\|-doc\\)-"
                                                  (symbol-name command))))
                           (alist-get mode test-keys))))
            (ert-info ((symbol-name mode))
              (should (>= (length commands) count)))
            (setq all (append commands all))))
        ;; Usable before their packages are loaded, and defined there.
        (dolist (command all)
          (ert-info ((symbol-name command))
            (should (commandp command))))
        (should-not (featurep 'js2-refactor))
        (dolist (command all)
          (ert-info ((symbol-name command))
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

(defun javascript-test--with-js2 (form)
  "Run FORM with the real hooks and `javascript-test--visit' defined."
  `(progn
     (load ,(concat javascript-test--layers-dir "../core/core-versions.el") nil t)
     (defvar dotspacemacs-scroll-bar-while-scrolling nil)
     (load ,(concat javascript-test--layers-dir "../core/core-hooks.el") nil t)
     (load ,(concat javascript-test--layers-dir
                    "+spacemacs/spacemacs-defaults/funcs.el")
           nil t)
     (add-hook 'hack-local-variables-hook #'spacemacs//run-local-vars-mode-hook)
     (load "js2-mode-autoloads" nil t)
     (defun javascript-test--visit (name &optional content)
       "Visit a file NAME with CONTENT, as the user does."
       (let ((file (expand-file-name name user-emacs-directory))
             (enable-local-variables :safe))
         (write-region (or content "") nil file nil 'silent)
         (set-buffer (find-file-noselect file))))
     ,form))

;; The tide layer is used for TypeScript, too, so it does not decide.
(ert-deftest javascript-default-backend-follows-the-used-layers ()
  (javascript-test--run-isolated
   `(let (used)
      (defalias 'configuration-layer/layer-used-p
        (lambda (layer) (memq layer used)))
      (pcase-dolist (`(,layers . ,expected)
                     '(((tern lsp) . lsp) ((tide tern) . tern) ((tide)) (nil)))
        (setq used layers)
        (makunbound 'javascript-backend)
        (load ,(concat javascript-test--layers-dir "+lang/javascript/config.el")
              nil t)
        (should (eq javascript-backend expected))))))

(ert-deftest javascript-buffers-start-the-selected-backend ()
  (javascript-test--run-isolated
   (javascript-test--with-js2
    '(let (calls)
       (defalias 'spacemacs//tide-setup (lambda () (push '(tide) calls)))
       (defalias 'spacemacs/tern-setup-tern (lambda () (push '(tern) calls)))
       (defalias 'spacemacs//javascript-select-lsp-server #'ignore)
       (defalias 'lsp-deferred
         (lambda ()
           (push (list 'lsp (bound-and-true-p lsp-diagnostics-provider)) calls)))
       (defalias 'configuration-layer/layer-used-p
         (lambda (layer) (memq layer '(lsp tern tide))))
       ;; `tern' is started only when the program is installed.
       (setq exec-path (list user-emacs-directory)
             make-backup-files nil)
       (javascript/init-js2-mode)
       (pcase-dolist (`(,file ,backend ,linter ,expected)
                      '(("a.js" lsp t ((lsp nil))) ("a.cjs" lsp nil ((lsp :none)))
                        ("a.mjs" tide t ((tide))) ("n.js" nil t nil)
                        ("b.js" tern t nil)))
         (ert-info (file)
           (setq calls nil
                 javascript-backend backend
                 javascript-lsp-linter linter)
           (javascript-test--visit file)
           (should (eq major-mode 'js2-mode))
           (should (equal calls expected))))
       ;; The user can choose the command.
       (test-executable "my-node.x")
       (setq exec-suffixes '(".x" ""))
       (defvar tern-command)
       (setq tern-command '("my-node" "tern.js"))
       (javascript-test--visit "e.js")
       (should (equal calls '((tern))))
       (makunbound 'tern-command)
       (test-executable "tern")
       (setq calls nil)
       (javascript-test--visit "c.js")
       (should (equal calls '((tern))))
       ;; A file or directory can choose another backend.
       (setq calls nil
             javascript-backend 'lsp)
       (javascript-test--visit "d.js" "// -*- javascript-backend: tide; -*-\n")
       (should (equal calls '((tide))))))))

(ert-deftest javascript-format-on-save-and-format-key-use-the-selected-tool ()
  (dolist (case '((prettier prettier-js) (web-beautify web-beautify-js)))
    (ert-info ((symbol-name (car case)))
      (javascript-test--run-isolated
       (javascript-test--with-js2
        `(let (calls)
           (defalias 'prettier-js
             (lambda () (interactive) (push 'prettier-js calls)))
           (defalias 'web-beautify-js
             (lambda () (interactive) (push 'web-beautify-js calls)))
           (defvar spacemacs--web-beautify-modes nil)
           (setq javascript-backend 'none
                 javascript-fmt-tool ',(car case)
                 javascript-fmt-on-save t
                 make-backup-files nil)
           (javascript/init-js2-mode)
           (javascript-test--visit "a.js")
           (insert "const a = 1;\n")
           (save-buffer)
           (should (equal calls '(,(cadr case))))
           ;; Other buffers are not formatted.
           (javascript-test--visit "a.txt")
           (insert "a")
           (save-buffer)
           (should (equal calls '(,(cadr case))))
           (javascript/pre-init-prettier-js)
           (javascript/pre-init-web-beautify)
           (should (equal (list spacemacs--prettier-modes
                                spacemacs--web-beautify-modes)
                          ',(if (eq (car case) 'prettier)
                                '((js2-mode) nil)
                              '(nil ((js2-mode . web-beautify-js)))))))))))
  (javascript-test--run-isolated
   '(progn
      (setq javascript-fmt-tool 'eslint)
      (should-error (spacemacs/javascript-format)))))

(ert-deftest javascript-repl-choice-decides-the-buffer-setup ()
  (dolist (repl '(skewer nodejs))
    (ert-info ((symbol-name repl))
      (javascript-test--run-isolated
       (javascript-test--with-js2
        `(progn
           (defalias 'spacemacs/register-repl #'ignore)
           (defmacro spacemacs|hide-lighter (&rest _) nil)
           (load "skewer-mode-autoloads" nil t)
           (load "nodejs-repl-autoloads" nil t)
           (setq javascript-backend 'none
                 javascript-repl ',repl)
           (javascript/init-js2-mode)
           (javascript/init-skewer-mode)
           (javascript/init-nodejs-repl)
           (javascript-test--visit "a.js")
           (should (eq (bound-and-true-p skewer-mode) ,(eq repl 'skewer)))
           (should (eq (plist-get (alist-get 'js2-mode test-keys) "'" #'equal)
                       ',(if (eq repl 'skewer)
                             'spacemacs/skewer-start-repl
                           'nodejs-repl)))))))))

(ert-deftest javascript-buffers-set-up-eslint-errors-and-imenu ()
  (javascript-test--run-isolated
   (javascript-test--with-js2
    '(progn
       (require 'flycheck)
       (defalias 'spacemacs/enable-flycheck #'ignore)
       (defalias 'configuration-layer/layer-used-p
         (lambda (layer) (eq layer 'syntax-checking)))
       (test-executable "eslint_d")
       (setq javascript-backend 'none
             exec-path (list user-emacs-directory))
       (javascript/init-js2-mode)
       (javascript/post-init-flycheck)
       (javascript/post-init-imenu)
       (javascript-test--visit "a.js")
       (should (equal flycheck-javascript-eslint-executable
                      (expand-file-name "eslint_d" user-emacs-directory)))
       (should-not next-error-function)
       (should js2-imenu-extras-mode)))))

(ert-deftest javascript-skewer-evaluates-what-the-user-selected ()
  (javascript-test--run-isolated
   '(let (calls)
      (dolist (command '(skewer-load-buffer skewer-eval-defun skewer-repl
                         evil-insert-state))
        (defalias command (lambda () (push command calls))))
      (defalias 'skewer-eval (lambda (text &rest _) (push text calls)))
      (with-temp-buffer
        (insert "a();\nb();\nc();\n")
        (goto-char 6)
        (push-mark 10 t t)
        (call-interactively #'spacemacs/skewer-eval-region)
        (should (equal calls '("b();")))
        (pcase-dolist (`(,command . ,expected)
                       '((spacemacs/skewer-eval-region-and-focus . "b();")
                         (spacemacs/skewer-load-buffer-and-focus . skewer-load-buffer)
                         (spacemacs/skewer-eval-defun-and-focus . skewer-eval-defun)))
          (setq calls nil)
          (call-interactively command)
          (should (equal (reverse calls)
                         (list expected 'skewer-repl 'evil-insert-state))))))))

(ert-deftest javascript-completion-of-tide-is-only-used-with-tide ()
  (javascript-test--run-isolated
   (javascript-test--with-js2
    '(let (calls)
       (dolist (name '(spacemacs//tide-setup lsp-deferred
                       spacemacs//javascript-select-lsp-server))
         (defalias name #'ignore))
       (defalias 'spacemacs//tide-setup-company
         (lambda (&rest modes) (push modes calls)))
       (defalias 'configuration-layer/layer-used-p
         (lambda (layer) (memq layer '(lsp tide))))
       (javascript/init-js2-mode)
       (javascript/post-init-company)
       (setq javascript-backend 'lsp)
       (javascript-test--visit "a.js")
       (setq javascript-backend nil)
       (javascript-test--visit "n.js")
       (should-not calls)
       (setq javascript-backend 'tide)
       (javascript-test--visit "b.js")
       (should (equal calls '((js2-mode))))))))

;;; javascript-utest.el ends here
