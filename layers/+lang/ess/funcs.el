;;; funcs.el --- ESS Layer functions File  -*- lexical-binding: t; -*-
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



;; R

(defun spacemacs//ess-may-setup-r-lsp ()
  "Conditionally setup LSP based on backend."
  (when (eq ess-r-backend 'lsp)
    (spacemacs//ess-setup-r-lsp)))

(defun spacemacs//ess-setup-r-lsp ()
  "Setup LSP backend."
  (if (configuration-layer/layer-used-p 'lsp)
      (progn
        (remove-hook 'eldoc-documentation-functions #'ess-r-eldoc-function t)
        (remove-hook 'completion-at-point-functions #'ess-r-object-completion t)
        (remove-hook 'completion-at-point-functions #'ess-r-package-completion t)
        (lsp-deferred))
    (message "`lsp' layer is not installed, please add `lsp' layer to your dotfile.")))

(defun spacemacs//ess-setup-r-company ()
  "Conditionally setup `company' backends for `ess-r-mode' based on backend."
  (pcase ess-r-backend
    ('lsp (spacemacs|add-company-backends
            :backends company-capf
            :modes ess-r-mode
            :append-hooks nil
            :call-hooks t))
    (_ (spacemacs|add-company-backends
         :backends (company-R-library company-R-args company-R-objects :separate)
         :modes ess-r-mode
         :append-hooks nil
         :call-hooks t))))

(defun spacemacs//ess-setup-r-flycheck ()
  "Enable `flycheck-mode' in `ess-r-mode' when not using LSP."
  (when (and (bound-and-true-p syntax-checking-enable-by-default)
             (not (eq ess-r-backend 'lsp)))
    (flycheck-mode 1)))


;; Key Bindings

(defun spacemacs//ess-bind-keys-for-mode (mode)
  "Bind shared ESS help and extra keys in MODE."
  (let* ((smap (intern (format "spacemacs-%s-map" mode)))
         (raw-h (and (boundp smap)
                     (keymapp (symbol-value smap))
                     (lookup-key (symbol-value smap) (kbd "h"))))
         (existing-h (cond
                      ((keymapp raw-h) raw-h)
                      ((and (consp raw-h)
                            (stringp (car raw-h))
                            (keymapp (cdr raw-h)))
                       (cdr raw-h))))
         (doc-map (if (and existing-h (not (eq existing-h ess-doc-map)))
                      existing-h
                    (make-sparse-keymap))))
    (set-keymap-parent doc-map ess-doc-map)
    (spacemacs/set-leader-keys-for-major-mode mode
      "h" doc-map                   ;; help (isolated copy inheriting `ess-doc-map')
      "E" 'ess-extra-map)           ;; extra
    ;; Declare prefixes after binding keymaps so `which-key' labels are not
    ;; overwritten by `define-key'.
    (spacemacs/declare-prefix-for-mode mode "mE" "extra")
    (spacemacs/declare-prefix-for-mode mode "mh" "help")))


(defun spacemacs//ess-bind-repl-keys-for-mode (mode)
  "Set the REPL keys in MODE."
  (spacemacs/declare-prefix-for-mode mode "ms" "repl")
  (spacemacs/set-leader-keys-for-major-mode mode
    ","  #'ess-eval-region-or-function-or-paragraph-and-step
    "'"  #'spacemacs/ess-start-repl
    "si" #'spacemacs/ess-start-repl
    "ss" #'ess-switch-to-inferior-or-script-buffer
    "sS" #'ess-switch-process
    "sB" #'ess-eval-buffer-and-go
    "sb" #'ess-eval-buffer
    "sd" #'ess-eval-region-or-line-and-step
    "sD" #'ess-eval-function-or-paragraph-and-step
    "sL" #'ess-eval-line-and-go
    "sl" #'ess-eval-line
    "sQ" #'ess-quit
    "sR" #'ess-eval-region-and-go
    "sr" #'ess-eval-region
    "sF" #'ess-eval-function-and-go
    "sf" #'ess-eval-function))

(defun spacemacs/ess-bind-keys-for-julia ()
  (spacemacs//ess-bind-keys-for-mode 'ess-julia-mode)
  (spacemacs//ess-bind-repl-keys-for-mode 'ess-julia-mode))

(defun spacemacs/ess-bind-keys-for-r ()
  (when ess-assign-key
    (define-key ess-r-mode-map ess-assign-key #'ess-insert-assign)
    (define-key inferior-ess-r-mode-map ess-assign-key #'ess-insert-assign))

  (spacemacs//ess-bind-keys-for-mode 'ess-r-mode)
  (let ((pkg-dev-map (make-sparse-keymap)))
    (set-keymap-parent pkg-dev-map ess-r-package-dev-map)
    (spacemacs/set-leader-keys-for-major-mode 'ess-r-mode
      "d" 'ess-dev-map              ;; debug
      "D" pkg-dev-map)              ;; devtools
    (spacemacs/declare-prefix-for-mode 'ess-r-mode "md" "debug")
    (spacemacs/declare-prefix-for-mode 'ess-r-mode "mD" "devtools")
    (spacemacs/declare-prefix-for-mode 'ess-r-mode "mDc" "check"))
  (spacemacs//ess-bind-repl-keys-for-mode 'ess-r-mode))

(defun spacemacs/ess-bind-keys-for-inferior ()
  (when (eq (bound-and-true-p dotspacemacs-editing-style) 'vim)
    (define-key inferior-ess-mode-map (kbd "C-j") #'comint-next-input)
    (define-key inferior-ess-mode-map (kbd "C-k") #'comint-previous-input))

  (spacemacs/declare-prefix-for-mode 'inferior-ess-r-mode "mh" "help")
  (dolist (mode '(inferior-ess-mode inferior-ess-r-mode inferior-ess-julia-mode))
    (spacemacs/declare-prefix-for-mode mode "ms" "repl")
    (spacemacs/set-leader-keys-for-major-mode mode
      ","  #'ess-smart-comma
      "ss" #'ess-switch-to-inferior-or-script-buffer
      "sS" #'ess-switch-process
      "sQ" #'ess-quit)))


;; REPL

(defun spacemacs/ess-start-repl ()
  "Start a REPL corresponding to the `ess-language' of the current buffer."
  (interactive)
  (let ((lang (bound-and-true-p ess-language)))
    (cond
     ((string= "SAS" lang) (call-interactively 'SAS))
     ((string= "julia" lang) (call-interactively 'julia))
     (t (call-interactively 'R)))))

(defun spacemacs//ess-fix-read-only-inferior-ess-mode ()
  "Fixes a bug when `comint-prompt-read-only' is non-nil.
See https://github.com/emacs-ess/ESS/issues/300"
  (when comint-prompt-read-only
    (setq-local comint-use-prompt-regexp nil)
    (setq-local inhibit-field-text-motion nil)))


;; Data viewer

(defun spacemacs//ess-R-dv-type-of ()
  "Return the type of the R object at point for `ess-R-dv-ctable'.
The original cuts off the last letter of the class, so no object is
recognized, and it cannot read objects with several classes."
  (car (ess-get-words-from-vector
        (format "local({ x <- %s; if (is.data.frame(x)) 'data.frame' else if (is.matrix(x)) 'matrix' else class(x)[1] })\n"
                (current-word)))))

(defun spacemacs//ess-R-dv-get (name)
  "Return R code that prints the object NAME for `ess-R-data-view'.
Print each row on one line, since `ess-R-dv-ctable' cannot read wrapped
rows, and tibbles like other data frames."
  (format "local({ x <- get(%s); op <- options(width = 10000L); on.exit(options(op)); print(if (is.data.frame(x)) as.data.frame(x) else x) })\n"
          (ess-R-dv-quote name)))


;; Org Babel

(defun spacemacs//ess-load-for-babel-session (session &rest _)
  "Load ESS before Org starts the R session SESSION.
Org binds `ess-directory' and `ess-directory-function' while it loads
ESS, which then fails to define them as variable aliases."
  (unless (equal session "none")
    (require 'ess-r-mode)))
