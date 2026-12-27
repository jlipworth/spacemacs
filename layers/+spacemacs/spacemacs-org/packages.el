;;; packages.el --- spacemacs-org layer packages file for Spacemacs.  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Boris Buliga <d12frosted@d12frosted.local>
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

;;; Code:

(defconst spacemacs-org-packages
  '(
    flyspell
    ;; default-org package does not exist, we invent this package name
    ;; to allow the `org' layer to own the `org' package instead of this
    ;; layer. So it is easier for users to steal the ownership of the
    ;; `org' package.
    (default-org-config :location built-in)
    (org-superstar
     :location (recipe :fetcher github
                       :repo "jlipworth/org-superstar-mode"
                       :commit "c1bba0ed8607c11e871d903fa3d502793d6086a3"))
    (space-doc :location (recipe :fetcher local))
    toc-org
    ))

(defun spacemacs-org/post-init-flyspell ()
  (spell-checking/add-flyspell-hook 'org-mode-hook))

(defun spacemacs-org/init-default-org-config ()
  ;; Configure defaults directly and hook `org' via `with-eval-after-load'
  ;; rather than emitting a second `(use-package org ...)' form, so
  ;; `use-package--org--post-config-hook' is not executed twice when the
  ;; `org' layer is also active.
  (setq org-startup-with-inline-images t
        org-src-fontify-natively t
        ;; this is consistent with the value of
        ;; `helm-org-headings-max-depth'.
        org-imenu-depth 8)
  (advice-add 'org-src-font-lock-fontify-block :before
              #'spacemacs//org-src-prepare-fontification-buffer)
  (with-eval-after-load 'org
    (font-lock-add-keywords
     'org-mode '(("\\(@@html:<kbd>@@\\) \\(.*?\\) \\(@@html:</kbd>@@\\)"
                  (1 font-lock-comment-face prepend)
                  (2 font-lock-function-name-face)
                  (3 font-lock-comment-face prepend))))
    ;; Open links and files with RET in normal state
    (evil-define-key 'normal org-mode-map (kbd "RET") 'org-open-at-point)))

(defun spacemacs-org/init-org-superstar ()
  (use-package org-superstar
    :defer t
    :init (add-hook 'org-mode-hook 'org-superstar-mode)))

(defun spacemacs-org/init-toc-org ()
  (use-package toc-org
    :commands (toc-org-enable toc-org-insert-toc)
    :init
    (setq toc-org-max-depth 10)
    (add-hook 'org-mode-hook #'spacemacs//toc-org-maybe-enable)))

(defun spacemacs-org/init-space-doc ()
  (autoload 'space-doc-mode "space-doc" nil t)
  (add-hook 'org-mode-hook 'dotspacemacs//prettify-spacemacs-docs))

;;; packages.el ends here
