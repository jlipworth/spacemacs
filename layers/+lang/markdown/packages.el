;;; packages.el --- Markdown Layer packages File for Spacemacs  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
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


(defconst markdown-packages
  '(
    company
    company-emoji
    edit-indirect
    emoji-cheat-sheet-plus
    gh-md
    (markdown-mode :location
                   (recipe :fetcher github
                           :repo "jlipworth/markdown-mode"
                           :commit "9518c58bd972c07ea4c64956c314f1b870b8b7f5"))
    (markdown-mermaid-inline :location local)
    markdown-toc
    smartparens
    (valign :location
            (recipe :fetcher github
                    :repo "jlipworth/valign"
                    :commit "3197d44dca3a4517d05a9c3ff10febb69e3664d2"))
    (vmd-mode :toggle (eq 'vmd markdown-live-preview-engine))))

(defun markdown/post-init-company ()
  (spacemacs|add-company-backends
    :backends company-capf
    :modes markdown-mode))

(defun markdown/post-init-company-emoji ()
  (spacemacs|add-company-backends
    :backends company-emoji
    :modes markdown-mode))

(defun markdown/post-init-emoji-cheat-sheet-plus ()
  (add-hook 'markdown-mode-hook 'emoji-cheat-sheet-plus-display-mode))

(defun markdown/init-gh-md ()
  (use-package gh-md
    :defer t
    :init
    (with-eval-after-load 'markdown-mode
      (spacemacs//markdown-set-default-leader-keys
       "cr" 'gh-md-render-buffer))))

(defun markdown/post-init-valign ()
  (add-hook 'markdown-mode-hook #'spacemacs//markdown-maybe-enable-valign)
  (with-eval-after-load 'markdown-mode
    (dolist (fn '(markdown-insert-table
                  markdown-table-align
                  markdown-table-convert-region))
      (advice-add fn :after #'spacemacs//markdown-maybe-enable-valign))))

(defun markdown/post-init-smartparens ()
  (add-hook 'markdown-mode-hook #'spacemacs//activate-smartparens))

(defun markdown/init-edit-indirect ()
  (use-package edit-indirect
    :defer t
    :config
    (when (spacemacs//acceptable-leader-p dotspacemacs-major-mode-leader-key)
      (spacemacs/set-leader-keys-for-minor-mode 'edit-indirect--overlay
        dotspacemacs-major-mode-leader-key 'edit-indirect-commit))
    (spacemacs/set-leader-keys-for-minor-mode 'edit-indirect--overlay
      "c" 'edit-indirect-commit
      "a" 'edit-indirect-abort
      "k" 'edit-indirect-abort)))

(defun markdown/init-markdown-mode ()
  (use-package markdown-mode
    :mode
    (("\\.mdk\\'" . markdown-mode)
     ("\\.mdx\\'" . markdown-mode)
     ;; R Markdown and Quarto
     ("\\.[Rq]md\\'" . markdown-mode))
    :defer t
    :init
    (add-hook 'markdown-mode-hook #'spacemacs//markdown-setup-hidden-markup)
    ;; Make markdown-mode behave a bit more like org w.r.t. code blocks i.e.
    ;; use proper syntax highlighting, without clobbering user config
    (unless (boundp 'markdown-fontify-code-blocks-natively)
      (setq markdown-fontify-code-blocks-natively t))
    :config
    (advice-add 'markdown-fontify-code-block-natively
                :around #'spacemacs//markdown-fontify-code-block-quiet)

    ;; Declare prefixes and bind keys once on `markdown-mode', then inherit
    ;; across derived and auxiliary markdown modes.
    (dolist (prefix '(("mc" . "markdown/command")
                      ("mh" . "markdown/header")
                      ("mi" . "markdown/insert")
                      ("ml" . "markdown/lists")
                      ("mt" . "markdown/table")
                      ("mT" . "markdown/toggle")
                      ("mx" . "markdown/text")))
      (spacemacs/declare-prefix-for-mode
        'markdown-mode (car prefix) (cdr prefix)))
    (spacemacs//markdown-set-default-leader-keys
        ;; rebind this so terminal users can use it
        "'" 'markdown-edit-code-block
        "M-RET" 'markdown-insert-list-item
        ;; Movement
        "{"   'markdown-backward-paragraph
        "}"   'markdown-forward-paragraph
        ;; Completion, and Cycling
        "]"   'markdown-complete
        ;; Indentation
        ">"   'markdown-indent-region
        "<"   'markdown-outdent-region
        ;; Buffer-wide commands
        "c]"  'markdown-complete-buffer
        "cc"  'markdown-check-refs
        "ce"  'markdown-export
        "cm"  'markdown-other-window
        "cn"  'markdown-cleanup-list-numbers
        "co"  'markdown-open
        "cp"  'markdown-preview
        "cv"  'markdown-export-and-preview
        "cw"  'markdown-kill-ring-save
        ;; headings
        "hi"  'markdown-insert-header-dwim
        "hI"  'markdown-insert-header-setext-dwim
        "h1"  'markdown-insert-header-atx-1
        "h2"  'markdown-insert-header-atx-2
        "h3"  'markdown-insert-header-atx-3
        "h4"  'markdown-insert-header-atx-4
        "h5"  'markdown-insert-header-atx-5
        "h6"  'markdown-insert-header-atx-6
        "h!"  'markdown-insert-header-setext-1
        "h@"  'markdown-insert-header-setext-2
        ;; Insertion of common elements
        "-"   'markdown-insert-hr
        "if"  'markdown-insert-footnote
        "ii"  'markdown-insert-image
        "ik"  'spacemacs/insert-keybinding-markdown
        "il"  'markdown-insert-link
        "iw"  'markdown-insert-wiki-link
        "iu"  'markdown-insert-uri
        "iT"  'markdown-insert-table
        ;; Element removal
        "k"   'markdown-kill-thing-at-point
        ;; List editing
        "li"  'markdown-insert-list-item
        ;; Toggles
        "Ti"  'markdown-toggle-inline-images
        "Tl"  'markdown-toggle-url-hiding
        "Tm"  'markdown-toggle-markup-hiding
        "Tt"  'markdown-toggle-gfm-checkbox
        "Tw"  'markdown-toggle-wiki-links
        ;; Table
        "ta"  'markdown-table-align
        "tp"  'markdown-table-move-row-up
        "tn"  'markdown-table-move-row-down
        "tf"  'markdown-table-move-column-right
        "tb"  'markdown-table-move-column-left
        "tr"  'markdown-table-insert-row
        "tR"  'markdown-table-delete-row
        "tc"  'markdown-table-insert-column
        "tC"  'markdown-table-delete-column
        "ts"  'markdown-table-sort-lines
        "td"  'markdown-table-convert-region
        "tt"  'markdown-table-transpose
        ;; region manipulation
        "xb"  'markdown-insert-bold
        "xB"  'markdown-insert-gfm-checkbox
        "xc"  'markdown-insert-code
        "xC"  'markdown-insert-gfm-code-block
        "xi"  'markdown-insert-italic
        "xk"  'markdown-insert-kbd
        "xp"  'markdown-insert-pre
        "xq"  'markdown-insert-blockquote
        "xs"  'markdown-insert-strike-through
        "xQ"  'markdown-blockquote-region
        "xP"  'markdown-pre-region
      ;; Following and Jumping
      "N"   'markdown-next-link
      "f"   'markdown-follow-thing-at-point
      "P"   'markdown-previous-link
      "<RET>" 'markdown-do)
    (when (eq 'eww markdown-live-preview-engine)
      (spacemacs//markdown-set-default-leader-keys
        "cP" 'markdown-live-preview-mode))
    (dolist (mode (remq 'markdown-mode markdown--key-bindings-modes))
      (spacemacs/inherit-leader-keys-from-parent-mode mode 'markdown-mode))
    ;; Header navigation in normal state movements
    (evil-define-key 'normal markdown-mode-map
      "gj" 'markdown-forward-same-level
      "gk" 'markdown-backward-same-level
      "gh" 'markdown-up-heading
      "gl" 'markdown-next-visible-heading)
    ;; Allow closing read-only markdown/gfm view buffers with `q' in normal state
    (evil-define-key 'normal markdown-view-mode-map
      "q" 'kill-current-buffer)
    ;; Promotion, Demotion
    (add-hook 'spacemacs-editing-style-hook
              'spacemacs//markdown-hjkl-promotion-demotion)
    (spacemacs//markdown-hjkl-promotion-demotion dotspacemacs-editing-style)
    (define-key markdown-mode-map (kbd "M-<down>") 'markdown-move-down)
    (define-key markdown-mode-map (kbd "M-<left>") 'markdown-promote)
    (define-key markdown-mode-map (kbd "M-<right>") 'markdown-demote)
    (define-key markdown-mode-map (kbd "M-<up>") 'markdown-move-up)))

(defun markdown/init-markdown-mermaid-inline ()
  (use-package markdown-mermaid-inline
    :defer t
    :commands markdown-mermaid-inline-mode
    :init
    (setq markdown-mermaid-inline-cache-directory
          (expand-file-name "markdown-mermaid-inline/" spacemacs-cache-directory))
    (when markdown-enable-inline-mermaid
      (add-hook 'markdown-mode-hook
                #'spacemacs//markdown-maybe-enable-inline-mermaid))
    (with-eval-after-load 'markdown-mode
      (spacemacs//markdown-set-default-leader-keys
       "TM" 'markdown-mermaid-inline-mode))))

(defun markdown/init-markdown-toc ()
  (use-package markdown-toc
    :defer t
    :init
    (with-eval-after-load 'markdown-mode
      (spacemacs//markdown-set-default-leader-keys
       "it" 'markdown-toc-generate-toc
       "p" 'markdown-toc-follow-link-at-point))))

(defun markdown/init-vmd-mode ()
  (use-package vmd-mode
    :defer t
    :init
    (with-eval-after-load 'markdown-mode
      (if (and (boundp 'spacemacs-markdown-mode-map)
               (eq (lookup-key spacemacs-markdown-mode-map (kbd "cP"))
                   'markdown-live-preview-mode))
          (spacemacs/set-leader-keys-for-major-mode 'markdown-mode
            "cP" 'vmd-mode)
        (spacemacs//markdown-set-default-leader-keys
         "cP" 'vmd-mode)))))
