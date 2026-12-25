;;; spacemacs-latex-format.el --- On-demand LaTeX formatting -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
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

;;; Code:

(defvar latex-formatter)
(defvar lsp-latex-latex-formatter)
(declare-function lsp-format-buffer "lsp-mode")

(defvar-local spacemacs--latex-format-process nil)

(defun spacemacs//latex-format-stop ()
  "Stop the formatter attached to the current buffer."
  (let ((process spacemacs--latex-format-process))
    (setq spacemacs--latex-format-process nil)
    (when (process-live-p process)
      (delete-process process))))

(defun spacemacs//latex-format-replace (output)
  "Replace the full buffer from OUTPUT, preserving point and narrowing."
  (let ((bounds (when (buffer-narrowed-p) (list (point-min) (point-max))))
        fallback)
    (save-restriction
      (widen)
      (let ((positions
             (save-excursion
               (mapcar (lambda (pos)
                         (goto-char pos)
                         (cons (line-number-at-pos) (current-column)))
                       (cons (point) bounds)))))
        ;; Repeated changes can run well past MAX-SECS without a cost cap.
        (unless (replace-buffer-contents output 0.01 32)
          (setq fallback positions))))
    ;; A full replacement collapses all markers.  Restore by line and column.
    (when fallback
      (widen)
      (let ((positions (mapcar (lambda (pos)
                                 (goto-char (point-min))
                                 (forward-line (1- (car pos)))
                                 (move-to-column (cdr pos))
                                 (point))
                               fallback)))
        (when bounds (apply #'narrow-to-region (cdr positions)))
        (goto-char (car positions))))))

(defun spacemacs//latex-format-finish (process tick output errors)
  "Apply successful PROCESS output only if the source still matches TICK.
Keep diagnostics from ERRORS separate from formatted text in OUTPUT."
  (let ((tool (file-name-nondirectory (car (process-command process)))))
    (cond
     ((eq (process-status process) 'signal)
      (message "%s interrupted or timed out" tool))
     ((not (zerop (process-exit-status process)))
      (message "%s failed (%s): %s" tool (process-exit-status process)
               (with-current-buffer errors
                 (buffer-substring-no-properties (point-min)
                                                 (min (point-max) 501)))))
     ((or buffer-read-only (/= tick (buffer-chars-modified-tick)))
      (message "Discarded %s output because the buffer changed" tool))
     ((with-current-buffer output
        (goto-char (point-min))
        (not (re-search-forward "[^ \t\r\n]" nil t)))
      (message "Discarded empty output from %s" tool))
     (t
      (undo-boundary)
      (atomic-change-group (spacemacs//latex-format-replace output))
      (undo-boundary)))))

(defun spacemacs//latex-format-external (program)
  "Format a private snapshot asynchronously with PROGRAM.
Use a file so a slow tool cannot block Emacs reading a large input pipe."
  (when spacemacs--latex-format-process
    (user-error "LaTeX formatting is already running"))
  (let* ((source (current-buffer))
         (tick (buffer-chars-modified-tick))
         (coding-system-for-write 'utf-8-unix)
         (input (make-temp-file "latex-format-" nil ".tex"
                                (buffer-substring-no-properties
                                 (point-min) (point-max))))
         (output (generate-new-buffer " *latex-format*" t))
         (errors (generate-new-buffer " *latex-format-errors*" t))
         (discard-input (lambda () (ignore-errors (delete-file input))))
         (cleanup (lambda ()
                    (remove-hook 'kill-emacs-hook discard-input)
                    (funcall discard-input)
                    (kill-buffer output)
                    (kill-buffer errors)))
         process timer)
    (unwind-protect
        (setq process
              (make-process
               :name "latex-format" :buffer output :stderr errors
               :coding 'utf-8-unix :connection-type 'pipe :noquery t
               :command (list program
                              (if (string= (file-name-base program) "tex-fmt")
                                  "--print"
                                (concat "-g=" null-device))
                              input)
               :sentinel
               (lambda (proc _event)
                 (when (memq (process-status proc) '(exit signal))
                   (unwind-protect
                       (when (buffer-live-p source)
                         (with-current-buffer source
                           (when (eq proc spacemacs--latex-format-process)
                             (setq spacemacs--latex-format-process nil)
                             (remove-hook 'kill-buffer-hook
                                          #'spacemacs//latex-format-stop t)
                             (remove-hook 'change-major-mode-hook
                                          #'spacemacs//latex-format-stop t)
                             (spacemacs//latex-format-finish
                              proc tick output errors))))
                     (cancel-timer timer)
                     (funcall cleanup))))))
      (unless process (funcall cleanup)))
    (setq spacemacs--latex-format-process process
          timer (run-at-time 30 nil #'delete-process process))
    ;; The process sentinel may never run on normal Emacs exit.
    (add-hook 'kill-emacs-hook discard-input)
    (add-hook 'kill-buffer-hook #'spacemacs//latex-format-stop nil t)
    (add-hook 'change-major-mode-hook #'spacemacs//latex-format-stop nil t)
    process))

(defun spacemacs//latex-format-program ()
  "Resolve the selected local formatter in the current buffer."
  (unless default-directory
    (user-error "LaTeX formatter needs a working directory"))
  (when (or (file-remote-p default-directory)
            (and buffer-file-name (file-remote-p buffer-file-name)))
    (user-error "Local LaTeX formatters require a local buffer"))
  (unless (file-directory-p default-directory)
    (user-error "LaTeX formatter working directory is missing"))
  (pcase latex-formatter
    ('auto
     (or (executable-find "tex-fmt")
         (executable-find "latexindent")
         (user-error "Install tex-fmt or latexindent to format LaTeX")))
    ((or 'tex-fmt 'latexindent)
     (or (executable-find (symbol-name latex-formatter))
         (user-error "Cannot find %s in exec-path" latex-formatter)))
    (_ (user-error "Unknown LaTeX formatter: %S" latex-formatter))))

;;;###autoload
(defun spacemacs/latex-format-buffer ()
  "Format this buffer using `latex-formatter', without saving it.
In auto mode prefer an explicitly configured TexLab formatter.  The
lsp-latex default, \"texlab\", is not implemented for LaTeX.  In that
case run tex-fmt or latexindent directly without changing LSP settings."
  (interactive "*")
  (barf-if-buffer-read-only)
  (let* ((managed (bound-and-true-p lsp-managed-mode))
         (setting (and managed (bound-and-true-p lsp-latex-latex-formatter))))
    (save-restriction
      (widen)
      (cond
       ((or (null latex-formatter)
            (and (eq latex-formatter 'auto) (equal setting "none")))
        (user-error "LaTeX formatting is disabled"))
       ((or (eq latex-formatter 'lsp)
            (and (eq latex-formatter 'auto) setting
                 (not (equal setting "texlab"))))
        (unless managed (user-error "No active LaTeX language server"))
        ;; TexLab silently returns no edits for a missing executable.
        (when (and (eq latex-formatter 'auto)
                   (member setting '("tex-fmt" "latexindent"))
                   (not (file-remote-p default-directory))
                   (not (executable-find setting)))
          (user-error "Install %s or set latex-formatter to lsp for remote use"
                      setting))
        (lsp-format-buffer))
       (t (spacemacs//latex-format-external
           (spacemacs//latex-format-program)))))))

(provide 'spacemacs-latex-format)
;;; spacemacs-latex-format.el ends here
