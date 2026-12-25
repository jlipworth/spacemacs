;;; spacemacs-latex-diff.el --- Compare committed LaTeX manuscripts -*- lexical-binding: t; -*-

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
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Review source markup only.  The latexdiff-vc wrapper can run TeX to
;; regenerate a missing bibliography even without a PDF request.  Instead
;; read regular files from Git directly, bypassing checkouts and filters.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(declare-function spacemacs//latex-master-file "spacemacs-latex-project")

(defun spacemacs//latex-diff-files ()
  "Read the regular TeX source files in the current git ls-tree -rz buffer."
  (let ((case-fold-search t) files)
    (goto-char (point-min))
    (while (re-search-forward "\\([^\0]+\\)\0" nil t)
      (let ((record (decode-coding-string (match-string 1) 'utf-8-unix)))
        (when (string-match
               "\\`100[0-7]\\{3\\} blob \\([[:xdigit:]]+\\)\t\\([^\0]+\\.\\(?:tex\\|ltx\\|bbl\\)\\)\\'"
               record)
          (let ((name (match-string 2 record)))
            (when (string-match-p
                   "\\`[~/]\\|[[:cntrl:]:\\\\]\\|//\\|\\(?:\\`\\|/\\)\\.\\.?/" name)
              (error "Unsafe snapshot path %S" name))
            (push (cons (match-string 1 record) name) files)))))
    files))

(defun spacemacs//latex-diff-write (directory file)
  "Write the git cat-file --batch blob for FILE at point into DIRECTORY.
Return its path, leaving point at the next blob header."
  (unless (looking-at (concat (car file) " blob \\([0-9]+\\)\n"))
    (error "Unable to read Git object for %s" (cdr file)))
  (let* ((start (match-end 0))
         (end (+ start (string-to-number (match-string 1))))
         (coding-system-for-write 'no-conversion)
         (file-name-handler-alist nil)
         (write-region-annotate-functions nil)
         (path (expand-file-name (cdr file) directory)))
    (unless (string-prefix-p (file-name-as-directory directory) path)
      (error "Unsafe snapshot path %S" (cdr file)))
    (unless (eq (char-after end) ?\n)
      (error "Truncated Git object for %s" (cdr file)))
    (make-directory (file-name-directory path) t)
    (write-region start end path nil 'silent nil 'excl)
    (goto-char (1+ end))
    path))

;;;###autoload
(defun spacemacs/latex-diff-revisions (old new)
  "Compare Git commits OLD and NEW in a read-only latexdiff buffer.
Use the current master path and committed .tex, .ltx and .bbl files
under its directory.  Only compare trusted projects: --flatten reads
files referenced by the document.  This never compiles either version.
Killing the result buffer cancels the comparison."
  (interactive (list (read-string "Older Git revision: " nil nil "HEAD^")
                     (read-string "Newer Git revision: " nil nil "HEAD")))
  (let* ((master (spacemacs//latex-master-file))
         (source (file-name-directory master))
         (main (file-name-nondirectory master)))
    (when (file-remote-p master) (user-error "Choose a local LaTeX project"))
    (dolist (ref (list old new))
      (when (string-match-p "\\`-\\|[[:cntrl:]]\\|\\`\\'" ref)
        (user-error "Invalid Git revision %S" ref)))
    (let* (;; Never search the manuscript's working directory for tools.
           (exec-path (cl-loop for dir in exec-path
                               when (and dir (file-name-absolute-p dir)) collect dir))
           (git (or (executable-find "git") (user-error "Git is required")))
           (diff (or (executable-find "latexdiff") (executable-find "latexdiff-so")
                     (user-error "Install latexdiff or use M-x ediff-revision")))
           (stage (make-temp-file "latex-diff-" t))
           (result (generate-new-buffer (format "*LaTeX diff: %s*" main)))
           (work (generate-new-buffer " *latex-diff-work*" t))
           (log (generate-new-buffer " *latex-diff-log*" t))
           active timer created)
      (cl-labels
          ((cleanup ()
             (when timer (cancel-timer timer))
             (when (and active (process-live-p active))
               (set-process-sentinel active #'ignore)
               (delete-process active))
             (kill-buffer work)
             (kill-buffer log)
             (delete-directory stage t))
           (finish (&optional failure)
             (unwind-protect
                 (with-current-buffer result
                   (remove-hook 'kill-buffer-hook #'cleanup t)
                   (let ((inhibit-read-only t)
                         (warnings (with-current-buffer log (buffer-string))))
                     (setq header-line-format
                           (cond (failure "LaTeX comparison failed")
                                 ((not (equal warnings ""))
                                  "LaTeX comparison complete, see *Messages* for warnings")
                                 (t "LaTeX comparison complete")))
                     (if failure
                         (insert failure "\n" warnings)
                       (insert (with-current-buffer work
                                 (decode-coding-string (buffer-string) 'utf-8-unix)))
                       (unless (equal warnings "") (message "latexdiff: %s" warnings)))
                     (goto-char (point-min))
                     (set-buffer-modified-p nil)))
               (cleanup)))
           (resume (next)
             (condition-case err
                 (with-current-buffer work (funcall next))
               (error (finish (error-message-string err)))))
           (step (files action done)
             ;; Yield between batches, even for large source trees.
             (let ((deadline (+ (float-time) 0.005)))
               (while (and files (< (float-time) deadline))
                 (funcall action (pop files))))
             (if files
                 (setq timer (run-at-time 0.001 nil #'resume
                                          (lambda () (step files action done))))
               (funcall done)))
           (run (command next &optional input)
             (with-current-buffer work
               (erase-buffer)
               (let ((default-directory (file-name-as-directory stage))
                     (process-environment (cons "GIT_NO_LAZY_FETCH=1" process-environment)))
                 (setq active
                       (make-process
                        :name "latex-diff" :noquery t :connection-type 'pipe
                        :coding 'binary :buffer work :stderr log :command command
                        :sentinel
                        (lambda (process _)
                          (when (and (eq process active)
                                     (memq (process-status process) '(exit signal)))
                            (if (and (eq (process-status process) 'exit)
                                     (zerop (process-exit-status process)))
                                (resume next)
                              (finish (format "%s failed (%s)" (car command)
                                              (process-exit-status process)))))))))
               (when-let* ((stderr (get-buffer-process log)))
                 (set-process-sentinel stderr #'ignore))
               (when input
                 (process-send-string active input)
                 (process-send-eof active))))
           (snapshot (revision side next)
             (run (list git "-C" source "ls-tree" "-rz" "--" (concat revision "^{commit}"))
                  (lambda ()
                    (let ((files (spacemacs//latex-diff-files))
                          (directory (expand-file-name side stage)))
                      (unless (rassoc main files)
                        (error "%s is missing or not a regular source in %s" main revision))
                      (run (list git "-C" source "cat-file" "--batch")
                           (lambda ()
                             (goto-char (point-min))
                             (step files
                                   (lambda (file)
                                     (push (spacemacs//latex-diff-write directory file) created))
                                   next))
                           (concat (mapconcat #'car files "\n") "\n"))))))
           (compare ()
             (run (list diff "--flatten" "--encoding=utf8" (concat "--label=" old)
                        (concat "--label=" new) "--" (concat "old/" main)
                        (concat "new/" main))
                  (lambda () (step created #'delete-file #'finish)))))
        (with-current-buffer work (set-buffer-multibyte nil))
        (with-current-buffer result
          (special-mode)
          (setq header-line-format "Comparing LaTeX revisions…")
          (add-hook 'kill-buffer-hook #'cleanup nil t))
        (condition-case err
            (snapshot old "old" (lambda () (snapshot new "new" #'compare)))
          (error (finish (error-message-string err))))
        (display-buffer result)
        result))))

(provide 'spacemacs-latex-diff)
;;; spacemacs-latex-diff.el ends here
