;;; funcs.el --- Markdown Layer Functions File for Spacemacs  -*- lexical-binding: t; -*-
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
      (re-search-forward
       "^[ \t]*\\(?:|[^|\n]+|\\|\\+-+[-+]*\\+\\|┌[─┬┐]\\)" nil t))))

(defun spacemacs//markdown-maybe-enable-valign (&rest _)
  "Enable `valign-mode' in graphical Markdown buffers once a table is present."
  (when (and (display-graphic-p)
             (derived-mode-p 'markdown-mode)
             (not (local-variable-p 'valign-mode)))
    (if (spacemacs//markdown-has-table-p)
        (progn
          (remove-hook 'after-save-hook #'spacemacs//markdown-maybe-enable-valign t)
          (valign-mode 1))
      (add-hook 'after-save-hook #'spacemacs//markdown-maybe-enable-valign nil t))))

(defun spacemacs//markdown-maybe-enable-inline-mermaid ()
  "Enable inline Mermaid diagrams in graphical frames if `mmdc' is available."
  (when (and (display-graphic-p)
             (executable-find (or (bound-and-true-p markdown-mermaid-inline-executable)
                                  "mmdc")))
    (markdown-mermaid-inline-mode 1)))

(defun spacemacs//markdown-fontify-code-block-quiet (orig-fn &rest args)
  "Suppress mode hooks and messages in hidden code-block fontification buffers."
  (let ((inhibit-message t)
        (message-log-max nil)
        (orig-run-mode-hooks (symbol-function 'run-mode-hooks)))
    (cl-letf (((symbol-function 'run-mode-hooks)
               (lambda (&rest hooks)
                 (if (string-prefix-p " *markdown-code-fontification:"
                                      (buffer-name))
                     ;; Preserve non-hook mode setup (`parse-sexp-lookup-properties'
                     ;; and `:after-hook' forms such as cc-mode macro regexps)
                     ;; while skipping user mode hooks and `after-change-major-mode-hook'.
                     (unless delay-mode-hooks
                       (when (and (bound-and-true-p syntax-propertize-function)
                                  (not (local-variable-p 'parse-sexp-lookup-properties)))
                         (setq-local parse-sexp-lookup-properties t))
                       (setq delayed-mode-hooks nil)
                       (dolist (fun (prog1 (nreverse delayed-after-hook-functions)
                                      (setq delayed-after-hook-functions nil)))
                         (funcall fun)))
                   (apply orig-run-mode-hooks hooks)))))
      (apply orig-fn args))))

(defun spacemacs//markdown-set-default-leader-keys (&rest bindings)
  "Bind KEY DEF pairs from BINDINGS on `markdown-mode' if not already bound.
Preserves user leader bindings (including non-prefix commands on shorter
prefixes) configured before `markdown-mode' loads."
  (when (and (fboundp 'spacemacs//init-leader-mode-map)
             (spacemacs//init-leader-mode-map 'markdown-mode
                                              'spacemacs-markdown-mode-map))
    (let ((map spacemacs-markdown-mode-map))
      (while bindings
        (let* ((key (pop bindings))
               (def (pop bindings))
               (kseq (kbd key))
               (existing (lookup-key map kseq)))
          (when (or (null existing)
                    (and (numberp existing)
                         (null (lookup-key map (substring kseq 0 existing)))))
            (define-key map kseq def)))))))

(defun spacemacs//markdown-skip-hidden-heading-markup ()
  "Move point past hidden markup at the start of an ATX heading.
Without this, Emacs moves point from text displayed as an empty string to the
line above, so `evil-insert-line' would edit the wrong line.  It leaves point
alone at the start of the buffer, where a table of contents may be inserted."
  (when (and (not (bobp))
             (equal (get-text-property (point) 'display) "")
             (memq 'markdown-header-delimiter-face
                   (ensure-list (get-text-property (point) 'face)))
             (save-excursion
               (skip-chars-backward "# \t")
               (bolp)))
    (goto-char (next-single-property-change (point) 'display nil
                                            (line-end-position)))))

(defun spacemacs//markdown-setup-hidden-markup ()
  "Keep point on headings while their markup is hidden."
  ;; Run before Evil records where a visual selection ends.
  (add-hook 'post-command-hook
            #'spacemacs//markdown-skip-hidden-heading-markup -50 t))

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
  "Set promotion/demotion on `hjkl' for the given editing STYLE."
  (let ((hjkl-p (spacemacs//support-hjkl-navigation-p style))
        (bindings '(("M-h" . markdown-promote)
                    ("M-j" . markdown-move-down)
                    ("M-k" . markdown-move-up)
                    ("M-l" . markdown-demote))))
    (dolist (s '(normal insert))
      (let ((aux (when (fboundp 'evil-get-auxiliary-keymap)
                   (evil-get-auxiliary-keymap markdown-mode-map s))))
        (if hjkl-p
            (dolist (pair bindings)
              (let ((kseq (kbd (car pair))))
                (when (or (null aux) (null (lookup-key aux kseq)))
                  (evil-define-key s markdown-mode-map kseq (cdr pair)))))
          (when aux
            (dolist (pair bindings)
              (when (eq (lookup-key aux (kbd (car pair))) (cdr pair))
                (evil-define-key s markdown-mode-map
                  (kbd (car pair)) nil)))))))))
