;;; yaml-utest.el --- Unit tests for the YAML layer -*- lexical-binding: t; -*-

;; Needs a batch Emacs started with -Q, with `core', `yaml-mode', `company' and
;; `flycheck' on `load-path'.  No language server is started.
(require 'cl-lib)
(require 'ert)
(require 'use-package)
(require 'core-funcs)
(require 'core-jump)
(require 'core-toggle)

(defconst yaml-test--root
  (expand-file-name "../../../../" (file-name-directory
                                    (or load-file-name buffer-file-name))))

;; Set by the auto-completion layer.
(defvar spacemacs-default-company-backends '(company-capf))
(defvar auto-completion-enable-snippets-in-popup nil)
;; The toggles of these files bind keys.
(defalias 'spacemacs/set-leader-keys #'ignore)

(dolist (file '("+completion/auto-completion/funcs.el"
                "+checkers/syntax-checking/funcs.el"
                "+lang/yaml/config.el"
                "+lang/yaml/packages.el"))
  (load (expand-file-name file (concat yaml-test--root "layers/")) nil t))

(defvar yaml-test--lsp-starts 0)
(defvar yaml-mode-hook)
(defvar syntax-checking-enable-by-default)

(defmacro yaml-test--with-layer (lsp &rest body)
  "Set up the layer with `yaml-enable-lsp' set to LSP, then run BODY."
  (declare (indent 1))
  `(let ((yaml-enable-lsp ,lsp)
         (yaml-mode-hook nil)
         (auto-mode-alist auto-mode-alist)
         (yaml-test--lsp-starts 0))
     (cl-letf (((symbol-function 'lsp-deferred)
                (lambda () (cl-incf yaml-test--lsp-starts))))
       (yaml/init-yaml-mode)
       ,@body)))

(defmacro yaml-test--with-file (name &rest body)
  "Run BODY in a buffer which visits a file called NAME, in its usual mode."
  (declare (indent 1))
  `(with-temp-buffer
     (setq buffer-file-name (expand-file-name ,name temporary-file-directory))
     (unwind-protect
         (progn (set-auto-mode) ,@body)
       (set-buffer-modified-p nil)
       (setq buffer-file-name nil))))

(ert-deftest yaml-files-open-in-yaml-mode ()
  (yaml-test--with-layer nil
    (dolist (name '("a.yml" "a.yaml" "Procfile"))
      (yaml-test--with-file name
        (should (eq major-mode 'yaml-mode))))
    (yaml-test--with-file "Procfile.txt"
      (should-not (eq major-mode 'yaml-mode)))))

(ert-deftest yaml-return-indents-the-new-line ()
  (yaml-test--with-layer nil
    (yaml-test--with-file "a.yml"
      (should (eq (key-binding (kbd "RET")) 'newline-and-indent)))))

(ert-deftest yaml-lsp-starts-only-when-enabled ()
  (should-not yaml-enable-lsp)
  (dolist (case '((nil . 0) (t . 1)))
    (yaml-test--with-layer (car case)
      (yaml-test--with-file "a.yml"
        (should (= yaml-test--lsp-starts (cdr case)))))))

(ert-deftest yaml-company-is-set-up-only-without-lsp ()
  (require 'company)
  (dolist (lsp '(nil t))
    (yaml-test--with-layer lsp
      (yaml/post-init-company)
      (yaml-test--with-file "a.yml"
        (should (eq (bound-and-true-p company-mode) (not lsp)))
        (should (eq (local-variable-p 'company-backends) (not lsp)))
        (unless lsp
          (should (equal company-backends spacemacs-default-company-backends)))))))

(ert-deftest yaml-flycheck-is-enabled ()
  (require 'flycheck)
  (let ((flycheck-global-modes nil)
        (syntax-checking-enable-by-default t))
    (yaml/post-init-flycheck)
    (should (equal flycheck-global-modes '(yaml-mode)))))

(ert-deftest yaml-lsp-layer-is-a-dependency-only-when-enabled ()
  (dolist (lsp '(nil t))
    (let ((yaml-enable-lsp lsp)
          declared)
      (cl-letf (((symbol-function 'configuration-layer/declare-layer-dependencies)
                 (lambda (layers) (setq declared layers))))
        (load (concat yaml-test--root "layers/+lang/yaml/layers.el") nil t))
      (should (equal declared (and lsp '(lsp)))))))

;;; yaml-utest.el ends here
