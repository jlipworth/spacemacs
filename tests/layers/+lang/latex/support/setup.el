;;; setup.el --- Prepare real layer bindings with a test registry -*- lexical-binding: t; -*-

(defvar dotspacemacs-major-mode-leader-key ",")
(defvar dotspacemacs-leader-key "SPC")
(defvar dotspacemacs-emacs-leader-key "M-m")
(defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
(defvar dotspacemacs-editing-style 'vim)
(require 'core-use-package-ext)
(require 'core-jump)
(require 'core-toggle)
(require 'bind-map)
(require 'which-key)
(require 'evil)
(require 'company)
(setq use-package-expand-minimally t)
(spacemacs/use-package-extend)
(evil-mode 1)
(dolist (package '(auctex company-auctex company-math company-reftex
                   evil-tex evil-surround lsp-mode lsp-latex))
  (load (format "%s-autoloads" package) nil t))
(load "auctex-latexmk-autoloads" t t) ; Optional legacy adapter.
(dolist (file '("config.el" "funcs.el"))
  (load (expand-file-name (concat "layers/+completion/auto-completion/" file) bench-root) nil t))

;; Only the layer registry is simulated. Let lsp-deferred load the real client
;; but fail if a visibility callback ever tries to contact the language server.
(defun configuration-layer/layer-used-p (layer)
  (pcase layer
    ('latex t)
    ('bibtex (getenv "BIB_ORDER"))
    ('lsp (not (equal bench-profile "company")))))
(defconst bench-enabled-packages
  (mapcar (lambda (s) (intern (replace-regexp-in-string "-[0-9].*" "" s)))
          (directory-files (getenv "BENCH_PACKAGES") nil "^[^.]")))
(defun configuration-layer/package-used-p (pkg)
  (or (eq pkg 'spacemacs-latex)
      (and (eq pkg 'magic-latex-buffer) (equal bench-profile "magic"))
      (memq pkg bench-enabled-packages)))
(defalias 'configuration-layer/package-usedp #'configuration-layer/package-used-p)
(defun configuration-layer/get-layer-local-dir (_layer)
  (expand-file-name "local/" bench-layer))
(add-hook 'hack-local-variables-hook
          (lambda () (run-hooks (intern (format "%S-local-vars-hook" major-mode)))))
(with-eval-after-load 'lsp-mode
  (advice-add 'lsp :override (lambda (&rest _) (error "Unexpected LSP launch"))))
(defvar latex-enable-magic (equal bench-profile "magic"))
(defvar latex-enable-folding latex-enable-magic)
(when latex-enable-magic
  (autoload 'magic-latex-buffer "magic-latex-buffer" nil t))

(defun bench-setup ()
  (dolist (file '("config.el" "funcs.el" "packages.el"))
    (load (expand-file-name file bench-layer) nil t))
  (when (and (fboundp 'latex/pre-init-auctex-latexmk)
             (string= latex-build-command "LatexMk"))
    (unless (fboundp 'auctex-latexmk-setup)
      (error "This revision requires auctex-latexmk in the ELPA seed"))
    (latex/pre-init-auctex-latexmk)
    (latex/init-auctex-latexmk))
  (when (equal (getenv "BIB_ORDER") "before") (bibtex/post-init-auctex))
  (latex/init-auctex)
  (when (bound-and-true-p latex-enable-cdlatex) (latex/init-cdlatex))
  (latex/init-reftex)
  (latex/init-evil-tex)
  (latex/init-company-auctex)
  (latex/init-company-reftex)
  (latex/post-init-company)
  (when latex-enable-magic (latex/init-magic-latex-buffer))
  (when (eq latex-backend 'lsp) (latex/init-lsp-latex))
  (when (fboundp 'latex/init-spacemacs-latex) (latex/init-spacemacs-latex)))

;;; setup.el ends here
