;;; ess-utest.el --- Unit tests for the ESS (R) layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with ESS on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst ess-test--layer-dir
  (expand-file-name "../../../../layers/+lang/ess/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun ess-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "ess-utest-" nil ".el"))
        (state (make-temp-file "ess-utest-state-" t)))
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

(ert-deftest ess-init-avoids-ess-site-double-load-and-binds-maps ()
  (ess-test--run-isolated
   `(let ((loaded-files nil)
          (registered-repls nil)
          (major-mode-bindings nil)
          (declared-prefixes nil))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) t)
      (defun evil-set-initial-state (_mode _state) nil)
      (defun spacemacs/register-repl (feature fn &optional tag)
        (push (list feature fn tag) registered-repls))
      (defun spacemacs/declare-prefix-for-mode (mode prefix name)
        (push (list mode prefix name) declared-prefixes))
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
        (push (cons mode bindings) major-mode-bindings))
      (add-hook 'after-load-functions
                (lambda (file) (push (file-name-base file) loaded-files)))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      (setq ess-assign-key "\M--")
      (ess/init-ess)
      (should-not (featurep 'ess))
      (should-not ess-use-toolbar)
      (should (equal (car registered-repls)
                     '(ess-r-mode spacemacs/ess-start-repl "ess")))
      ;; Loading `ess-r-mode' must not load `ess-site' or recursively double-load.
      (require 'ess-r-mode)
      (should-not (featurep 'ess-site))
      (should-not (featurep 'ess-sas-d))
      (should-not (featurep 'ess-bugs-d))
      (should-not (featurep 'essd-els))
      (should-not (featurep 'ess-toolbar))
      (should (= 1 (cl-count "ess-r-mode" loaded-files :test #'equal)))
      (should (= 1 (cl-count "ess-mode" loaded-files :test #'equal)))
      ;; Keymaps bound via targeted `with-eval-after-load' blocks.
      (should (eq (lookup-key ess-mode-map (kbd "s-<return>")) #'ess-eval-line))
      (should (eq (lookup-key ess-r-mode-map ess-assign-key) #'ess-insert-assign))
      (should (eq (lookup-key inferior-ess-r-mode-map ess-assign-key)
                  #'ess-insert-assign))
      (should (eq (lookup-key inferior-ess-mode-map (kbd "C-j"))
                  #'comint-next-input))
      (should (eq (lookup-key inferior-ess-mode-map (kbd "C-k"))
                  #'comint-previous-input))
      (should (assq 'ess-r-mode major-mode-bindings))
      (should (assq 'inferior-ess-r-mode major-mode-bindings))
      (should-not (assq 'ess-julia-mode major-mode-bindings)))))

(ert-deftest ess-post-init-flycheck-disables-flymake-and-gates-lsp ()
  (ess-test--run-isolated
   `(let ((enabled-modes nil))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) t)
      (defun spacemacs/enable-flycheck (mode) (push mode enabled-modes))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      ;; Under LSP: disable `ess-use-flymake' and skip eager `flycheck-global-modes'.
      (setq ess-r-backend 'lsp
            ess-use-flymake t)
      (ess/post-init-flycheck)
      (should-not ess-use-flymake)
      (should-not (memq 'ess-r-mode enabled-modes))
      ;; Verify `ess-r-mode' does not enable `flymake-mode' when `ess-use-flymake' is nil.
      (require 'ess-r-mode)
      (with-temp-buffer
        (ess-r-mode)
        (should-not (bound-and-true-p flymake-mode)))
      ;; Under non-LSP `ess' backend: still disable flymake and enable flycheck.
      (setq ess-r-backend 'ess
            ess-use-flymake t
            enabled-modes nil)
      (ess/post-init-flycheck)
      (should-not ess-use-flymake)
      (should (memq 'ess-r-mode enabled-modes)))))

(ert-deftest ess-lsp-uses-local-vars-hook-and-removes-ess-eldoc ()
  (ess-test--run-isolated
   `(let ((lsp-called 0))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) t)
      (defun evil-set-initial-state (_mode _state) nil)
      (defun spacemacs/register-repl (_feature _fn &optional _tag) nil)
      (defun spacemacs/declare-prefix-for-mode (_mode _prefix _name) nil)
      (defun spacemacs/set-leader-keys-for-major-mode (_mode &rest _bindings) nil)
      (defun lsp-deferred () (cl-incf lsp-called))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      (ess/init-ess)
      (should (memq #'spacemacs//ess-may-setup-r-lsp ess-r-mode-local-vars-hook))
      (should-not (memq #'spacemacs//ess-may-setup-r-lsp
                        (bound-and-true-p ess-r-mode-hook)))
      (require 'ess-r-mode)
      (with-temp-buffer
        (ess-r-mode)
        (should (memq #'ess-r-eldoc-function eldoc-documentation-functions))
        (spacemacs//ess-may-setup-r-lsp)
        (should (= lsp-called 1))
        (should-not (memq #'ess-r-eldoc-function eldoc-documentation-functions))))))

(ert-deftest ess-jump-handler-repl-fallback-and-keymap-isolation ()
  (ess-test--run-isolated
   `(let ((mode-maps (make-hash-table :test #'eq))
          (repl-started nil))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) nil)
      (defun evil-set-initial-state (_mode _state) nil)
      (defun spacemacs/register-repl (_feature _fn &optional _tag) nil)
      (defun spacemacs/declare-prefix-for-mode (_mode _prefix _name) nil)
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
        (let ((map (or (gethash mode mode-maps)
                       (puthash mode (make-sparse-keymap) mode-maps))))
          (while bindings
            (define-key map (kbd (pop bindings)) (pop bindings)))))
      (defun R () (interactive) (push 'R repl-started))
      (defun SAS () (interactive) (push 'SAS repl-started))
      (defun julia () (interactive) (push 'julia repl-started))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      ;; Jump handler is unquoted `xref-find-definitions' on `ess-r-mode'.
      (should (equal spacemacs-jump-handlers-ess-r-mode '(xref-find-definitions)))
      (should-not (boundp 'spacemacs-jump-handlers-ess-mode))
      ;; Initialize ESS and `ess-R-data-view' (non-LSP backend).
      (setq ess-r-backend 'ess)
      (ess/init-ess)
      (ess/init-ess-R-data-view)
      (should (eq ess-style 'DEFAULT))
      (require 'ess-r-mode)
      ;; `ess-r-mode' gets `hh', `hp', `ht' AND inherits `hd' without mutating global `ess-doc-map'.
      (let ((rmap (gethash 'ess-r-mode mode-maps))
            (imap (gethash 'inferior-ess-r-mode mode-maps)))
        (should (eq (lookup-key rmap (kbd "h h")) #'ess-display-help-on-object))
        (should (eq (lookup-key rmap (kbd "h d")) #'ess-display-help-on-object))
        (should (eq (lookup-key rmap (kbd "h p")) #'ess-R-dv-pprint))
        (should (eq (lookup-key rmap (kbd "h t")) #'ess-R-dv-ctable))
        (should (eq (lookup-key imap (kbd "h p")) #'ess-R-dv-pprint))
        (should (eq (lookup-key imap (kbd "h t")) #'ess-R-dv-ctable))
        (should-not (lookup-key ess-doc-map "h"))
        (should-not (lookup-key ess-doc-map "p"))
        (should-not (lookup-key ess-doc-map "t"))
        (should-not (gethash 'ess-julia-mode mode-maps)))
      ;; `spacemacs/ess-start-repl' falls back to R outside ESS buffers.
      (cl-letf (((symbol-function 'R)
                 (lambda () (interactive) (push 'R repl-started)))
                ((symbol-function 'SAS)
                 (lambda () (interactive) (push 'SAS repl-started)))
                ((symbol-function 'julia)
                 (lambda () (interactive) (push 'julia repl-started))))
        (let ((ess-language "Initial"))
          (spacemacs/ess-start-repl))
        (let ((ess-language "julia"))
          (spacemacs/ess-start-repl)))
      (should (equal repl-started '(julia R)))
      ;; `spacemacs//ess-fix-read-only-inferior-ess-mode' only overrides when `comint-prompt-read-only' is non-nil.
      (with-temp-buffer
        (setq-local comint-use-prompt-regexp t)
        (let ((comint-prompt-read-only nil))
          (spacemacs//ess-fix-read-only-inferior-ess-mode)
          (should comint-use-prompt-regexp))
        (let ((comint-prompt-read-only t))
          (spacemacs//ess-fix-read-only-inferior-ess-mode)
          (should-not comint-use-prompt-regexp))))))

(ert-deftest ess-preserves-which-key-prefix-labels-and-user-help-bindings ()
  (ess-test--run-isolated
   `(progn
      (require 'which-key)
      (defvar spacemacs-ess-r-mode-map (make-sparse-keymap))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) nil)
      (defun evil-set-initial-state (_mode _state) nil)
      (defun spacemacs/register-repl (_feature _fn &optional _tag) nil)
      (defun spacemacs/declare-prefix-for-mode (mode prefix name)
        (when (eq mode 'ess-r-mode)
          (which-key-add-keymap-based-replacements spacemacs-ess-r-mode-map
            (substring prefix 1) name)))
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
        (when (eq mode 'ess-r-mode)
          (while bindings
            (define-key spacemacs-ess-r-mode-map (kbd (pop bindings)) (pop bindings)))))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      ;; Simulate a user-config binding under `SPC m h z' registered BEFORE `ess-r-mode' loads.
      (spacemacs/set-leader-keys-for-major-mode 'ess-r-mode "hz" #'ignore)
      (setq ess-r-backend 'ess)
      (ess/init-ess)
      (ess/init-ess-R-data-view)
      (require 'ess-r-mode)
      ;; User binding, `ess-doc-map' inheritance, and `ess-R-data-view' all coexist.
      (should (eq (lookup-key spacemacs-ess-r-mode-map (kbd "h z")) #'ignore))
      (should (eq (lookup-key spacemacs-ess-r-mode-map (kbd "h d")) #'ess-display-help-on-object))
      (should (eq (lookup-key spacemacs-ess-r-mode-map (kbd "h h")) #'ess-display-help-on-object))
      (should (eq (lookup-key spacemacs-ess-r-mode-map (kbd "h p")) #'ess-R-dv-pprint))
      ;; `which-key' prefix labels are preserved (not overwritten to `+prefix' or map names).
      (let ((bindings (which-key--get-keymap-bindings spacemacs-ess-r-mode-map)))
        (should (equal (cdr (assoc "h" bindings)) "group:help"))
        (should (equal (cdr (assoc "d" bindings)) "group:debug"))
        (should (equal (cdr (assoc "D" bindings)) "group:devtools"))
        (should (equal (cdr (assoc "E" bindings)) "group:extra"))))))
