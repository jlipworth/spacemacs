;;; space-doc.el --- Spacemacs org minor mode. -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; Description:
;; This package provides:
;;   - `space-doc-mode' - buffer local minor mode
;; for viewing the Spacemacs documentation files.
;; The mode hides org meta tags to improve readability.
;;   - `org-mode' link-type "https" that opens the local
;; copies of the Spacemacs documentation files with
;; `spacemacs/view-org-file' and supports GitHub style
;; heading links.
;;
;; For example, the link:
;;  https://github.com/syl20bnr/spacemacs/blob/develop/layers/org/README.org#lnk
;; Will be handled similary to as if it was:
;; file:~/.emacs.d/layers/org/README.org::*links
;; Also the `space-doc' mode will be applied.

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
(require 'face-remap)
(require 'org)
(require 'org-compat)
(require 'org-indent)

(defvar dotspacemacs-line-numbers)
(defvar spacemacs-start-directory)
(declare-function spacemacs/toggle-line-numbers-off "core-toggle")
(declare-function spacemacs/toggle-line-numbers-on "core-toggle")
(declare-function spacemacs/view-org-file "core-funcs")

(defconst spacemacs--space-doc-line-tags-regexp
  (concat "^[ \t]*\\(?:"
          "\\(?1:#\\+TITLE:[ \t]*\\)"
          "\\|\\(?2:#\\+CAPTION:.*\\|:\\(?:PROPERTIES\\|CUSTOM_ID\\|END\\):.*\\)"
          "\\|\\(?3:#\\+begin_src.*\\)"
          "\\|\\(?4:#\\+end_src.*\\)"
          "\\)")
  "Anchored single-pass regexp matching line-based `space-doc' meta tags.")

(defconst spacemacs--space-doc-toc-tag-regexp
  "\\([ \t]*:toc\\(?:[@_][0-9]\\(?:[@_][a-zA-Z]+\\)?\\)?:\\(?:$\\|[^ ]*:$\\)\\)"
  "Regexp matching `toc-org' tags in group 1.")

(defgroup space-doc nil "Minor mode for viewing Spacemacs documentation files."
  :group 'spacemacs)

;; NOTE: Dont forget to update Spacemacs FAQ if you modify this list!
(defcustom spacemacs-space-doc-modificators
  '(org-indent-mode
    view-mode
    hide-line-numbers
    alternative-emphasis
    alternative-tags-look
    link-protocol
    org-block-line-face-remap
    org-kbd-face-remap
    resize-inline-images)
  "List of `space-doc' modificators."
  :type '(set (const org-indent-mode)
              (const view-mode)
              (const hide-line-numbers)
              (const alternative-emphasis)
              (const alternative-tags-look)
              (const link-protocol)
              (const org-block-line-face-remap)
              (const org-kbd-face-remap)
              (const resize-inline-images))
  :group 'space-doc)

(defvar spacemacs-space-doc-modificators-functions
  '((org-indent-mode              . spacemacs//space-doc-org-indent-mode)
    (view-mode                    . spacemacs//space-doc-view-mode)
    (hide-line-numbers            . spacemacs//space-doc-hide-line-numbers)
    (alternative-emphasis         . spacemacs//space-doc-alternative-emphasis)
    (alternative-tags-look        . spacemacs//space-doc-alternative-tags-look)
    (link-protocol                . spacemacs//space-doc-link-protocol)
    (org-block-line-face-remap    . spacemacs//space-doc-org-bl-face-remap)
    (org-kbd-face-remap           . spacemacs//space-doc-org-kbd-face-remap)
    (resize-inline-images         . spacemacs//space-doc-resize-inline-images))
  "alist of `space-doc' modificator (tag . function) for `org-mode' buffers.
The functions work with a current buffer and accept ENABLE(flag) argument.
If the argument has non-nil value - enable the modifications introduced
by the function. Otherwise - disable. The tags used in
`spacemacs-space-doc-modificators'")

(define-minor-mode space-doc-mode
  "Buffer local minor mode for viewing Spacemacs documentation files.
This mode:
 - hides `org-mode' meta tags like #+TITLE: while
keeping their content visible.
 - Improves emphasized region appearance.
 - enables buffer local link  opening with `spacemacs//space-doc-open'.
=================================================
= THE MODE IS CUSTOMIZABLE - read Spacemacs FAQ =
================================================="
  :init-value nil
  :lighter " SD"
  :group 'space-doc
  (if (derived-mode-p 'org-mode)
      (let ((inhibit-read-only t))
        (when (and space-doc-mode
                   (not (memq 'alternative-emphasis
                              spacemacs-space-doc-modificators)))
          (spacemacs//space-doc-set-cache t))
        (dolist (modificator spacemacs-space-doc-modificators-functions)
          (when (memq (car modificator)
                      spacemacs-space-doc-modificators)
            (funcall (cdr modificator) space-doc-mode)))
        (unless space-doc-mode
          (spacemacs//space-doc-set-cache nil))
        (when font-lock-mode
          (font-lock-flush)))
    (message "space-doc-mode error: %s isn't an org-mode buffer"
             (buffer-name))
    (setq space-doc-mode nil)))

(defvar-local spacemacs--space-doc-org-kbd-face-remap-cookie nil
  "Cookie for org-kbd-face remapping.")

(defvar-local spacemacs--space-doc-org-block-begin-line-face-remap-cookie nil
  "Cookie for org-block-begin-line-face remapping.")

(defvar-local spacemacs--space-doc-org-block-end-line-face-remap-cookie nil
  "Cookie for org-block-end-line-face ")

(defun spacemacs//space-doc-org-indent-mode (&optional flag)
  "Enable `org-indent-mode' if flag is non nil, disable it otherwise.
This functions is aimed to be used with `spacemacs-space-doc-modificators'."
  (org-indent-mode (if flag 1 -1)))

(defun spacemacs//space-doc-view-mode (&optional flag)
  "Enable `view-mode' if flag is non nil, disable it otherwise.
This functions is aimed to be used with `spacemacs-space-doc-modificators'."
  (view-mode (if flag 1 -1)))

(cl-defstruct spacemacs--space-doc-cache-struct
  marker-face
  btn-marker-face
  kbd-marker
  hide-begin-src-nl
  hide-end-src-nl)

(defvar-local spacemacs--space-doc-cache nil
  "Buffer-local struct `spacemacs--space-doc-cache-struct'.
It is set by `spacemacs//space-doc-set-cache'.")

(defun spacemacs//space-doc-set-cache (&optional flag)
  "Set `spacemacs--space-doc-cache' when FLAG is non-nil, or clear it."
  (setq spacemacs--space-doc-cache
        (when flag
          (let* ((kbd-bg (or (and (facep 'org-kbd)
                                  (face-background 'org-kbd))
                             (face-background 'region)
                             'unspecified))
                 (table-bg (or (and (facep 'org-table)
                                    (face-background 'org-table))
                               (face-background 'default)
                               'unspecified))
                 (marker-face
                  (list :inherit    'org-table
                        :foreground table-bg))
                 (btn-marker-face
                  (list :inherit            'org-kbd
                        :distant-foreground kbd-bg
                        :foreground         kbd-bg))
                 (kbd-marker
                  (cl-dolist (el org-emphasis-alist)
                    (when (member 'org-kbd el)
                      (cl-return (car el))))))
            (make-spacemacs--space-doc-cache-struct
             :marker-face       marker-face
             :btn-marker-face   btn-marker-face
             :kbd-marker        kbd-marker
             :hide-begin-src-nl (not (face-background 'org-block-begin-line))
             :hide-end-src-nl   (not (face-background 'org-block-end-line)))))))

(defun spacemacs//space-doc-hide-line-numbers (&optional enable)
  "If ENABLE is non-nil then toggle off the line numbers.
This functions is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (spacemacs/toggle-line-numbers-off)
    (when dotspacemacs-line-numbers
      (spacemacs/toggle-line-numbers-on))))

(defsubst spacemacs//space-doc-match-all-stars-p (beg end)
  "Return non-nil if region BEG..END contains only `*' characters."
  (and beg end
       (save-excursion
         (goto-char beg)
         (= (progn (skip-chars-forward "*" end) (point)) end))))

(defun spacemacs//space-doc-org-do-emphasis-faces-advice (found)
  "If FOUND is non-nil, modify emphasized regions in `space-doc-mode'.
Uses `match-data' set by `org-do-emphasis-faces' and returns FOUND."
  (when (and space-doc-mode
             found
             spacemacs--space-doc-cache
             (match-beginning 2)
             (match-end 2)
             (not (spacemacs//space-doc-match-all-stars-p
                   (match-beginning 4)
                   (match-end 4))))
    (spacemacs//space-doc-emphasis-region
     (match-beginning 2)
     (match-end 2)))
  found)

(defun spacemacs//space-doc-maybe-remove-emphasis-advice ()
  "Remove `org-do-emphasis-faces' advice if no `space-doc-mode' buffer lives."
  (unless (cl-some (lambda (buf)
                     (and (not (eq buf (current-buffer)))
                          (buffer-local-value 'space-doc-mode buf)))
                   (buffer-list))
    (advice-remove 'org-do-emphasis-faces
                   #'spacemacs//space-doc-org-do-emphasis-faces-advice)))

(defun spacemacs//space-doc-advice-org-do-emphasis-faces (&optional enable)
  "Advise `org-do-emphasis-faces' when ENABLE is non-nil, or remove when unused."
  (if enable
      (progn
        (advice-add 'org-do-emphasis-faces
                    :filter-return
                    #'spacemacs//space-doc-org-do-emphasis-faces-advice)
        (add-hook 'kill-buffer-hook
                  #'spacemacs//space-doc-maybe-remove-emphasis-advice nil t))
    (remove-hook 'kill-buffer-hook
                 #'spacemacs//space-doc-maybe-remove-emphasis-advice t)
    (spacemacs//space-doc-maybe-remove-emphasis-advice)))

(defsubst spacemacs//space-doc-add-region-edge-text-property
    (begin end property &optional face)
  "Add text PROPERTY to the first and last character of BEGIN..END.
When FACE is non-nil, use `add-face-text-property' instead of
`add-text-properties'."
  (when (>= (- end begin) 2)
    (if face
        (progn
          (add-face-text-property begin (1+ begin) property)
          (add-face-text-property (1- end) end property))
      (add-text-properties begin (1+ begin) property)
      (add-text-properties (1- end) end property))))

(defun spacemacs//space-doc-emphasis-region (begin end)
  "Emphasize region BEGIN..END based on its leading marker character."
  (let* ((cache spacemacs--space-doc-cache)
         (kbd-face (spacemacs--space-doc-cache-struct-btn-marker-face cache))
         (marker-face (spacemacs--space-doc-cache-struct-marker-face cache))
         (kbd-marker (spacemacs--space-doc-cache-struct-kbd-marker cache))
         (begin (or begin (point-min)))
         (end   (or end (point-max))))
    (if (and kbd-marker
             (< begin end)
             (eq (char-after begin) (aref kbd-marker 0)))
        (spacemacs//space-doc-add-region-edge-text-property begin
                                                            end
                                                            kbd-face
                                                            t)
      (if (save-excursion
            (goto-char begin)
            (beginning-of-line)
            (looking-at-p org-table-any-line-regexp))
          ;; If inside table.
          (spacemacs//space-doc-add-region-edge-text-property begin
                                                              end
                                                              marker-face
                                                              t)
        (spacemacs//space-doc-add-region-edge-text-property
         begin
         end
         '(invisible spacemacs--space-doc-invisible-marker))))))

(defun spacemacs//space-doc-alternative-emphasis (&optional enable)
  "Emphasis overlays.
If ENABLE is non-nil, change the look of regions which have already
been emphasized by `org-do-emphasis-faces' in the current buffer.
Otherwise revert to the normal look.
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (progn
        (setq-local org-emphasis-alist '(("*" bold)
                                         ("/" italic)
                                         ("_" underline)
                                         ("=" org-verbatim verbatim)
                                         ("~" org-kbd)
                                         ("+" (:strike-through t))))
        (spacemacs//space-doc-set-cache t)
        (spacemacs//space-doc-advice-org-do-emphasis-faces t)
        (add-to-invisibility-spec 'spacemacs--space-doc-invisible-marker)
        (dolist (emphasized-region
                 (spacemacs//space-doc-find-regions-by-text-property
                  'org-emphasis t))
          (spacemacs//space-doc-emphasis-region
           (car  emphasized-region)
           (cadr emphasized-region))))
    (spacemacs//space-doc-advice-org-do-emphasis-faces nil)
    (kill-local-variable 'org-emphasis-alist)
    (remove-from-invisibility-spec 'spacemacs--space-doc-invisible-marker)))

(defun spacemacs//space-doc-org-kbd-face-remap (&optional enable)
  "Remove boxes from key bindings.
If ENABLE is non-nil, removes boxes from the `org-kbd' face in the current
`org-mode' buffer.
Otherwise, reverts them to default.
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (unless spacemacs--space-doc-org-kbd-face-remap-cookie
        (setq spacemacs--space-doc-org-kbd-face-remap-cookie
              (face-remap-add-relative 'org-kbd '(:box nil))))
    (when spacemacs--space-doc-org-kbd-face-remap-cookie
      (face-remap-remove-relative
       spacemacs--space-doc-org-kbd-face-remap-cookie)
      (setq spacemacs--space-doc-org-kbd-face-remap-cookie nil))))

(defun spacemacs//space-doc-resize-inline-images (&optional enable)
  "Resize inline images.
If ENABLE is non-nil then resize inline images.
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  ;; Resizing is always performed even when the image is smaller,
  ;; so we don't resize in README.org buffers for now.
  (with-no-warnings
    (if enable
        (let ((org-image-actual-width
               (and (not (and buffer-file-name
                              (string-match-p "README\\.org\\'" buffer-file-name)))
                    600)))
          (org-display-inline-images))
      (when org-inline-image-overlays
        (org-redisplay-inline-images)))))

(defvar-local spacemacs--space-doc-orig-fontify-region-fn nil
  "Prior buffer-local `font-lock-fontify-region-function' before `space-doc-mode'.")

(defsubst spacemacs//space-doc-tags-fontify (startish endish)
  "Fontify `org-mode' meta tags in the fuzzy region around STARTISH..ENDISH."
  (let* ((cache spacemacs--space-doc-cache)
         (hide-bb (if cache
                      (spacemacs--space-doc-cache-struct-hide-begin-src-nl cache)
                    (not (face-background 'org-block-begin-line))))
         (hide-bn (if cache
                      (spacemacs--space-doc-cache-struct-hide-end-src-nl cache)
                    (not (face-background 'org-block-end-line))))
         (case-fold-search t)
         (start (save-excursion (goto-char (or startish (point-min)))
                                (line-beginning-position -2)))
         (end   (save-excursion (goto-char (or endish (point-max)))
                                (line-end-position 2)))
         (prop '(invisible spacemacs--space-doc-invisible-marker)))
    (save-excursion
      (goto-char start)
      (while (re-search-forward spacemacs--space-doc-line-tags-regexp end t)
        (cond
         ;; #+TITLE:
         ((match-beginning 1)
          (add-text-properties (match-beginning 0) (match-end 0) prop))
         ;; #+CAPTION:, :PROPERTIES:, :CUSTOM_ID:, :END:
         ((match-beginning 2)
          (let ((beg (if (eq (char-before (match-beginning 0)) ?\n)
                         (1- (match-beginning 0))
                       (match-beginning 0))))
            (add-text-properties beg (match-end 0) prop)))
         ;; Blank newline before #+begin_src
         ((match-beginning 3)
          (when (and hide-bb
                     (>= (match-beginning 0) (+ (point-min) 2))
                     (eq (char-before (match-beginning 0)) ?\n)
                     (eq (char-before (1- (match-beginning 0))) ?\n))
            (add-text-properties (1- (match-beginning 0)) (match-beginning 0) prop)))
         ;; Blank newline after #+end_src (when followed by non-heading)
         ((match-beginning 4)
          (when (and hide-bn
                     (< (+ (match-end 0) 2) end)
                     (eq (char-after (match-end 0)) ?\n)
                     (eq (char-after (1+ (match-end 0))) ?\n)
                     (not (eq (char-after (+ (match-end 0) 2)) ?*)))
            (add-text-properties (1+ (match-end 0)) (+ (match-end 0) 2) prop)))))
      ;; Fast C pre-guard for `:toc:' tags so non-TOC chunks skip regex work.
      (goto-char start)
      (while (search-forward ":toc" end t)
        (let ((bol (line-beginning-position))
              (eol (min end (line-end-position))))
          (goto-char bol)
          (when (re-search-forward spacemacs--space-doc-toc-tag-regexp eol t)
            (add-text-properties (match-beginning 1) (match-end 1) prop))
          (goto-char eol))))))

(defun spacemacs//space-doc-font-lock-fontify-region-function
    (start end &optional verbose)
  "Wrapper around `font-lock-fontify-region-function' for `space-doc-mode'."
  (let* ((orig (or spacemacs--space-doc-orig-fontify-region-fn
                   #'font-lock-default-fontify-region))
         (res (funcall orig start end verbose)))
    (spacemacs//space-doc-tags-fontify start end)
    res))

(defun spacemacs//space-doc-alternative-tags-look (&optional enable)
  "Modify meta tag appearance.
If ENABLE is non-nil, modify `org-mode' meta tags appearance in the current
buffer.
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (unless (eq font-lock-fontify-region-function
                  #'spacemacs//space-doc-font-lock-fontify-region-function)
        (setq spacemacs--space-doc-orig-fontify-region-fn
              font-lock-fontify-region-function)
        (setq-local font-lock-fontify-region-function
                    #'spacemacs//space-doc-font-lock-fontify-region-function))
    (if spacemacs--space-doc-orig-fontify-region-fn
        (setq-local font-lock-fontify-region-function
                    spacemacs--space-doc-orig-fontify-region-fn)
      (kill-local-variable 'font-lock-fontify-region-function))
    (setq spacemacs--space-doc-orig-fontify-region-fn nil)))

(defun spacemacs//space-doc-org-bl-face-remap (&optional enable)
  "Hide code block meta lines when blocks have no background color.
If ENABLE is non-nil, mask code block meta line text in the current buffer.
Otherwise, revert to the default.
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (let* ((default-bg (or (face-background 'default)
                             'unspecified))
             (org-bb-bg (or (face-background 'org-block-begin-line)
                            (face-background 'org-meta-line)))
             (hide-bb-text-face (list :inherit            'org-block-begin-line
                                      :foreground         default-bg
                                      :distant-foreground default-bg))
             (org-bn-bg (or (face-background 'org-block-end-line)
                            (face-background 'org-meta-line)))
             (hide-bn-text-face (list :inherit            'org-block-end-line
                                      :foreground         default-bg
                                      :distant-foreground default-bg)))
        (unless (or org-bb-bg
                    spacemacs--space-doc-org-block-begin-line-face-remap-cookie)
          (setq spacemacs--space-doc-org-block-begin-line-face-remap-cookie
                (face-remap-add-relative 'org-block-begin-line
                                         hide-bb-text-face)))
        (unless (or org-bn-bg
                    spacemacs--space-doc-org-block-end-line-face-remap-cookie)
          (setq spacemacs--space-doc-org-block-end-line-face-remap-cookie
                (face-remap-add-relative 'org-block-end-line
                                         hide-bn-text-face))))
    (when spacemacs--space-doc-org-block-begin-line-face-remap-cookie
      (face-remap-remove-relative
       spacemacs--space-doc-org-block-begin-line-face-remap-cookie)
      (setq spacemacs--space-doc-org-block-begin-line-face-remap-cookie nil))
    (when spacemacs--space-doc-org-block-end-line-face-remap-cookie
      (face-remap-remove-relative
       spacemacs--space-doc-org-block-end-line-face-remap-cookie)
      (setq spacemacs--space-doc-org-block-end-line-face-remap-cookie nil))))

(defun spacemacs//space-doc-link-protocol (&optional enable)
  "Open HTTPS links in the current buffer.
If ENABLE is non-nil, use `spacemacs//space-doc-open' to open HTTPS links
in the current `org-mode' buffer.
Otherwise open them in the browser (default behavior).
This function is aimed to be used with `spacemacs-space-doc-modificators'."
  (if enable
      (progn
        ;; Deep-copy `org-link-parameters' alist cons cells buffer-locally so
        ;; `org-link-set-parameters' does not mutate global HTTPS handling.
        (setq-local org-link-parameters (copy-alist org-link-parameters))
        (org-link-set-parameters "https"
                                 :follow #'spacemacs//space-doc-open))
    (kill-local-variable 'org-link-parameters)))

(defun spacemacs//space-doc-open (path &optional _arg)
  "Open PATH link.
If PATH is a link to an .org file in the Spacemacs GitHub repository and a
local copy exists, visit the local copy with `spacemacs/view-org-file'.
Otherwise open the link with `browse-url'."
  (let ((git-url-root-regexp
         (concat "\\/\\/github\\.com\\/syl20bnr\\/spacemacs\\/blob"
                 "\\/[^/]+\\/\\(.*\\.org\\)\\(\\#.*\\)?")))
    (if-let* ((matched (string-match git-url-root-regexp path))
              (local-file (concat spacemacs-start-directory
                                  (match-string 1 path)))
              ((file-exists-p local-file)))
        (spacemacs/view-org-file local-file
                                 (or (match-string 2 path)
                                     "^")
                                 'subtree)
      (browse-url (concat "https:" path)))))

(defun spacemacs//space-doc-find-regions-by-text-property
    (property value &optional start end)
  "Return a list of pairs (region-beginning region-end) in
the current buffer. If START or END has non-nil value - use them as
boundaries.
NOTE: It can find only fontified regions."
  (let ((p-min (or start (point-min)))
        (p-max (or end (point-max)))
        (r-end nil)
        (ret nil))
    (while (< p-min p-max)
      (setq p-min (or (text-property-any p-min p-max property value)
                      p-max)
            r-end (if (< p-min p-max)
                      (or (text-property-not-all p-min p-max property value)
                          p-max)
                    p-max))
      (unless (= p-min r-end)
        (push (list p-min r-end) ret))
      (setq p-min r-end))
    (nreverse ret)))

(provide 'space-doc)
;;; space-doc.el ends here.
