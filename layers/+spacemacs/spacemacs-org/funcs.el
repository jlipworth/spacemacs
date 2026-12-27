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



(defvar spacemacs-org-src-fontify-functions
  '(highlight-numbers-mode rainbow-delimiters-mode)
  "Mode hook functions that affect how Org source blocks are fontified.
Other hook functions don't run in the hidden buffers used for this.")

(defun spacemacs//org-src-prepare-fontification-buffer (lang &rest _)
  "Create the hidden buffer that fontifies Org source blocks in LANG.
`org-src-font-lock-fontify-block' would run all hooks of the major mode in
it, and thus load and start LSP, snippets, syntax checking and so on as soon
as a source block is displayed."
  (let* ((mode (org-src-get-lang-mode lang))
         (name (format " *org-src-fontification:%s*" mode)))
    (when (and (functionp mode) (not (get-buffer name)))
      (with-current-buffer (get-buffer-create name)
        ;; After an error Org tries again and reports it.
        (ignore-errors
          (delay-mode-hooks (funcall mode))
          (dolist (function spacemacs-org-src-fontify-functions)
            (when (seq-some (lambda (hook)
                              (and (boundp hook)
                                   (memq function
                                         (ensure-list (default-value hook)))))
                            delayed-mode-hooks)
              (funcall function)))
          (when (bound-and-true-p global-hl-todo-mode)
            (hl-todo--turn-on-mode-if-desired)))))))
