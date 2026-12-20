;;; packages.el --- ESS (R) Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.


(defconst ess-packages
  '(
    company
    flycheck
    ess
    ess-R-data-view
    golden-ratio
    org))

(defun ess/post-init-company ()
  ;; Julia
  (spacemacs|add-company-backends
    :backends company-ess-julia-objects
    :modes ess-julia-mode inferior-ess-julia-mode)
  ;; R
  (spacemacs|add-company-backends
    :backends (company-R-library company-R-args company-R-objects :separate)
    :modes inferior-ess-r-mode)

  ;; Set R company to lsp manually to include file completion
  (unless (eq ess-r-backend 'lsp)
    (spacemacs|add-company-backends
      :backends (company-R-library company-R-args company-R-objects :separate)
      :modes ess-r-mode)))

(defun ess/post-init-flycheck ()
  ;; ESS enables `flymake-mode' in `ess-r-mode-hook' before
  ;; `global-flycheck-mode' or `lsp-deferred' runs, leaving duplicate
  ;; `ess-r-flymake' R subprocesses running alongside flycheck/LSP.
  (setq ess-use-flymake nil)
  ;; Under LSP, `lsp-diagnostics-flycheck-enable' enables `flycheck-mode'
  ;; once attached; adding `ess-r-mode' to `flycheck-global-modes' eagerly
  ;; runs `flycheck-r-has-lintr' synchronously before `lsp-deferred' attaches.
  (unless (eq ess-r-backend 'lsp)
    (spacemacs/enable-flycheck 'ess-r-mode)))

(defun ess/init-ess ()
  (use-package ess
    :defer t
    :init
    (setq ess-use-company nil
          ess-use-toolbar nil
          ess-offset-continued 'straight
          ess-nuke-trailing-whitespace-p t
          ess-default-style 'DEFAULT)

    ;; add support for evil states
    (evil-set-initial-state 'ess-help-mode 'motion)

    (spacemacs/register-repl 'ess-r-mode #'spacemacs/ess-start-repl "ess")

    (add-hook 'ess-r-mode-local-vars-hook #'spacemacs//ess-may-setup-r-lsp)
    (add-hook 'inferior-ess-mode-hook
              'spacemacs//ess-fix-read-only-inferior-ess-mode)

    ;; Bind keys per feature instead of requiring `ess-site' in `:config',
    ;; which fires mid-load when `ess.el' provides `ess' and re-enters
    ;; `ess-r-mode' / `ess-mode' while eagerly loading SAS, BUGS, S+, and toolbar.
    (with-eval-after-load 'ess-mode
      (define-key ess-mode-map (kbd "s-<return>") #'ess-eval-line))
    (with-eval-after-load 'ess-julia
      (spacemacs/ess-bind-keys-for-julia))
    (with-eval-after-load 'ess-r-mode
      (spacemacs/ess-bind-keys-for-r)
      (unless (eq ess-r-backend 'lsp)
        (spacemacs/declare-prefix-for-mode 'ess-r-mode "mg" "goto")
        (define-key ess-doc-map "h" #'ess-display-help-on-object)))
    (with-eval-after-load 'ess-inf
      (spacemacs/ess-bind-keys-for-inferior)))

  ;; xref integration added with #96ef5a6
  (spacemacs|define-jump-handlers ess-mode 'xref-find-definitions))

(defun ess/init-ess-R-data-view ()
  (use-package ess-R-data-view
    :defer t
    :config
    (dolist (mode '(ess-julia-mode ess-r-mode inferior-ess-mode))
      (spacemacs/set-leader-keys-for-major-mode mode
        "hp" #'ess-R-dv-pprint
        "ht" #'ess-R-dv-ctable))))

(defun ess/pre-init-golden-ratio ()
  (spacemacs|use-package-add-hook golden-ratio
    :post-config
    (dolist (f '(ess-eval-buffer-and-go
                 ess-eval-function-and-go
                 ess-eval-line-and-go))
      (add-to-list 'golden-ratio-extra-commands f))))

(defun ess/pre-init-org ()
  (spacemacs|use-package-add-hook org
    :post-config (add-to-list 'org-babel-load-languages '(R . t))))
