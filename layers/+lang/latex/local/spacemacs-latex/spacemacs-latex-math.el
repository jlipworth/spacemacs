;;; spacemacs-latex-math.el --- Searchable math symbols  -*- lexical-binding: t; -*-

;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
;; This file is part of Spacemacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;;; Commentary:

;; Build the completion table only when requested.  Use AUCTeX for insertion
;; so electric delimiters and macro arguments follow the user's settings.

;;; Code:

(require 'cl-lib)
(require 'latex)

(declare-function cdlatex-tab "ext:cdlatex" ())

;;;###autoload
(defun spacemacs/latex-math-tab ()
  "Expand a CDLaTeX abbreviation or advance to its next field.
Handle edge-of-buffer navigation errors in CDLaTeX 4.18e.  Leave
ordinary TAB and any other uses of CDLaTeX alone."
  (interactive)
  (let ((start (point))
        (tick (buffer-chars-modified-tick)))
    (condition-case err
        (cdlatex-tab)
      ((beginning-of-buffer args-out-of-range search-failed)
       (cond
        ((/= tick (buffer-chars-modified-tick)) (signal (car err) (cdr err)))
        ;; Lookbehind for a one-character subscript at a closing bracket.
        ((and (eq (car err) 'beginning-of-buffer) (bobp)
              (< (- start (point-min)) 3) (memq (char-after start) '(?\} ?\] ?\))))
         (goto-char (1+ start)))
        ;; Lookbehind for a double backslash at the first line ending.
        ((and (eq (car err) 'args-out-of-range) (eq (nth 1 err) (current-buffer))
              (equal (cddr err) (list (- (point) 2) (point)))
              (< (- (point) (point-min)) 2) (eolp)) nil)
        ((and (equal err '(search-failed "[^ ]"))
              (save-excursion (skip-chars-forward " ") (eobp)))
         (goto-char (point-max)))
        (t (signal (car err) (cdr err))))))))

(defvar math-symbol-list-basic)
(defvar math-symbol-list-packages)
(defvar spacemacs--latex-math-symbol-cache nil)

(defun spacemacs//latex-math-symbols ()
  "Return unique LaTeX macros with searchable glyphs and package hints."
  (unless (and spacemacs--latex-math-symbol-cache
               (eq (car spacemacs--latex-math-symbol-cache) LaTeX-math-list))
    (let ((seen (make-hash-table :test #'equal)) choices)
      (cl-labels
          ((add (name code label)
             (unless (gethash name seen)
               (puthash name t seen)
               (push (cons (format "\\%-20s %s  %s" name
                                   (if (characterp code) (char-to-string code) " ")
                                   (or label ""))
                           name)
                     choices)))
           (add-auctex (entry)
             (when (stringp (nth 1 entry))
               (add (nth 1 entry) (nth 3 entry)
                    (mapconcat #'identity (ensure-list (nth 2 entry)) " ")))))
        (mapc #'add-auctex LaTeX-math-list)
        (when (require 'math-symbol-lists nil t)
          (dolist (entry math-symbol-list-basic)
            (add (substring (nth 1 entry) 1) (nth 2 entry) (car entry)))
          (dolist (entry math-symbol-list-packages)
            ;; Conflicting Unicode mappings can display the wrong glyph.
            (unless (nth 5 entry)
              (add (substring (nth 2 entry) 1) (nth 3 entry) (car entry)))))
        (mapc #'add-auctex LaTeX-math-default))
      (setq spacemacs--latex-math-symbol-cache
            (cons LaTeX-math-list (nreverse choices)))))
  (cdr spacemacs--latex-math-symbol-cache))

;;;###autoload
(defun spacemacs/latex-insert-symbol (&optional delimiters)
  "Insert a LaTeX math macro selected by name, glyph or package.
With prefix argument DELIMITERS, surround it with math delimiters."
  (interactive "*P")
  (let* ((choices (spacemacs//latex-math-symbols))
         (completion-styles (append completion-styles '(substring)))
         (choice (completing-read "Math symbol: " choices nil t))
         (name (cdr (assoc choice choices))))
    (unless name (user-error "No math symbol selected"))
    (LaTeX-math-insert name delimiters)))

(provide 'spacemacs-latex-math)
;;; spacemacs-latex-math.el ends here
