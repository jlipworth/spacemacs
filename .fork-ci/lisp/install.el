;;; install.el --- Verify the installation of all packages -*- lexical-binding: t; -*-
;; start.el has installed them before this file is loaded.

(dolist (name configuration-layer--used-packages)
  (let ((pkg (configuration-layer/get-package name)))
    (when (and (cfgl-package-used-p pkg)
               (not (oref pkg :excluded))
               (not (memq (oref pkg :location) '(built-in site local)))
               (not (stringp (oref pkg :location)))
               (not (package-installed-p name)))
      (ci-report "not installed" name (car (oref pkg :owners))))))
(ci-check-startup "first start")
;; A layer can exclude a package which another one needs when checked alone.
(dolist (name (hash-table-keys configuration-layer--indexed-packages))
  (let ((pkg (configuration-layer/get-package name)))
    (when (and (oref pkg :excluded) (eq 'elpa (oref pkg :location)) (not (package-installed-p name))
               (assq name package-archive-contents))
      (configuration-layer//install-from-elpa name))))
(ci--compile-packages)
;; Not while packages are installed: it would disturb the compilation of others.
(when (and (package-installed-p 'vterm) (executable-find "cmake"))
  (setq vterm-always-compile-module t)
  (require 'vterm)
  (delete-directory (expand-file-name "build" (package-desc-dir (cadr (assq 'vterm package-alist)))) t))
(ci-report "done" (length configuration-layer--used-packages))
