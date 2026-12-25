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

;; Default to source markup.  The latexdiff-vc wrapper can run TeX to
;; regenerate a missing bibliography even without a PDF request.  Instead
;; read regular files from Git directly, bypassing checkouts and filters.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(declare-function spacemacs//latex-master-file "spacemacs-latex-project")

(defun spacemacs//latex-diff-files (&optional assets)
  "Read regular TeX sources and optionally ASSETS from git ls-tree -rz."
  (let ((case-fold-search t)
        (pattern (concat "\\`100[0-7]\\{3\\} blob \\([[:xdigit:]]+\\)\t\\([^\0]+\\."
                         "\\(?:tex\\|ltx\\|bbl"
                         (when assets "\\|sty\\|cls\\|clo\\|def\\|png\\|jpe?g\\|pdf")
                         "\\)\\)\\'"))
        files)
    (goto-char (point-min))
    (while (re-search-forward "\\([^\0]+\\)\0" nil t)
      (let ((record (decode-coding-string (match-string 1) 'utf-8-unix)))
        (when (string-match pattern record)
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

(defun spacemacs//latex-diff-attach-pdf (file)
  "Keep FILE in memory for explicit saving from this review buffer."
  (let ((bytes (with-temp-buffer
                 (set-buffer-multibyte nil)
                 (insert-file-contents-literally file)
                 (unless (looking-at "%PDF-") (error "Invalid review PDF"))
                 (buffer-string))))
    (use-local-map (copy-keymap (current-local-map)))
    (local-set-key
     "w" (lambda (target)
           (interactive (list (read-file-name "Save review PDF as: " nil nil nil "review.pdf")))
           (let ((coding-system-for-write 'no-conversion)
                 (write-region-annotate-functions nil))
             (write-region bytes nil target nil nil nil 'excl))))
    ;; In a modal editing state, w can be a word motion.
    (local-set-key (kbd "C-c C-w") (local-key-binding "w"))))

;;;###autoload
(defun spacemacs/latex-diff-revisions (old new &optional pdf)
  "Compare Git commits OLD and NEW in a read-only latexdiff buffer.
Use the current master path and committed .tex, .ltx and .bbl files
under its directory.  Only compare trusted projects: --flatten reads
files referenced by the document.  With prefix PDF and confirmation,
run pdfLaTeX once on the markup using NEW's local graphics and classes.
Use the save keys shown in the result header to keep the PDF.  Killing the
result buffer cancels the comparison or discards an unsaved PDF."
  (interactive (list (read-string "Older Git revision: " nil nil "HEAD^")
                     (read-string "Newer Git revision: " nil nil "HEAD")
                     current-prefix-arg))
  (let* ((master (spacemacs//latex-master-file))
         (source (file-name-directory master))
         (main (file-name-nondirectory master)))
    (when (file-remote-p master) (user-error "Choose a local LaTeX project"))
    (dolist (ref (list old new))
      (when (string-match-p "\\`-\\|[[:cntrl:]]\\|\\`\\'" ref)
        (user-error "Invalid Git revision %S" ref)))
    (when (and pdf (not (yes-or-no-p "Trust both revisions and run pdfLaTeX on their diff? ")))
      (user-error "PDF review cancelled"))
    (let* (;; Never search the manuscript's working directory for tools.
           (exec-path (cl-loop for dir in exec-path
                               when (and dir (file-name-absolute-p dir)) collect dir))
           (git (or (executable-find "git") (user-error "Git is required")))
           (diff (or (executable-find "latexdiff") (executable-find "latexdiff-so")
                     (user-error "Install latexdiff or use M-x ediff-revision")))
           (engine (and pdf (or (executable-find "pdflatex")
                                (user-error "PDF review requires pdfLaTeX"))))
           (stage (make-temp-file "latex-diff-" t))
           (result (generate-new-buffer (format "*LaTeX diff: %s*" main)))
           (work (generate-new-buffer " *latex-diff-work*" t))
           (log (generate-new-buffer " *latex-diff-log*" t))
           active timer created markup)
      (cl-labels
          ((cleanup ()
             (remove-hook 'kill-emacs-hook #'cleanup)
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
                         (progn
                           (insert failure "\n" warnings)
                           (when markup
                             (insert (with-current-buffer work (buffer-string)) "\n")))
                       (when pdf
                         (setq header-line-format
                               (concat header-line-format " — w or C-c C-w saves PDF")))
                       (unless (equal warnings "") (message "latexdiff: %s" warnings)))
                     (when (or markup (not failure))
                       (insert (decode-coding-string
                                (or markup (with-current-buffer work (buffer-string)))
                                'utf-8-unix)))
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
           (run (command next &optional input directory)
             (with-current-buffer work
               (erase-buffer)
               (let ((default-directory (file-name-as-directory (or directory stage)))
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
                    (let ((files (spacemacs//latex-diff-files (and pdf (equal side "new"))))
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
           (complete () (step created #'delete-file #'finish))
           (render ()
             (let* ((directory (expand-file-name "new" stage))
                    (out (make-temp-file (expand-file-name "review-" directory) t))
                    (name (file-name-nondirectory out))
                    (coding-system-for-write 'no-conversion)
                    (write-region-annotate-functions nil)
                    (process-environment
                     (append '("openin_any=p" "openout_any=p" "TEXMFOUTPUT=." "TEXINPUTS")
                             (list (concat "TEXMFHOME=" out) (concat "TEXMFVAR=" out)
                                   (concat "TEXMFCONFIG=" out)) process-environment)))
               (setq markup (buffer-string))
               (write-region markup nil (expand-file-name "review.tex" out) nil 'silent nil 'excl)
               (run (list engine "-no-shell-escape" "-no-parse-first-line" "-no-mktex=tex"
                          "-no-mktex=tfm" "-no-mktex=pk" "-halt-on-error"
                          "-interaction=nonstopmode" "-file-line-error"
                          (concat "-output-directory=" name) (concat name "/review.tex"))
                    (lambda ()
                      (with-current-buffer result
                        (spacemacs//latex-diff-attach-pdf (expand-file-name "review.pdf" out)))
                      (complete))
                    nil directory)))
           (compare ()
             (run (append (list diff "--flatten" "--encoding=utf8")
                          (when pdf '("--type=CFONT"))
                          (list (concat "--label=" old) (concat "--label=" new) "--"
                                (concat "old/" main) (concat "new/" main)))
                  (if pdf #'render #'complete))))
        (with-current-buffer work (set-buffer-multibyte nil))
        (with-current-buffer result
          (special-mode)
          (setq header-line-format "Comparing LaTeX revisions…")
          (add-hook 'kill-buffer-hook #'cleanup nil t)
          (add-hook 'kill-emacs-hook #'cleanup))
        (condition-case err
            (snapshot old "old" (lambda () (snapshot new "new" #'compare)))
          (error (finish (error-message-string err))))
        (display-buffer result)
        result))))

(provide 'spacemacs-latex-diff)
;;; spacemacs-latex-diff.el ends here
