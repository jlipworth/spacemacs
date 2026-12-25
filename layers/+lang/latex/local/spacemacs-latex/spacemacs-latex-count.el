;;; spacemacs-latex-count.el --- Asynchronous LaTeX word counts  -*- lexical-binding: t; -*-

;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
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
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Run TeXcount only on demand.  Keep its category and section breakdowns
;; intact, highlighting prose separately from headings, captions and math.

;;; Code:

(require 'subr-x)

(declare-function spacemacs//latex-master-file "spacemacs-latex-project" (&optional unresolved))

(defvar-local spacemacs--latex-count-process nil
  "TeXcount job owning this results buffer.")

(defun spacemacs//latex-count-snapshot (file scope master)
  "Write a private TeXcount input FILE for SCOPE or a literal MASTER.
Sending a large region down a pipe can block Emacs until TeXcount reads it.
Write directly from the buffer to avoid copying the text into a Lisp string."
  (let ((coding-system-for-write (if master 'no-conversion 'utf-8-unix))
        (write-region-annotate-functions nil)
        (write-region-post-annotation-function nil)
        (buffer-file-format nil))
    (cond
     (master (with-temp-buffer
               (set-buffer-multibyte nil)
               (insert-file-contents-literally master)
               (write-region nil nil file nil 'silent)))
     ((eq scope 'region)
      (write-region (region-beginning) (region-end) file nil 'silent))
     (t (save-restriction
          (widen)
          (write-region nil nil file nil 'silent))))))

(defun spacemacs//latex-count-check (process deadline)
  "Stop runaway TeXcount PROCESS at DEADLINE or excessive memory use.
Circular includes can consume hundreds of MiB per second.  Use the
resident set size in KiB when this platform reports it."
  (when (process-live-p process)
    (let* ((rss (ignore-errors (alist-get 'rss (process-attributes (process-id process)))))
           (reason (cond ((> (float-time) deadline) "timed out")
                         ((and rss (> rss (* 512 1024))) "exceeded 512 MiB"))))
      (when reason
        (process-put process 'aborted reason)
        (delete-process process)))))

(defun spacemacs//latex-count-cancel ()
  "Detach and stop only the job owned by this results buffer."
  (when spacemacs--latex-count-process
    (let ((old spacemacs--latex-count-process))
      (setq spacemacs--latex-count-process nil)
      (delete-process old))))

(defun spacemacs//latex-count-buffer (source scope)
  "Prepare the TeXcount results buffer for SOURCE and SCOPE."
  (let ((directory default-directory))
    (with-current-buffer (get-buffer-create (format "*TeXcount: %s*" source))
      (spacemacs//latex-count-cancel)
      (special-mode)
      (buffer-disable-undo)
      (add-hook 'kill-buffer-hook #'spacemacs//latex-count-cancel nil t)
      (add-hook 'change-major-mode-hook #'spacemacs//latex-count-cancel nil t)
      (setq default-directory directory)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (capitalize (symbol-name scope))
                (if (memq scope '(manuscript sections))
                    " (saved files only, unsaved edits excluded)"
                  " (current text)") "\n\n"))
      (current-buffer))))

(defun spacemacs//latex-count-result (process)
  "Summarize PROCESS output in its results buffer."
  (goto-char (point-min))
  (cond
   ((process-get process 'aborted)
    (format "TeXcount %s (check for circular includes)" (process-get process 'aborted)))
   ((not (and (eq (process-status process) 'exit)
              (zerop (process-exit-status process))))
    (format "TeXcount failed (%s %d)" (process-status process)
            (process-exit-status process)))
   ;; Missing inputs can produce partial totals with a zero exit status.
   ((re-search-forward "^\\(?:!!!\\|ERROR:\\|(errors:[1-9]\\)" nil t)
    "Incomplete count (see TeXcount diagnostics)")
   ((re-search-forward "^Words in text: +\\([0-9]+\\)" nil t)
    (let ((words (match-string 1)))
      (format "%s word%s in text" words (if (equal words "1") "" "s"))))
   (t "No word count in TeXcount output")))

(defun spacemacs//latex-count-finish (process _event)
  "Report a finished TeXcount PROCESS unless it was superseded."
  (unless (process-live-p process)
    (when-let ((timer (process-get process 'timeout)))
      (cancel-timer timer))
    (when-let ((cleanup (process-get process 'cleanup)))
      (remove-hook 'kill-emacs-hook cleanup)
      (funcall cleanup))
    (when (buffer-live-p (process-buffer process))
      (with-current-buffer (process-buffer process)
        (when (eq process spacemacs--latex-count-process)
          (setq spacemacs--latex-count-process nil)
          (let ((inhibit-read-only t)
                (summary (spacemacs//latex-count-result process)))
            (goto-char (point-min))
            (insert (propertize summary 'face 'bold) "\n")
            (goto-char (point-min))
            (message "TeXcount (%s): %s" (process-get process 'scope) summary)))))))

;;;###autoload
(defun spacemacs/latex-count-words (&optional scope)
  "Count prose in the saved manuscript rooted at the AUCTeX master.
With a prefix, prompt for SCOPE.  `manuscript' includes saved input files
and `sections' also breaks down the count by section.  `file' counts the
current buffer including edits and `region' counts its selection, both
via temporary copies without following includes.  No source files are
saved.  Return the process.
Repeat to replace a pending count or kill its results buffer to stop it."
  (interactive
   (list (when current-prefix-arg
           (intern (completing-read "Count words in: "
                                    '("manuscript" "sections" "file" "region")
                                    nil t nil nil "manuscript")))))
  (setq scope (or scope 'manuscript))
  (let* ((args (pcase scope
                 ('manuscript '("-inc" "-total"))
                 ('sections '("-merge" "-sub=section"))
                 ((or 'file 'region) '("-utf8" "-noinc" "-total"))
                 (_ (user-error "Unknown TeXcount scope: %s" scope))))
         (master (and (memq scope '(manuscript sections))
                      (spacemacs//latex-master-file)))
         (default-directory (if master (file-name-directory master)
                              default-directory))
         (texcount (or (executable-find "texcount")
                       (user-error "Install TeXcount to count LaTeX words"))))
    (when (file-remote-p default-directory)
      (user-error "TeXcount requires a local working directory"))
    (when (and master (not (and (file-regular-p master) (file-readable-p master))))
      (user-error "Cannot read TeX master: %s" master))
    (when (and (eq scope 'region) (not (use-region-p)))
      (user-error "Select a region to count"))
    ;; TeXcount expands wildcards even in literal argv entries.
    (let* ((source (or master buffer-file-name (buffer-name)))
           (name (and master (file-name-nondirectory master)))
           (input (and name (not (string-match-p "[][?*{}\"\\\\]" name))
                       (concat "./" name)))
           (snapshot (unless input (make-temp-file "spacemacs-texcount-" nil ".tex")))
           output process)
      (unwind-protect
          (progn
            (when snapshot
              (spacemacs//latex-count-snapshot snapshot scope master))
            (setq output (spacemacs//latex-count-buffer source scope)
                  process (make-process
                           :name "TeXcount" :buffer output :noquery t
                           :connection-type 'pipe :coding 'utf-8-unix
                           :command `(,texcount "-nc" ,@args ,(or input snapshot))
                           :sentinel #'spacemacs//latex-count-finish))
            (with-current-buffer output
              (setq spacemacs--latex-count-process process)))
        (when (and snapshot (not process))
          (delete-file snapshot)))
      (process-put process 'snapshot snapshot)
      ;; Process sentinels need not run when Emacs exits.
      (when snapshot
        (let ((cleanup (lambda () (ignore-errors (delete-file snapshot)))))
          (process-put process 'cleanup cleanup)
          (add-hook 'kill-emacs-hook cleanup)))
      (process-put process 'scope scope)
      (process-put process 'timeout
                   (run-at-time 1 1 #'spacemacs//latex-count-check
                                process (+ (float-time) 60)))
      (display-buffer output)
      process)))

(provide 'spacemacs-latex-count)
;;; spacemacs-latex-count.el ends here
