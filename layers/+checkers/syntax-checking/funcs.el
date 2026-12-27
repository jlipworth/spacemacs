;;; funcs.el --- Syntax Checking Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defun spacemacs/enable-flycheck (mode)
  "Use flycheck in MODE by default, if `syntax-checking-enable-by-default' t."
  (when (and syntax-checking-enable-by-default
             (listp flycheck-global-modes)
             (not (eq 'not (car flycheck-global-modes))))
    (add-to-list 'flycheck-global-modes mode)))

;; LSP
(defvar-local spacemacs--flycheck-first-check-postponed nil
  "Non-nil if the first syntax check has already been postponed for LSP.")

(defun spacemacs//flycheck-let-lsp-start-first ()
  "Postpone the first syntax check of a buffer in which LSP is about to start.
LSP replaces the checker as soon as it is connected, so the first check would
start a program only to discard its result.  Check anyway if LSP does not start."
  (when (and flycheck-deferred-syntax-check
             (bound-and-true-p lsp--buffer-deferred)
             (not (bound-and-true-p lsp-mode))
             (not spacemacs--flycheck-first-check-postponed)
             (memq (if (boundp 'lsp-diagnostics-provider)
                       lsp-diagnostics-provider
                     :auto)
                   '(:auto :flycheck nil)))
    (setq spacemacs--flycheck-first-check-postponed t)
    (flycheck-clean-deferred-check)
    ;; `lsp-deferred' starts LSP after 0 seconds of idle time
    (run-with-idle-timer 1 nil #'spacemacs//flycheck-check-without-lsp
                         (current-buffer))))

(defun spacemacs//flycheck-check-without-lsp (buffer)
  "Check the syntax of BUFFER if LSP has not been started in it."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (unless (bound-and-true-p lsp-mode)
        (flycheck-buffer-automatically 'mode-enabled)))))

(defun spacemacs//flycheck-annotate-yield-to-lsp-ui ()
  "Do not annotate the current line if `lsp-ui-sideline-mode' shows its errors."
  (if (and lsp-ui-sideline-mode lsp-ui-sideline-show-diagnostics)
      (setq-local flycheck-annotate-current-line-style nil)
    (kill-local-variable 'flycheck-annotate-current-line-style))
  (when (bound-and-true-p flycheck-annotate-mode)
    (flycheck-annotate-mode 1)))        ; redraw

;; toggle flycheck window
(defun spacemacs/toggle-flycheck-error-list ()
  "Toggle flycheck's error list window.
If the error list is visible, hide it.  Otherwise, show it."
  (interactive)
  (if-let* ((window (flycheck-get-error-list-window)))
      (save-selected-window (quit-window nil window))
    (flycheck-list-errors)))

(defun spacemacs/goto-flycheck-error-list ()
  "Open and go to the error list buffer."
  (interactive)
  (if (flycheck-get-error-list-window)
      (switch-to-buffer flycheck-error-list-buffer)
    (flycheck-list-errors)
    (switch-to-buffer-other-window flycheck-error-list-buffer)))
