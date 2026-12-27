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
(defvar-local spacemacs--flycheck-first-check nil
  "State of the first syntax check: nil, `waiting' for LSP, or `done'.")

(defun spacemacs//flycheck-let-lsp-start-first ()
  "Return non-nil to keep a deferred syntax check waiting for LSP.
LSP replaces the checker as soon as it is connected, so the first check would
start a program only to discard its result.

The check stays deferred in the meantime.  Any other check replaces it."
  (when flycheck-deferred-syntax-check
    (pcase spacemacs--flycheck-first-check
      ('waiting (or buffer-read-only (not (eq flycheck-checker 'lsp))))
      ('nil
       (when (and (bound-and-true-p lsp--buffer-deferred)
                  (not (bound-and-true-p lsp-mode))
                  (memq (if (boundp 'lsp-diagnostics-provider)
                            lsp-diagnostics-provider
                          :auto)
                        '(:auto :flycheck nil))
                  (not (memq major-mode
                             (bound-and-true-p lsp-diagnostics-disabled-modes)))
                  (flycheck-may-check-automatically))
         ;; `lsp-deferred' starts LSP after 0 seconds of idle time
         (run-with-idle-timer 1 nil #'spacemacs//flycheck-stop-waiting
                              (current-buffer))
         (setq spacemacs--flycheck-first-check 'waiting))))))

(defun spacemacs//flycheck-stop-waiting (buffer &optional waited)
  "Run the first syntax check of BUFFER if it is still deferred.
If LSP is starting, give it some seconds to connect, unless WAITED is non-nil."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (if (and (bound-and-true-p lsp-mode)
               (not (eq flycheck-checker 'lsp))
               (not waited))
          (run-with-timer 5 nil #'spacemacs//flycheck-stop-waiting buffer t)
        (setq spacemacs--flycheck-first-check 'done)
        (when flycheck-mode
          (if (not buffer-read-only)
              ;; This also replaces a check that waits for the user to pause.
              (flycheck-perform-deferred-syntax-check)
            ;; Flycheck would drop the check, but it was allowed when it was
            ;; deferred.  In a hidden buffer it stays deferred.
            (when (and flycheck-deferred-syntax-check (get-buffer-window))
              (flycheck-buffer))))))))

(defun spacemacs//flycheck-annotate ()
  "Annotate errors where Flycheck is on, unless this was already decided.
LSP calls `flycheck-mode' repeatedly, also after annotations were turned off."
  (when (and flycheck-mode (not (local-variable-p 'flycheck-annotate-mode)))
    (flycheck-annotate-mode)))

(defvar-local spacemacs--flycheck-annotate-saved-style nil
  "State of `flycheck-annotate-current-line-style' before lsp-ui hid it.")

(defun spacemacs//flycheck-annotate-yield-to-lsp-ui ()
  "Do not annotate the current line if `lsp-ui-sideline-mode' shows its errors."
  (let ((yield (and lsp-ui-sideline-mode lsp-ui-sideline-show-diagnostics)))
    (unless (eq (not yield) (not spacemacs--flycheck-annotate-saved-style))
      (if yield
          (setq spacemacs--flycheck-annotate-saved-style
                (buffer-local-set-state flycheck-annotate-current-line-style nil))
        (buffer-local-restore-state spacemacs--flycheck-annotate-saved-style)
        (setq spacemacs--flycheck-annotate-saved-style nil))
      (when (bound-and-true-p flycheck-annotate-mode)
        (flycheck-annotate-mode 1)))))  ; redraw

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
