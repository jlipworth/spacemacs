;;; spacemacs-latex-review.el --- Browse a LaTeX document -*- lexical-binding: t; -*-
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

;; RefTeX owns the outline and document index.  TexLab, when connected,
;; supplies reference diagnostics without any additional server requests.

;;; Code:

(require 'reftex)
(require 'subr-x)
(require 'xref)

(declare-function lsp-diagnostics "ext:lsp-mode")
(declare-function lsp-find-workspace "ext:lsp-mode")
(declare-function lsp-get "ext:lsp-protocol")
(declare-function lsp-show-xrefs "ext:lsp-mode")
(declare-function reftex-show-label-location "reftex-ref")

(defun spacemacs//latex-review-toc-buffer ()
  "Check the input file and return the existing RefTeX TOC buffer, if any."
  (unless buffer-file-name (user-error "Save the TeX file first"))
  ;; Even an initial RefTeX index scan can erase the shared TOC buffer.
  (let ((toc (get-buffer "*toc*")))
    (when (and toc (not (eq (buffer-local-value 'major-mode toc)
                            'reftex-toc-mode)))
      (user-error "Another buffer is using the name *toc*"))
    toc))

;;;###autoload
(defun spacemacs/latex-toggle-outline ()
  "Toggle the RefTeX outline beside the source.  With C-u, rescan it.
In the outline, TAB visits a section while keeping the outline open.
Use l for labels, c for context, F for file boundaries and q to quit."
  (interactive)
  (let* ((toc (spacemacs//latex-review-toc-buffer))
         (window (and toc (get-buffer-window toc))))
    (if (and window (not current-prefix-arg)
             (equal reftex-last-toc-master (reftex-TeX-master-file)))
        (quit-window nil window)
      ;; RefTeX reuses a visible TOC.  Otherwise it splits the source window
      ;; and can delete the other windows in a short frame.
      (let (side done)
        (unwind-protect
            (progn
              (unless window
                (setq side (display-buffer-in-side-window
                            (get-buffer-create "*toc*")
                            '((side . left) (slot . -1) (window-width . 0.35))))
                (unless side (user-error "No room for the outline")))
              (reftex-toc)
              (setq done t))
          (unless done
            (when (window-live-p side) (quit-window nil side))
            (when (and (not toc) (get-buffer "*toc*")) (kill-buffer "*toc*"))))))))

(defconst spacemacs--latex-reference-diagnostics
  '((9 . "Unused label") (10 . "Undefined label") (11 . "Undefined citation")
    (12 . "Unused bibliography entry") (13 . "Duplicate bibliography key")
    (14 . "Duplicate label"))
  "TexLab diagnostic codes.  Codes 10 and 11 share a server message.")

(defun spacemacs//latex-reference-xrefs (diagnostics)
  "Select reference DIAGNOSTICS for TeX and bibliography files in this document."
  (let (files items)
    (dolist (entry (symbol-value reftex-docstruct-symbol))
      (when (memq (car entry) '(bof bib))
        (dolist (file (cdr entry)) (push file files))))
    (dolist (file (delete-dups (nreverse files)))
      (let ((key (if (eq system-type 'windows-nt) (downcase file) file)))
        (dolist (diag (gethash key diagnostics))
          (when-let* (((equal (lsp-get diag :source) "texlab"))
                      (kind (alist-get (lsp-get diag :code)
                                       spacemacs--latex-reference-diagnostics))
                      (start (lsp-get (lsp-get diag :range) :start)))
            (push (xref-make kind (xref-make-file-location
                                   file (1+ (lsp-get start :line))
                                   (lsp-get start :character)))
                  items)))))
    (nreverse items)))

(defun spacemacs//latex-visit-label (entry &optional occurrence)
  "Visit RefTeX ENTRY, resolving OCCURRENCE only in the selected file."
  (if (not occurrence)
      (progn
        (require 'reftex-ref)
        (reftex-show-label-location entry t nil 'stay t)
        (reftex-unhighlight 0))
    ;; RefTeX's normal jump searches relative to point.  Numbered matches
    ;; must start at the beginning, skipping commented-out definitions.
    ;; RefTeX's jump regexp covers custom label macros (group 3).  Its
    ;; indexing patterns also recognize Beamer's unbraced label= (group 1).
    (let ((regexp (concat (format reftex-find-label-regexp-format
                                  (regexp-quote (car entry)))
                          "\\|" (mapconcat #'identity reftex-label-regexps "\\|")))
          (target (find-file-noselect (nth 3 entry)))
          (case-fold-search nil) position)
      (with-current-buffer target
        (save-excursion
          (save-restriction
            (widen)
            (goto-char (point-min))
            (while (and (> occurrence 0) (re-search-forward regexp nil t))
              (let ((pos (or (match-beginning 3)
                             (and (equal (match-string-no-properties 1) (car entry))
                                  (match-beginning 1)))))
                (when (and pos (not (reftex-in-comment)))
                  (setq occurrence (1- occurrence) position pos)))))))
      (unless (zerop occurrence)
        (user-error "Cannot locate %s, rescan the RefTeX outline" (car entry)))
      (xref-push-marker-stack)
      (xref-pop-to-location
       (xref-make (car entry) (xref-make-buffer-location target position))))))

(defun spacemacs//latex-open-buffer-items (file)
  "Return source lines and locations for markup in the open buffer FILE."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let ((case-fold-search nil) (line 1) (last (point-min))
            (parsed (point-min)) state items)
        (while (re-search-forward
                (rx (or (seq "\\" (or "caption" "captionof" "frame" "frametitle"
                                      "todo" "missingfigure") word-end)
                        "\\begin{frame}"
                        (group word-start (or "TODO" "FIXME") word-end)))
                nil t)
          (let ((pos (match-beginning 0)) (note (match-beginning 1)))
            ;; Carry syntax state forward to skip comments and verbatim text
            ;; without asking syntax-ppss to find a restart point at each hit.
            (save-excursion
              (syntax-propertize pos)
              (setq state (parse-partial-sexp parsed pos nil nil state)
                    parsed pos))
            (when (and (not (nth 3 state)) (not (nth 5 state))
                       (if note (nth 4 state) (not (nth 4 state))))
              ;; Count each line once, even in a long deck with many frames.
              (setq line (+ line (count-lines last (line-beginning-position)))
                    last (line-beginning-position))
              (push (cons (format "%s:%d:%d  %s" file line (1+ (- pos last))
                                  (buffer-substring-no-properties
                                   pos (min (+ pos 96) (line-end-position))))
                          (xref-make-buffer-location (current-buffer) pos))
                    items))))
        items))))

;;;###autoload
(defun spacemacs/latex-jump-to-item ()
  "Jump to captions, Beamer frames and TODOs in open document buffers.
An existing RefTeX index also supplies labeled figures and tables in
closed chapters.  Only the selected destination is opened."
  (interactive)
  (unless buffer-file-name (user-error "Save the TeX file first"))
  (let ((open (make-hash-table :test 'equal)) items)
    (puthash buffer-file-name (current-buffer) open)
    (when (reftex-scanning-info-available-p)
      (dolist (entry (symbol-value reftex-docstruct-symbol))
        (cond
         ((eq (car entry) 'bof)
          (when-let* ((buffer (get-file-buffer (cadr entry))))
            (puthash (cadr entry) buffer open)))
         ((and (stringp (car entry)) (member (nth 1 entry) '("f" "t"))
               (not (nth 4 entry)) (not (gethash (nth 3 entry) open)))
          (push (cons (format "%s  %s  %s  %s" (file-relative-name (nth 3 entry))
                              (if (equal (nth 1 entry) "f") "Figure" "Table")
                              (car entry) (nth 2 entry))
                      entry)
                items)))))
    (maphash (lambda (file buffer)
               (let ((name (file-relative-name file)))
                 (with-current-buffer buffer
                   (setq items (nconc (spacemacs//latex-open-buffer-items name)
                                      items)))))
             open)
    (unless items (user-error "No items found in open files or the RefTeX index"))
    (setq items (nreverse items))
    (when-let* ((name (completing-read "Document item: " items nil t))
                (target (cdr (assoc name items))))
      (if (xref-buffer-location-p target)
          (progn (xref-push-marker-stack)
                 (xref-pop-to-location (xref-make name target)))
        (reftex-ensure-compiled-variables)
        (spacemacs//latex-visit-label target)))))

(defun spacemacs//latex-review-duplicate-labels ()
  "Offer duplicate labels from the current RefTeX index, grouped by file."
  ;; `reftex-find-duplicate-labels' forces a rescan and walks the whole
  ;; index once per label.  Only format candidates for actual duplicates.
  (let ((labels (make-hash-table :test 'equal)) choices)
    (dolist (entry (symbol-value reftex-docstruct-symbol))
      ;; RefTeX also indexes commented-out labels, flagged in field five.
      (when (and (stringp (car entry)) (not (nth 4 entry)))
        (push entry (gethash (car entry) labels))))
    (maphash
     (lambda (label entries)
       (when (cdr entries)
         (let ((files (make-hash-table :test 'equal)))
           (dolist (entry entries)
             (push entry (gethash (nth 3 entry) files)))
           (maphash
            (lambda (file matches)
              (let ((title (format "%s  %s" label (file-relative-name file))))
                (if (cdr matches)
                    (dotimes (i (length matches))
                      (push (list (format "%s  #%d" title (1+ i))
                                  (car matches) (1+ i)) choices))
                  (push (list title (car matches)) choices))))
            files))))
     labels)
    (if choices
        (when-let* ((name (completing-read "Duplicate label: " choices nil t))
                    (choice (assoc name choices)))
          (apply #'spacemacs//latex-visit-label (cdr choice)))
      (message "No duplicate labels in the RefTeX index"))))

;;;###autoload
(defun spacemacs/latex-review-references (&optional duplicates)
  "Browse cached TexLab label and citation diagnostics for this document.
With prefix DUPLICATES or without TexLab, visit duplicate labels from
RefTeX's index.  Use C-u with `spacemacs/latex-toggle-outline' to rescan."
  (interactive "P")
  (spacemacs//latex-review-toc-buffer)
  (if (and (not duplicates) (bound-and-true-p lsp-mode)
           (fboundp 'lsp-find-workspace)
           (or (lsp-find-workspace 'texlab2 buffer-file-name)
               (lsp-find-workspace 'texlab buffer-file-name)))
      (let* ((diagnostics (lsp-diagnostics t))
             (items (when (> (hash-table-count diagnostics) 0)
                      (reftex-access-scan-info)
                      (spacemacs//latex-reference-xrefs diagnostics))))
        (if items
            (lsp-show-xrefs items nil t)
          (message "No cached TexLab reference diagnostics for this document")))
    (reftex-access-scan-info)
    (spacemacs//latex-review-duplicate-labels)))

(provide 'spacemacs-latex-review)
;;; spacemacs-latex-review.el ends here
