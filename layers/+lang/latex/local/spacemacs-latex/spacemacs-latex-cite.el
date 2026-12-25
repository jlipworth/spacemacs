;;; spacemacs-latex-cite.el --- Insert LaTeX citations  -*- lexical-binding: t; -*-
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

;;; Code:

(require 'reftex)

(defun spacemacs//latex-cite-argument ()
  "Return the opening delimiter of the citation argument at point."
  ;; Work backwards so a detached or unfinished argument still counts.
  (when-let* ((open (nth 1 (syntax-ppss))))
    (save-excursion
      (goto-char open)
      (forward-comment (- (point)))
      (while (and (memq (char-before) '(?\] ?\} ?\)))
                  (ignore-error scan-error (backward-sexp) t))
        (forward-comment (- (point))))
      (let ((case-fold-search t))
        (when (looking-back (rx "\\"
                                (or (seq "cite" (* alpha))
                                    (seq (* alpha) "cite" (? (or "s" "text" "texts")))
                                    "bibentry")
                                (? "*"))
                            (line-beginning-position))
          (char-after open))))))

(defun spacemacs//latex-format-cite-key (key _format)
  "Separate KEY from adjacent keys, ignoring whitespace and comments."
  (concat (save-excursion
            (forward-comment (- (point)))
            (unless (memq (char-before) '(nil ?\{ ?,))
              reftex-cite-key-separator))
          key
          (save-excursion
            (forward-comment (point-max))
            (unless (memq (char-after) '(nil ?\} ?,))
              reftex-cite-key-separator))))

;;;###autoload
(defun spacemacs/latex-insert-citation ()
  "Insert a RefTeX citation, or just the keys in an existing citation."
  (interactive "*")
  (pcase (spacemacs//latex-cite-argument)
    (?\[ (user-error "Move point into the citation's key list"))
    (?\{
     (when (save-excursion
             (backward-char)
             (looking-at-p (rx (= 2 (not (any "{}, \t\n\r"))))))
       (user-error "Move point to the start or end of the citation key"))
     ;; Let RefTeX handle selection, multiple entries and its citation cache.
     (let ((reftex-format-cite-function #'spacemacs//latex-format-cite-key)
           (reftex-cite-format "%l"))
       (reftex-citation nil ?\C-m)))
    (_ (reftex-citation))))

(provide 'spacemacs-latex-cite)
;;; spacemacs-latex-cite.el ends here
