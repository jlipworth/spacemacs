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

(defvar reftex-cite-key-separator)
(defvar reftex-cite-format)
(defvar reftex-format-cite-function)

(defun spacemacs//latex-key-argument (open &optional references)
  "Classify the citation argument at OPEN, including labels with REFERENCES.
Return the delimiter for a key or note, `prose' for text RefTeX would
mistake for keys, or nil outside a recognized command."
  ;; Work backwards so a detached or unfinished argument still counts.
  (when open
    (save-excursion
      (goto-char open)
      (let (prior-group end name)
        (forward-comment (- (point)))
        (while (and (memq (char-before) '(?\] ?\} ?\)))
                    (ignore-error scan-error (backward-sexp) t))
          (when (eq (char-after) ?{) (setq prior-group t))
          (forward-comment (- (point))))
        (when (eq (char-before) ?*) (backward-char))
        (setq end (point))
        (skip-chars-backward "[:alpha:]")
        (when (eq (char-before) ?\\)
          (setq name (downcase (buffer-substring-no-properties (point) end)))
          (cond
           ((equal name "citetext") 'prose) ; natbib
           ((and references (not prior-group)
                 (member name '("label" "ref" "eqref" "autoref" "pageref"
                                "nameref" "cref" "vref")))
            (char-after open))
           ((or (string-prefix-p "cite" name) (equal name "bibentry")
                (string-match-p (rx "cite" (? "text") (? "s") string-end) name))
            (if (or (not prior-group)
                    (string-match-p (rx (or "cites" "citetexts" "volcite") string-end) name))
                (char-after open)
              'prose))))))))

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
  (require 'reftex)
  (let ((open (nth 1 (syntax-ppss))))
    (pcase (spacemacs//latex-key-argument open)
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
      ('prose
       ;; Keep RefTeX from reinterpreting the surrounding macro as a key list.
       (save-restriction (narrow-to-region open (point-max)) (reftex-citation)))
      (_ (reftex-citation)))))

(provide 'spacemacs-latex-cite)
;;; spacemacs-latex-cite.el ends here
