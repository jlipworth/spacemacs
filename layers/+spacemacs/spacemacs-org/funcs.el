;;; funcs.el --- spacemacs-org layer functions file for Spacemacs.  -*- lexical-binding: t; -*-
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


(defun spacemacs//toc-org-buffer-has-toc-p ()
  "Return non-nil if any heading in the current buffer has a `:toc' tag."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let ((case-fold-search t)
            found)
        (while (and (not found) (search-forward ":toc" nil t))
          (save-excursion
            (beginning-of-line)
            (when (looking-at-p "\\*+ ")
              (setq found t))))
        found))))

(defun spacemacs//toc-org-maybe-enable ()
  "Enable `toc-org' when this buffer has a `:toc' tag.
Otherwise defer loading `toc-org' until saving a buffer where a `:toc' tag
has been added."
  (if (spacemacs//toc-org-buffer-has-toc-p)
      (toc-org-enable)
    (add-hook 'before-save-hook #'spacemacs//toc-org-maybe-enable-on-save nil t)))

(defun spacemacs//toc-org-maybe-enable-on-save ()
  "Lazily enable `toc-org' and update TOC if a `:toc' tag was added."
  (when (spacemacs//toc-org-buffer-has-toc-p)
    (remove-hook 'before-save-hook #'spacemacs//toc-org-maybe-enable-on-save t)
    (toc-org-enable)
    (toc-org-insert-toc)))



(defvar spacemacs-org-src-skipped-hook-functions
  '(auto-compile-mode
    bug-reference-prog-mode
    company-mode
    elisp-slime-nav-mode
    eval-sexp-fu-flash-mode
    flycheck-bashate-setup
    goto-address-prog-mode
    highlight-parentheses-mode
    lsp
    lsp-deferred
    overseer-enable-mode
    spacemacs//activate-smartparens
    spacemacs//enable-hs-minor-mode
    spacemacs//load-evil-lisp-state
    spacemacs//transient-hook-lazy-load-flycheck
    spacemacs/load-yasnippet
    turn-on-evil-matchit-mode)
  "Mode hook functions not to run just to fontify Org source blocks.
They load packages but don't affect how a block looks.  Functions named
\"...setup-backend\" or \"...setup-lsp\" are skipped as well.")

(defun spacemacs//org-src-skip-hook-function-p (function)
  "Return non-nil if FUNCTION needn't run to fontify Org source blocks."
  (and (symbolp function)
       (or (memq function spacemacs-org-src-skipped-hook-functions)
           (string-match-p "setup-\\(?:backend\\|lsp\\)"
                           (symbol-name function)))))

(defun spacemacs//org-src-filter-hook (hook)
  "Remove the functions to skip from HOOK in the current buffer."
  (when (boundp hook)
    (let ((functions (lambda (value)
                       (if (functionp value) (list value) value))))
      (set (make-local-variable hook)
           (seq-remove
            #'spacemacs//org-src-skip-hook-function-p
            (mapcan (lambda (function)
                      (if (eq function t)
                          (copy-sequence
                           (funcall functions (default-value hook)))
                        (list function)))
                    (funcall functions (symbol-value hook))))))))

(defun spacemacs//org-src-prepare-fontification-buffer (lang start end)
  "Create the hidden buffer that fontifies Org source blocks in LANG.
The first block is between START and END.  Do the same as
`org-src-font-lock-fontify-block', but skip the hook functions which only
load LSP, snippets, syntax checking and so on."
  (let* ((mode (org-src-get-lang-mode lang))
         (name (format " *org-src-fontification:%s*" mode)))
    (when (and (functionp mode)
               ;; Org starts the mode again if its name is an alias.
               (not (symbolp (symbol-function mode)))
               (not (get-buffer name)))
      (let ((text (buffer-substring-no-properties start end)))
        (with-current-buffer (get-buffer-create name)
          (condition-case err
              (progn
                ;; Some modes look at the text, for example for a shebang.
                (let ((inhibit-modification-hooks nil))
                  (insert text " "))
                (delay-mode-hooks (funcall mode))
                (mapc #'spacemacs//org-src-filter-hook
                      `(after-change-major-mode-hook
                        ,(intern (format "%S-local-vars-hook" major-mode))
                        ,@delayed-mode-hooks))
                (run-mode-hooks))
            (error
             (if (eq major-mode mode)
                 ;; The mode is on, so Org uses the buffer as it is.
                 (message "Error in %s while fontifying Org source blocks: %s"
                          mode (error-message-string err))
               ;; Let Org try, and report the error.
               (kill-buffer)))))))))
