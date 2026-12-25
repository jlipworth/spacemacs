;;; spacemacs-latex-table.el --- Paste and edit simple LaTeX tables  -*- lexical-binding: t; -*-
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

;;; Commentary:

;; Convert plain tab-separated text without going through another markup
;; language.  Restrict structural edits to simple tables and keep column
;; specifications consistent with the cells.

;;; Code:

(defconst spacemacs//latex-table-escapes
  '(("#" . "\\#") ("$" . "\\$") ("%" . "\\%") ("&" . "\\&")
    ("_" . "\\_") ("{" . "\\{") ("}" . "\\}")
    ("\\" . "\\textbackslash{}") ("^" . "\\textasciicircum{}")
    ("~" . "\\textasciitilde{}")
    ;; A leading [ or * is consumed by the previous row's \\ command.
    ;; Any cell may become the first one when a column is deleted.
    ("[" . "{[}") ("*" . "{*}")))

(defconst spacemacs//latex-table-specials
  (regexp-opt (mapcar #'car spacemacs//latex-table-escapes)))

(defconst spacemacs//latex-table-tokens
  (regexp-opt (cons " & " (mapcar #'cdr spacemacs//latex-table-escapes))))

(defun spacemacs//latex-table-from-tsv (text raw)
  "Return a tabular environment for rectangular TEXT, escaping unless RAW."
  (let* ((data (replace-regexp-in-string "\\(?:\r\n\\|[\r\n]\\)\\'" "" text))
         (rows (split-string data "\r\n\\|[\r\n]"))
         (width (length (split-string (car rows) "\t"))))
    (when (equal data "") (user-error "No table data"))
    (when (string-match-p "[\0-\x08\x0b\x0c\x0e-\x1f]" data)
      (user-error "Unexpected control character in table"))
    (dolist (row rows)
      (unless (= width (length (split-string row "\t")))
        (user-error "Expected %d cells in every row" width)))
    (unless raw
      (setq data (replace-regexp-in-string
                  spacemacs//latex-table-specials
                  (lambda (s) (cdr (assoc s spacemacs//latex-table-escapes)))
                  data t t)))
    (concat "\\begin{tabular}{" (make-string width ?l) "}\n"
            (replace-regexp-in-string "\r\n\\|[\r\n]" " \\\\\n"
                                      (string-replace "\t" " & " data) t t)
            " \\\\\n\\end{tabular}")))

;;;###autoload
(defun spacemacs/latex-paste-table (&optional raw preview)
  "Convert the active region or paste tab-separated cells from the kill ring.
Each newline starts a row.  Tabs separate cells, including empty ones.
Escape TeX special characters by default.  One prefix treats the input
as RAW LaTeX.  Two prefixes PREVIEW the escaped table before insertion."
  (interactive (progn
                 (barf-if-buffer-read-only)
                 (if (equal current-prefix-arg '(16))
                     '(nil t)
                   (list current-prefix-arg))))
  (let* ((region (use-region-p))
         (text (if region
                   (buffer-substring-no-properties (region-beginning) (region-end))
                 (substring-no-properties (current-kill 0 t))))
         (table (spacemacs//latex-table-from-tsv text raw)))
    (when preview
      (save-window-excursion
        (with-output-to-temp-buffer "*LaTeX table preview*" (princ table))
        (unless (y-or-n-p "Insert this table? ") (user-error "Table unchanged"))))
    (atomic-change-group
      (when region (delete-region (region-beginning) (region-end)))
      (insert table)
      (when (and region (string-match-p "[\r\n]\\'" text)) (insert "\n")))))

(defun spacemacs//latex-table-edit-column (rows column spec delete)
  "Insert after COLUMN or DELETE it, updating both ROWS and SPEC.
ROWS contains (POSITION . CELLS) in reverse order.  SPEC is the start
of the tabular column specification."
  (dolist (row rows)
    (goto-char (car row))
    (dotimes (_ column) (search-forward " & " (line-end-position)))
    (let ((end (+ (point) (length (nth column (cdr row))))))
      (if delete
          (if (zerop column)
              (delete-region (point) (+ end 3))
            (delete-region (- (point) 3) end))
        (goto-char end)
        (insert " & "))))
  (goto-char (+ spec column))
  (if delete (delete-char 1) (forward-char 1) (insert "l")))

;;;###autoload
(defun spacemacs/latex-edit-table (action)
  "Apply ACTION at a cell in a plain table made by `spacemacs/latex-paste-table'.
Move between cells, change column alignment or insert and delete rows
and columns.  Movement stops at the first and last cells of the table.
Only rectangular tabular environments with l, c or r columns, one
row per line, literal text and space-delimited & separators are supported."
  (interactive
   (list (intern (completing-read "Table action: "
                                  '(insert-row-below insert-column-right
                                    delete-row delete-column next-cell previous-cell
                                    align-left align-center align-right)
                                  nil t))))
  (unless (memq action '(next-cell previous-cell)) (barf-if-buffer-read-only))
  (let ((line (line-beginning-position)) (pos (point))
        (case-fold-search nil)
        rows column spec width move)
    (save-excursion
      (unless (re-search-backward "^[ \t]*\\\\begin{tabular}{\\([lcr]+\\)}[ \t]*$" nil t)
        (user-error "No simple tabular environment found"))
      (setq spec (match-beginning 1)
            width (- (match-end 1) spec))
      (forward-line)
      ;; Validate the entire table before changing any part of it.
      (while (looking-at "\\(.*\\) \\\\\\\\[ \t]*$")
        (let* ((body (match-string-no-properties 1))
               (cells (split-string body " & ")))
          (unless (and (= (length cells) width)
                       (not (string-match-p
                             spacemacs//latex-table-specials
                             (replace-regexp-in-string
                              spacemacs//latex-table-tokens "" body t t))))
            (user-error "Unsupported cells or inconsistent column count"))
          (when (= (point) line)
            (setq column (1- (length (split-string
                                      (buffer-substring-no-properties line pos)
                                      " & ")))))
          (push (cons (point) cells) rows))
        (forward-line))
      (unless (and column (looking-at-p "[ \t]*\\\\end{tabular}[ \t]*$"))
        (user-error "Place point on a simple tabular row"))
      (goto-char line)
      (atomic-change-group
        (pcase action
          ((or 'next-cell 'previous-cell)
           (let* ((step (if (eq action 'next-cell) 1 -1))
                  (target (+ column step)))
             (unless (< -1 target width)
               (forward-line step)
               (unless (assq (point) rows) (user-error "End of table"))
               (setq target (mod target width)))
             (dotimes (_ target) (search-forward " & " (line-end-position)))
             (setq move (point))))
          ((or 'align-left 'align-center 'align-right)
           (goto-char (+ spec column))
           (let ((align (pcase action ('align-left ?l) ('align-center ?c) (_ ?r))))
             (unless (eq (char-after) align)
               (delete-char 1)
               (insert-char align))))
          ('insert-row-below
           (end-of-line)
           (insert "\n" (mapconcat #'identity (make-list width "") " & ") " \\\\"))
          ('delete-row
           (unless (cdr rows) (user-error "Cannot delete the only row"))
           (delete-region line (line-beginning-position 2)))
          ((or 'insert-column-right 'delete-column)
           (when (and (eq action 'delete-column) (= width 1))
             (user-error "Cannot delete the only column"))
           (spacemacs//latex-table-edit-column rows column spec (eq action 'delete-column)))
          (_ (user-error "Unknown table action")))))
    (when move (goto-char move))))

(provide 'spacemacs-latex-table)
;;; spacemacs-latex-table.el ends here
