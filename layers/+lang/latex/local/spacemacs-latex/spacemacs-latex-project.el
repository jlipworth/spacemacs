;;; spacemacs-latex-project.el --- Inspect and select a TeX master -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software: you can redistribute it and/or modify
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

;; Keep the master in AUCTeX.  Hints are read only on request or once
;; after local variables, never when typing or deciding what to build.

;;; Code:

(require 'tex)
(require 'subr-x)

(declare-function lsp-find-workspace "ext:lsp-mode")
(declare-function reftex-untie-multifile-symbols "reftex")
(declare-function spacemacs//latex-build-command "../../funcs" ())

(defvar-local spacemacs--latex-hinted-master nil
  "Last master selected from a header hint in this buffer.")

;;;###autoload
(defun spacemacs//latex-master-file (&optional unresolved)
  "Return the absolute AUCTeX master filename, including its extension.
If the master is not known, UNRESOLVED can be `choose' to prompt or
`report' to show AUCTeX's fallback in a read-only query.  Otherwise
stop before processing a shared chapter as a standalone document."
  (with-current-buffer (or (buffer-base-buffer) (current-buffer))
    (unless buffer-file-name
      (user-error "Save this TeX buffer before working with its project"))
    (when (or (eq TeX-master 'dwim)
              (and (memq TeX-master '(nil shared)) (not TeX-transient-master)))
      (pcase unresolved
        ('choose (call-interactively #'spacemacs/latex-select-master))
        ('report nil)
        (_ (user-error "Select a master first with M-x spacemacs/latex-select-master"))))
    ;; AUCTeX can normalize a self-reference to t.  Keep queries read-only.
    (let ((TeX-master TeX-master))
      (expand-file-name (TeX-master-file t)))))

(defun spacemacs//latex-snapshot (prefix &optional source)
  "Write a private .tex file with PREFIX and return its name for cleanup.
Copy the full buffer, the active region for SOURCE `region', or a literal
file for a filename.  Avoid a full-buffer string or a blocking process pipe."
  (let ((file (make-temp-file prefix nil ".tex"))
        (coding-system-for-write (if (stringp source) 'no-conversion 'utf-8-unix))
        (write-region-annotate-functions nil)
        (write-region-post-annotation-function nil)
        (buffer-file-format nil))
    (condition-case err
        (prog1 file
          (cond
           ((stringp source)
            (with-temp-buffer
              (set-buffer-multibyte nil)
              (insert-file-contents-literally source)
              (write-region nil nil file nil 'silent)))
           ((eq source 'region)
            (write-region (region-beginning) (region-end) file nil 'silent))
           (t (save-restriction (widen) (write-region nil nil file nil 'silent)))))
      ((error quit) (delete-file file) (signal (car err) (cdr err))))))

(defun spacemacs//latex-texlab-workspace ()
  "Return the current document's TexLab workspace without starting LSP."
  (and (bound-and-true-p lsp-mode) (fboundp 'lsp-find-workspace)
       (or (lsp-find-workspace 'texlab2 buffer-file-name)
           (lsp-find-workspace 'texlab buffer-file-name))))

(defun spacemacs//latex-project-hints ()
  "Return (ROOTS . PROGRAMS) from the first 4096 characters of the header."
  (save-match-data
    (save-excursion
      (save-restriction
        (widen)
        (goto-char (point-min))
        (let ((limit (min (point-max) (+ (point-min) 4096)))
              (case-fold-search t) roots programs)
          ;; A non-comment line ends the header, even in verbatim examples.
          (while (and (re-search-forward
                       (concat "^[ \t]*\\(?:%+[ \t]*!TeX[ \t]+"
                               "\\(root\\|\\(?:TS-\\)?program\\)[ \t]*="
                               "\\(.*\\)$\\|[^% \t\n]\\)")
                       limit t)
                       (match-beginning 1)
                       ;; A directive split by the size limit is incomplete.
                       (eolp))
            ;; Trimming with a trailing whitespace regexp can backtrack
            ;; quadratically on a long run of spaces inside a filename.
            (let* ((key (downcase (match-string-no-properties 1)))
                   (start (save-excursion
                            (goto-char (match-beginning 2))
                            (skip-chars-forward " \t")
                            (point)))
                   (end (save-excursion (skip-chars-backward " \t" start) (point)))
                   (value (buffer-substring-no-properties start end)))
              (if (equal key "root")
                  (push value roots)
                (push (downcase value) programs))))
          (cons (delete-dups (nreverse roots)) (delete-dups (nreverse programs))))))))

(defun spacemacs//latex-root-hint (roots)
  "Return the one usable relative TeX filename in ROOTS, or nil.
Reject ambiguous, remote, missing and option-like targets."
  (let ((root (car roots)))
    (and root (null (cdr roots))
         (not (file-remote-p default-directory))
         (string-match-p "\\`[[:alnum:]_.+ /-]+\\.tex\\'" root)
         (not (file-name-absolute-p root))
         (not (string-match-p "//" root))
         (not (string-prefix-p "-" root))
         (not (string-prefix-p "-" (file-name-nondirectory root)))
         (file-regular-p root) (file-readable-p root) root)))

(defun spacemacs//latex-set-master (value &optional from-hint)
  "Set the buffer's master to VALUE and record whether it came FROM-HINT."
  (unless (equal TeX-master value)
    ;; RefTeX ties the chapter to its old master until explicitly untied.
    ;; Leave it to rebuild the association on the next reference lookup.
    (when (and (bound-and-true-p reftex-docstruct-symbol)
               (fboundp 'reftex-untie-multifile-symbols))
      (reftex-untie-multifile-symbols)))
  (setq-local TeX-master value
              spacemacs--latex-hinted-master (and from-hint value)))

;;;###autoload
(defun spacemacs//latex-apply-project-hints ()
  "Honor explicit local TeX settings before considering header hints.
Only known engines are mapped.  Never execute a program from a comment."
  (when (and buffer-file-name (not (file-remote-p buffer-file-name)))
    (let* ((hints (spacemacs//latex-project-hints))
           (programs (cdr hints)))
      (when (and (car hints) (eq TeX-master t) (not (local-variable-p 'TeX-master)))
        ;; AUCTeX understands 'shared and asks without writing file variables.
        ;; An unreadable or conflicting root must not silently build the child.
        (spacemacs//latex-set-master (or (spacemacs//latex-root-hint (car hints)) 'shared) t))
      (when (and (eq TeX-engine 'default) (not (local-variable-p 'TeX-engine))
                 (null (cdr programs)))
        (when-let ((engine (cdr (assoc (car programs)
                                      '(("pdflatex" . default)
                                        ("xelatex" . xetex)
                                        ("lualatex" . luatex))))))
          (setq-local TeX-engine engine))))))

;;;###autoload
(defun spacemacs/latex-select-master (file)
  "Choose FILE as the master for this buffer without changing source text."
  (interactive
   (with-current-buffer (or (buffer-base-buffer) (current-buffer))
     (let* ((roots (car (spacemacs//latex-project-hints)))
            (prompt (cond ((cdr roots) "Conflicting root hints. Choose master: ")
                          ((eq TeX-master 'shared) "Shared chapter. Choose master: ")
                          (t "Master TeX file for this buffer: "))))
       (list (read-file-name prompt nil
                             (or (and (eq TeX-master t) (not (local-variable-p 'TeX-master))
                                      (spacemacs//latex-root-hint roots))
                                 (and (memq TeX-master '(nil shared dwim))
                                      (TeX-dwim-master))
                                 (spacemacs//latex-master-file 'report))
                             t)))))
  (unless (TeX-buffer-file-name)
    (user-error "Save this TeX buffer before selecting its master"))
  (unless (and (file-regular-p file) (file-readable-p file)
               (string-match-p "\\.tex\\'" file))
    (user-error "Choose a readable .tex file"))
  (with-current-buffer (or (buffer-base-buffer) (current-buffer))
    (spacemacs//latex-set-master
     (if (equal (expand-file-name file) buffer-file-name)
         t
       (file-relative-name file default-directory)))
    (message "LaTeX master: %s" (spacemacs//latex-master-file))))

;;;###autoload
(defun spacemacs/latex-project-info ()
  "Show the effective AUCTeX project without building or changing it."
  (interactive)
  (with-current-buffer (or (buffer-base-buffer) (current-buffer))
    (let* ((source (current-buffer))
           (master (spacemacs//latex-master-file 'report))
           (hints (spacemacs//latex-project-hints))
           (roots (car hints))
           (programs (cdr hints))
           (root-status (cond ((cdr roots) " (conflicting)")
                              ((and roots (not (spacemacs//latex-root-hint roots)))
                               " (missing or unsupported)")))
           (origin (cond ((and (memq TeX-master '(nil shared)) TeX-transient-master)
                          "temporary AUCTeX master")
                         ((eq TeX-master 'shared) "shared chapter, choose a master")
                         ((memq TeX-master '(nil dwim)) "unresolved, choose a master")
                         ((and spacemacs--latex-hinted-master
                               (equal TeX-master spacemacs--latex-hinted-master)) "root hint")
                         ((member (cons 'TeX-master TeX-master) dir-local-variables-alist)
                          "directory local")
                         ((member (cons 'TeX-master TeX-master) file-local-variables-alist)
                          "file local")
                         ((local-variable-p 'TeX-master) "buffer local")
                         (t "AUCTeX default")))
           ;; Output and viewer queries can normalize a self-referencing master.
           (TeX-master TeX-master)
           (engine TeX-engine)
           (viewer (seq-some (lambda (rule)
                               (and (TeX-view-match-predicate (car rule)) (cadr rule)))
                             TeX-view-program-selection))
           (command (or (and (fboundp 'spacemacs//latex-build-command)
                             (ignore-errors (spacemacs//latex-build-command)))
                        (bound-and-true-p latex-build-command)
                        TeX-command-default))
           ;; Expanding a command can create directories or run custom callbacks.
           (template (cadr (assoc command TeX-command-list)))
           (pdf (expand-file-name (TeX-master-file "pdf")))
           (base (file-name-sans-extension pdf))
           (log (concat base ".log"))
           (sync (concat base ".synctex"))
           (local (not (or (file-remote-p master) (file-remote-p pdf))))
           (readable (and local (file-regular-p master) (file-readable-p master)))
           (texlab (spacemacs//latex-texlab-workspace)))
      (with-help-window "*LaTeX project*"
        (princ (format "Source       %s\nMaster       %s (%s)%s\nEngine       %s\n"
                       (buffer-file-name source) master origin
                       (if (and local (not readable)) " [missing or unreadable]" "") engine))
        (when roots
          (princ (format "Root hints   %s%s\n" (string-join roots ", ") (or root-status ""))))
        (when programs
          (princ (format "Engine hints %s%s\n" (string-join programs ", ")
                         (if (cdr programs) " (conflicting)" ""))))
        (princ (format "Build        %s\nTemplate     %s\n"
                       command (or template "Unknown command")))
        (princ (format "Output dir   %s\nPDF          %s\nLog          %s\n"
                       (file-name-directory pdf) pdf log))
        (princ (format "SyncTeX      %s\nViewer       %s\nTexLab       %s\n"
                       (cond ((not local) "Remote, not checked")
                             ((file-exists-p (concat sync ".gz")) (concat sync ".gz"))
                             ((file-exists-p sync) sync)
                             (t "No SyncTeX file found"))
                       (or viewer "No matching viewer")
                       (if texlab "Connected" "Not connected")))
        (princ "\nTools on Emacs's PATH\n")
        (dolist (tool '("latexmk" "pdflatex" "xelatex" "lualatex" "texlab" "texcount"
                        "latexindent" "tex-fmt" "chktex" "texdoc" "gs" "biber" "latexdiff"))
          (princ (format "  %-12s %s\n" tool (or (executable-find tool) "Missing"))))
        (princ "\n")
        (with-current-buffer standard-output
          (when readable
            (insert-text-button "Visit master" 'action (lambda (_) (find-file master)))
            (insert "   "))
          (insert-text-button "Choose master" 'action
                              (lambda (_)
                                (pop-to-buffer source)
                                (call-interactively #'spacemacs/latex-select-master)
                                (spacemacs/latex-project-info)))
          (when (and local (file-readable-p log))
            (insert "   ")
            (insert-text-button "Read log" 'action (lambda (_) (find-file-read-only log))))
          (when (and texlab (commandp 'lsp-latex-show-dependency-graph))
            (insert "   ")
            (insert-text-button "Dependency graph" 'action
                                (lambda (_)
                                  (pop-to-buffer source)
                                  (call-interactively 'lsp-latex-show-dependency-graph)))))))))

(provide 'spacemacs-latex-project)
;;; spacemacs-latex-project.el ends here
