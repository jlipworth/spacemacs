;;; spacemacs-latex-submit.el --- Stage local LaTeX inputs  -*- lexical-binding: t; -*-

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

;; Review files recorded by TeX's -recorder option.  A recorder file is
;; untrusted input, not a list of files to copy blindly.  Never expand a
;; recorded file name until it has been reduced to a safe relative name.

;;; Code:

(require 'seq)
(require 'subr-x)

(defvar TeX-output-dir)
(declare-function spacemacs//latex-master-file "spacemacs-latex-project")

(defun spacemacs//latex-submit-relative (root name)
  "Return a conservative relative path for NAME within ROOT, or nil."
  (let ((relative (string-remove-prefix "./" (string-remove-prefix root name)))
        (case-fold-search t))
    (and (string-match-p "\\`[[:alnum:]_+(),@-][[:alnum:]_+(),@./ -]*\\'" relative)
         (not (string-match-p "/[./ ]\\|/\\'\\|[ .]/" relative))
         (not (string-match-p
               (rx (or string-start (any "/_. -"))
                   (or "private" "id_rsa" "id_ed25519"
                       (seq (or "secret" "credential" "password" "token" "api_key")
                            (? "s")))
                   (or (any "/_. -") string-end))
               relative))
         relative)))

(defun spacemacs//latex-submit-regular-p (root relative)
  "Check RELATIVE and its ancestors below ROOT without following links."
  (let ((path root))
    (catch 'link
      (dolist (part (split-string relative "/"))
        (setq path (file-name-concat path part))
        (when (file-symlink-p path) (throw 'link nil)))
      (and (file-regular-p path) (file-readable-p path)
           (eq 1 (file-attribute-link-number (file-attributes path)))))))

(defun spacemacs//latex-submit-manifest (master)
  "Collect reviewed source and destination name pairs relative to MASTER.
Use only the last build's local recorder and bibliography metadata."
  (when (file-remote-p master) (user-error "Choose a local LaTeX project"))
  (let* ((root (file-name-directory master))
         (main (file-name-nondirectory master))
         (stem (file-name-base main))
         (out (if (bound-and-true-p TeX-output-dir)
                  (file-name-concat TeX-output-dir stem)
                stem))
         (base (or (spacemacs//latex-submit-relative root out)
                   (user-error "Choose a build directory inside the project")))
         (bbl (concat base ".bbl"))
         (excluded (make-hash-table :test #'equal))
         (case-fold-search nil)
         (format-alist nil)
         (coding-system-for-read 'utf-8)
         inputs files)
    (when (file-symlink-p (directory-file-name root))
      (user-error "Use the real project directory to stage a submission"))
    (puthash (concat base ".pdf") t excluded)
    (puthash (concat stem ".pdf") t excluded)
    (dolist (ext '("fls" "aux" "bcf"))
      (let ((name (concat base "." ext)))
        (if (not (spacemacs//latex-submit-regular-p root name))
            (when (equal ext "fls")
              (user-error "Missing or unsafe %s.  Compile with -recorder first" name))
          (with-temp-buffer
            (insert-file-contents (concat root name))
            (pcase ext
              ("fls"
               (while (re-search-forward "^\\(INPUT\\|OUTPUT\\|PWD\\) \\(.+\\)$" nil t)
                 (let ((kind (match-string 1)) (path (match-string 2)))
                   (pcase kind
                     ("INPUT" (push path inputs))
                     ("OUTPUT" (puthash (spacemacs//latex-submit-relative root path)
                                        t excluded))
                     ("PWD" (unless (or (equal path (directory-file-name root))
                                        (equal path (directory-file-name (file-truename root))))
                              (user-error "Recorder belongs to another directory.  Rebuild")))))))
              ;; BibTeX and Biber read their own inputs outside TeX.
              ("aux"
               (while (re-search-forward "^\\\\bib\\(data\\|style\\){\\([^}\n]+\\)}" nil t)
                 (let ((suffix (if (equal (match-string 1) "data") ".bib" ".bst")))
                   (dolist (db (split-string (match-string 2) "," t "[ \t]+"))
                     (push (if (string-suffix-p suffix db) db (concat db suffix)) inputs)))))
              ("bcf"
               (while (re-search-forward
                       "<bcf:datasource[^<>\n]*>\\([^<\n]+\\.bib\\)</bcf:datasource>" nil t)
                 (push (match-string 1) inputs))))))))
    ;; TeX can record hundreds of repeated lookups.  Deduplicate before
    ;; checking the filesystem, and filter external paths before any I/O.
    (dolist (path (delete-dups inputs))
      (when-let ((rel (spacemacs//latex-submit-relative root path)))
        (when (and (or (equal rel bbl)
                       (member (downcase (or (file-name-extension rel) ""))
                               '("tex" "sty" "cls" "clo" "def" "bib" "bst" "bbx"
                                 "cbx" "lbx" "png" "jpg" "jpeg" "eps" "pdf")))
                   (not (gethash rel excluded))
                   (spacemacs//latex-submit-regular-p root rel))
          (push (cons rel (if (equal rel bbl) (concat stem ".bbl") rel)) files))))
    (unless (assoc main files)
      (user-error "No safe master input in %s.fls.  Check the master and rebuild" base))
    (sort (delete-dups files) (lambda (a b) (string< (car a) (car b))))))

;;;###autoload
(defun spacemacs/latex-stage-submission (&optional compiled-bib)
  "Review recorded local inputs and copy saved files to a fresh directory.
With prefix COMPILED-BIB, require the master's compiled bibliography
and omit .bib databases from the copy.
Compile with -recorder first.  Check the list for missing dependencies
and sensitive content before confirming.  Nothing is built or uploaded."
  (interactive "P")
  (let* ((master (spacemacs//latex-master-file))
         (root (file-name-directory master))
         (manifest (spacemacs//latex-submit-manifest master))
         (database-p (lambda (pair) (string-suffix-p ".bib" (car pair) t)))
         (files (if compiled-bib
                    (progn
                      (unless (rassoc (concat (file-name-base master) ".bbl") manifest)
                        (user-error "No compiled bibliography recorded.  Build the paper first"))
                      (seq-remove database-p manifest))
                  manifest))
         (parent (read-directory-name "Stage in a new subdirectory of: " root nil t)))
    (when (file-remote-p parent) (user-error "Choose a local destination"))
    (when (save-window-excursion
            (with-temp-buffer
              (rename-buffer "*LaTeX submission*" t)
              (insert "Recorded inputs from " root "\n\n"
                      "Only saved local files are copied.  Check for omissions\n"
                      "and private content.  Linked and unsupported files are skipped.\n\n")
              (cond
               (compiled-bib
                (insert "Using the compiled bibliography.  No .bib databases will be copied.\n\n"))
               ((seq-some database-p files)
                (insert "This includes entire .bib databases, even uncited entries and notes.\n"
                        "Cancel and use a prefix to stage only the compiled bibliography.\n\n")))
              (pcase-dolist (`(,from . ,to) files)
                (insert from (if (equal from to) "" (concat " -> " to)) "\n"))
              (goto-char (point-min))
              (special-mode)
              (and (temp-buffer-window-show (current-buffer))
                   (yes-or-no-p (format "Copy these %d files into a new folder under %s? "
                                        (length files) parent)))))
      (when (file-symlink-p (directory-file-name root))
        (user-error "The project directory has changed"))
      (let ((dir (make-temp-file (expand-file-name "latex-submission-" parent) t)))
        (pcase-dolist (`(,from . ,to) files)
          (unless (spacemacs//latex-submit-regular-p root from)
            (user-error "Input %s changed.  Incomplete copy in %s" from dir))
          (let ((target (expand-file-name to dir)))
            (make-directory (file-name-directory target) t)
            (copy-file (concat root from) target)))
        (message "Staged %d files in %s" (length files) dir)
        dir))))

(provide 'spacemacs-latex-submit)
;;; spacemacs-latex-submit.el ends here
