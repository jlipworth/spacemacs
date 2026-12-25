;;; isolated.el --- Private LaTeX test environment -*- lexical-binding: t; -*-

;; Invoke via run.py, never in the user's Emacs.
(unless (and noninteractive (getenv "BENCH_SOURCE") (getenv "BENCH_PACKAGES")
             (file-equal-p default-directory (expand-file-name "~/")))
  (error "Use the LaTeX test runner"))
(setq user-emacs-directory (expand-file-name "~/.emacs.d/")
      package-user-dir (expand-file-name "elpa/" user-emacs-directory)
      package-quickstart-file (expand-file-name "quickstart.el" user-emacs-directory)
      spacemacs-cache-directory (expand-file-name ".cache/" user-emacs-directory)
      auto-save-default nil
      native-comp-jit-compilation nil
      ;; Advice in Evil and lsp-mode otherwise launches synchronous compilers
      ;; to rebuild native trampolines in every empty per-trial cache.
      native-comp-enable-subr-trampolines nil
      create-lockfiles nil
      make-backup-files nil
      gc-cons-threshold (* 128 1024 1024))
(when (fboundp 'startup-redirect-eln-cache)
  (startup-redirect-eln-cache (expand-file-name "eln-cache/" user-emacs-directory)))

(require 'cl-lib)
(require 'subr-x)
(defvar load-hints nil) ; Set by Spacemacs-generated package autoloads.
(defconst bench-root (file-name-as-directory (getenv "BENCH_SOURCE")))
(defvar spacemacs-start-directory bench-root)
(defconst bench-layer (expand-file-name "layers/+lang/latex/" bench-root))
(defconst bench-tests (expand-file-name "tests/layers/+lang/latex/" bench-root))
(defconst bench-profile (getenv "BENCH_PROFILE"))
(dolist (dir (directory-files (getenv "BENCH_PACKAGES") t "^[^.]"))
  (add-to-list 'load-path dir))
(add-to-list 'load-path (expand-file-name "core/" bench-root))
(add-to-list 'load-path (expand-file-name "local/spacemacs-latex/" bench-layer))
;;; isolated.el ends here
