;;; funcs.el --- Markdown Layer Functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


(require 'cl-lib)

(defun spacemacs//markdown-has-table-p ()
  "Return non-nil if the current buffer appears to contain a table."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (re-search-forward "^[ \t]*[|+┌]" nil t))))

(defun spacemacs//markdown-maybe-enable-valign (&rest _)
  "Enable `valign-mode' in graphical buffers once a table is present."
  (when (and (display-graphic-p)
             (not (local-variable-p 'valign-mode)))
    (if (spacemacs//markdown-has-table-p)
        (progn
          (remove-hook 'after-save-hook #'spacemacs//markdown-maybe-enable-valign t)
          (valign-mode 1))
      (add-hook 'after-save-hook #'spacemacs//markdown-maybe-enable-valign nil t))))

(defun spacemacs//markdown-fontify-code-block-quiet (orig-fn &rest args)
  "Suppress mode hooks and messages in hidden code-block fontification buffers."
  (let ((inhibit-message t)
        (orig-run-mode-hooks (symbol-function 'run-mode-hooks)))
    (cl-letf (((symbol-function 'run-mode-hooks)
               (lambda (&rest hooks)
                 (unless (string-prefix-p " *markdown-code-fontification:"
                                          (buffer-name))
                   (apply orig-run-mode-hooks hooks)))))
      (apply orig-fn args))))

;; Insert key for markdown a la C-h k
;; Based on SE https://emacs.stackexchange.com/a/2208
(defun spacemacs/insert-keybinding-markdown (key)
  "Ask for a KEY sequence then insert its description wrapped in `~...~'."
  (interactive "kType key sequence: ")
  (let ((tag "~%s~"))
    (if (null (equal key "\r"))
        (insert
         (format tag (help-key-description key nil)))
      (insert (format tag ""))
      (backward-char 1))))

(defun spacemacs//markdown-hjkl-promotion-demotion (style)
  "Set promotion/demotion on 'hjkl' for the given editing STYLE."
  (let ((hjkl-p (spacemacs//support-hjkl-navigation-p style)))
    (dolist (s '(normal insert))
      (evil-define-key s markdown-mode-map
        (kbd "M-h") (when hjkl-p 'markdown-promote)
        (kbd "M-j") (when hjkl-p 'markdown-move-down)
        (kbd "M-k") (when hjkl-p 'markdown-move-up)
        (kbd "M-l") (when hjkl-p 'markdown-demote)))))
