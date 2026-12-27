;;; funcs.el --- DAP mode functions File for Spacemacs  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Ivan Yonchovski (yyoncho@gmail.com)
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


(defun spacemacs//dap-setup-open-buffers ()
  "Set up DAP in the LSP buffers opened before `dap-mode' was loaded.
`dap-mode' only sets up a buffer when LSP starts in it."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (bound-and-true-p lsp-managed-mode)
        (dap--after-open)))))

(defun spacemacs//dap-load-for-saved-breakpoints ()
  "Load `dap-mode' if the current file has saved breakpoints.
Otherwise they would stay invisible until the first DAP command."
  (let ((file buffer-file-name))
    (when (and file
               (not (featurep 'dap-mode))
               (file-readable-p dap-breakpoints-file)
               (with-temp-buffer
                 (insert-file-contents dap-breakpoints-file)
                 (search-forward (prin1-to-string file) nil t)))
      (require 'dap-mode))))

(defvar spacemacs--dap-session-running nil
  "Whether a debug session was running at the last session change.")

(defun spacemacs//dap-update-mouse-support (&rest _)
  "Turn mouse support on with the first debug session and off with the last.
Without a session, a mouse movement would only cancel key sequences.
In between, leave it alone, so that it can be toggled by hand."
  ;; A new session is the current one before it is in the list.
  (let ((running (and (seq-some #'dap--session-running
                                (cons (dap--cur-session) (dap--get-sessions)))
                      t)))
    (unless (eq running spacemacs--dap-session-running)
      (setq spacemacs--dap-session-running running)
      (dap-tooltip-mode (if running 1 -1)))))
