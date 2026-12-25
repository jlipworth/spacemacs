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

(defun spacemacs//latex-review-duplicate-labels ()
  "Offer duplicate labels from the current RefTeX index, grouped by file."
  ;; `reftex-find-duplicate-labels' forces a rescan and walks the whole
  ;; index once per label.  Only format candidates for actual duplicates.
  (let ((labels (make-hash-table :test 'equal))
        (choices (make-hash-table :test 'equal)))
    (dolist (entry (symbol-value reftex-docstruct-symbol))
      ;; RefTeX also indexes commented-out labels, flagged in field five.
      (when (and (stringp (car entry)) (not (nth 4 entry)))
        (push entry (gethash (car entry) labels))))
    (maphash
     (lambda (label entries)
       (when (cdr entries)
         (dolist (entry entries)
           (puthash (format "%s  %s" label (file-relative-name (nth 3 entry)))
                    entry choices))))
     labels)
    (if (> (hash-table-count choices) 0)
        (let ((name (completing-read "Duplicate label: " choices nil t)))
          (require 'reftex-ref)
          (reftex-show-label-location (gethash name choices) t nil 'stay t)
          (reftex-unhighlight 0))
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
