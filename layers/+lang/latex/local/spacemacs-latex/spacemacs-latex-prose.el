;;; spacemacs-latex-prose.el --- On-demand LaTeX spelling  -*- lexical-binding: t; -*-

;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
;; This file is part of Spacemacs.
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

;; Keep Flyspell's TeX and math support.  Filter code and keys only for
;; this scan, without installing hooks or enabling continuous checking.

;;; Code:

(require 'flyspell)
(require 'tex)

;; Flyspell binds (WORD START END) while calling its word predicate.
(defvar flyspell-word)

(defun spacemacs//latex-key-argument-p (open)
  "Return non-nil if point is in a braced reference or citation key at OPEN."
  (and open (eq (char-after open) ?{)
       (let ((case-fold-search t))
         (string-match-p
          (rx string-start
              (or "label" "ref" "eqref" "autoref" "pageref" "nameref" "cref" "vref"
                  "nocite" "citep" "citet" "fullcite" "footfullcite"
                  (seq (? (or "auto" "foot" "paren" "smart" "super" "text"))
                       "cite" (? "s")))
              (? "*") string-end)
          (or (TeX-current-macro) "")))))

(defun spacemacs//latex-prose-predicate (beg end previous)
  "Combine PREVIOUS with AUCTeX context for words between BEG and END."
  (let (last-open key)
    (lambda ()
      ;; Flyspell can visit the word immediately outside a selection.
      (and (<= beg (nth 1 flyspell-word) (nth 2 flyspell-word) end)
           (not (TeX-verbatim-p))
           (let ((open (nth 1 (syntax-ppss))))
             ;; Parse the surrounding macro once per argument.  A citation's
             ;; optional notes, captions and footnotes can all contain prose.
             (unless (eq open last-open)
               (setq last-open open
                     key (spacemacs//latex-key-argument-p open)))
             (not key))
           (or (not (functionp previous)) (funcall previous))))))

;;;###autoload
(defun spacemacs/latex-check-prose (beg end)
  "Highlight misspellings in the active region or accessible LaTeX buffer.
With Lisp arguments, check the text between BEG and END.
Use the configured local spell checker without turning on Flyspell mode."
  (interactive (if (use-region-p)
                   (list (region-beginning) (region-end))
                 (list (point-min) (point-max))))
  (unless (and (bound-and-true-p TeX-mode-p)
               (derived-mode-p 'LaTeX-mode 'latex-mode))
    (user-error "Check prose in an AUCTeX LaTeX buffer"))
  (unless (executable-find ispell-program-name)
    (user-error "Cannot find %s.  Install Aspell or Hunspell, or set ispell-program-name"
                ispell-program-name))
  (let ((flyspell-generic-check-word-predicate
         (spacemacs//latex-prose-predicate
          beg end flyspell-generic-check-word-predicate)))
    ;; The small-region path leaves stale marks on words now skipped.
    (when (or (null flyspell-large-region) (<= (- end beg) flyspell-large-region))
      (flyspell-delete-region-overlays beg end))
    ;; Rechecking a single word must restore its highlight after clearing it.
    (setq flyspell-word-cache-word nil)
    (flyspell-region beg end)))

(provide 'spacemacs-latex-prose)
;;; spacemacs-latex-prose.el ends here
