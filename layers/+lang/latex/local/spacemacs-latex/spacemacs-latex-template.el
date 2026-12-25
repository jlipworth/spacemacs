;;; spacemacs-latex-template.el --- LaTeX starters  -*- lexical-binding: t; -*-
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

;; Insert plain-text document or chapter templates on demand.  This works
;; independently of YASnippet and the automatic templates layer.

;;; Code:

(defvar latex-user-templates nil
  "Additional LaTeX templates as a list of (NAME BEFORE [AFTER]).
All elements are literal strings.  Point lands between BEFORE and AFTER.
A user template takes precedence over a built-in template of the same name.")

(defconst spacemacs//latex-templates
  `(("article"
     ,(concat "\\documentclass{article}\n\n\\title{Title}\n\\author{Author}\n\n"
              "\\begin{document}\n\\maketitle\n\n")
     "\n\\end{document}\n")
    ("letter"
     ,(concat "\\documentclass{letter}\n\n\\signature{Your name}\n\n"
              "\\begin{document}\n\\begin{letter}{Recipient}\n"
              "\\opening{Dear Recipient,}\n\n")
     "\n\n\\closing{Sincerely,}\n\\end{letter}\n\\end{document}\n")
    ("beamer"
     ,(concat "\\documentclass{beamer}\n\n\\title{Title}\n\\author{Author}\n\n"
              "\\begin{document}\n\\frame{\\titlepage}\n\n"
              "\\begin{frame}{Frame title}\n")
     "\n\\end{frame}\n\\end{document}\n")
    ("chapter" "\\chapter{Chapter title}\n\n" "\n"))
  "Built-in LaTeX templates in the format of `latex-user-templates'.")

;;;###autoload
(defun spacemacs/latex-insert-template (&optional name)
  "Insert LaTeX template NAME at point and leave point in its body.
Prompt for NAME if omitted.  See `latex-user-templates' to add templates."
  (interactive "*")
  (let* ((templates (append latex-user-templates spacemacs//latex-templates))
         (name (or name
                   (completing-read "LaTeX template: "
                                    (delete-dups (mapcar #'car templates))
                                    nil t nil nil "article")))
         (entry (assoc name templates)))
    (unless (and (memq (proper-list-p entry) '(2 3))
                 (stringp (nth 1 entry))
                 (or (null (cddr entry)) (stringp (nth 2 entry))))
      (user-error "Missing or invalid LaTeX template %S" name))
    (let ((before (nth 1 entry)) (after (nth 2 entry)))
      (insert (substring-no-properties (concat before after)))
      (backward-char (length after)))))

(provide 'spacemacs-latex-template)
;;; spacemacs-latex-template.el ends here
