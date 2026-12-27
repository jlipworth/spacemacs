;;; funcs.el --- Org Layer functions File for Spacemacs  -*- lexical-binding: t; -*-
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


(defmacro spacemacs|org-emphasize (fname char)
  "Make function for setting the emphasis in org mode."
  `(defun ,fname () (interactive)
          (org-emphasize ,char)))

(define-minor-mode spacemacs//org-note-mode
  "A minor mode to provide Spacemacs key bindings for *Org Note* buffers.")

;; Insert key for org-mode and markdown a la C-h k
;; from SE https://emacs.stackexchange.com/a/2208
(defun spacemacs/insert-keybinding-org (key)
  "Ask for a key then insert its description.
Will work on both org-mode and any mode that accepts plain html."
  (interactive "kType key sequence: ")
  (let ((tag "@@html:<kbd>@@ %s @@html:</kbd>@@"))
    (if (equal key "\r")
        (progn
          (insert (format tag ""))
          (forward-char -8))
      (insert (format tag (help-key-description key nil))))))

(defun spacemacs//org-agenda-remove-deadline ()
  "Remove the deadline from the current agenda entry."
  (interactive)
  (org-agenda-deadline '(4)))

(defun spacemacs//org-agenda-remove-schedule ()
  "Remove the schedule from the current agenda entry."
  (interactive)
  (org-agenda-schedule '(4)))

(defun org-clocks-prefix ()
  (if org-enable-org-contacts-support
      "clocks/contacts"
    "clocks"))

(defun org-contacts-find-file ()
  "Open first contact file"
  (interactive)
  (if (bound-and-true-p org-contacts-files)
      (find-file (car org-contacts-files))
    (message "No specific org-contacts-files defined. Org-contacts uses all org files.")))



(defun spacemacs/org-project-capture-capture (&optional arg)
  (interactive "P")
  (if arg
      (org-project-capture-project-todo-completing-read :empty-lines 1)
    (org-project-capture-capture-for-current-project :empty-lines 1)))

(defun spacemacs/org-project-capture-goto-todos ()
  (interactive)
  (org-project-capture-goto-location-for-project (projectile-project-name)))



(defun spacemacs/ob-fix-inline-images ()
  "Fix redisplay of inline images after a code block evaluation."
  (when org-inline-image-overlays
    (org-redisplay-inline-images)))

(defconst spacemacs--org-lazy-link-modules
  '((ol-doi     "doi"     nil
                :follow org-link-doi-open :export org-link-doi-export)
    (ol-w3m     "w3m"     (w3m-mode)
                :store org-w3m-store-link)
    (ol-bbdb    "bbdb"    (bbdb-mode)
                :follow org-bbdb-open :export org-bbdb-export
                :complete org-bbdb-complete-link
                :insert-description org-bbdb-describe-link
                :store org-bbdb-store-link)
    (ol-bibtex  "bibtex"  (bibtex-mode)
                :follow org-bibtex-open :store org-bibtex-store-link)
    (ol-docview "docview" (doc-view-mode)
                :follow org-docview-open :export org-docview-export
                :store org-docview-store-link)
    (ol-gnus    "gnus"    (gnus-group-mode gnus-summary-mode gnus-article-mode)
                :follow org-gnus-open :store org-gnus-store-link)
    (ol-info    "info"    (Info-mode)
                :follow org-info-open :export org-info-export
                :store org-info-store-link
                :insert-description org-info-description-as-command)
    (ol-irc     "irc"     (erc-mode)
                :follow org-irc-visit :export org-irc-export
                :store org-irc-store-link)
    (ol-mhe     "mhe"     (mh-folder-mode mh-show-mode)
                :follow org-mhe-open :store org-mhe-store-link)
    (ol-rmail   "rmail"   (rmail-mode rmail-summary-mode)
                :follow org-rmail-open :store org-rmail-store-link)
    (ol-eww     "eww"     (eww-mode)
                :follow org-eww-open :store org-eww-store-link))
  "Default Org `ol-*' link modules registered lazily until first use.")

(defun spacemacs//org-bibtex-lazy-file-search (str)
  "Lazily load `ol-bibtex' for BibTeX file search STR."
  (when (eq major-mode 'bibtex-mode)
    (require 'ol-bibtex)
    (org-execute-file-search-in-bibtex str)))

(defun spacemacs//org-setup-lazy-link-modules ()
  "Replace eager default `ol-*' entries in `org-modules' with lazy trampolines.
Preserves link syntax, completion, follow, export, and `org-store-link'
behavior without eagerly loading Gnus, EWW, DocView, BibTeX, etc. on the
first `org-mode' buffer open."
  (let ((registered nil)
        (remaining (copy-sequence org-modules)))
    (dolist (spec spacemacs--org-lazy-link-modules)
      (pcase-let ((`(,mod ,type ,store-modes . ,props) spec))
        (when (and (memq mod remaining)
                   (not (featurep mod))
                   (not (assoc type org-link-parameters)))
          (setq remaining (delq mod remaining)
                registered t)
          (let ((plist nil)
                (tail props))
            (while tail
              (let ((key (car tail))
                    (fn (cadr tail)))
                (setq tail (cddr tail))
                (setq plist
                      (plist-put
                       plist key
                       (pcase key
                         (:store
                          (lambda (&rest args)
                            (when (memq major-mode store-modes)
                              (require mod)
                              (if (eq mod 'ol-w3m)
                                  (funcall fn)
                                (apply fn args)))))
                         (:export
                          (lambda (path desc backend &optional info)
                            (require mod)
                            (condition-case nil
                                (funcall fn path desc backend info)
                              (wrong-number-of-arguments
                               (funcall fn path desc backend)))))
                         (_
                          (lambda (&rest args)
                            (require mod)
                            (apply fn args))))))))
            (push (cons type plist) org-link-parameters))
          (pcase mod
            ('ol-eww (with-eval-after-load 'eww (require 'ol-eww)))
            ('ol-w3m (with-eval-after-load 'w3m (require 'ol-w3m)))
            ('ol-bbdb (with-eval-after-load 'bbdb (require 'ol-bbdb)))
            ('ol-bibtex
             (add-hook 'org-execute-file-search-functions
                       #'spacemacs//org-bibtex-lazy-file-search))))))
    (when registered
      (setq org-modules remaining)
      (org-link-make-regexps)
      (when (featurep 'org-element)
        (org-element-update-syntax)))))

(defun spacemacs//org-defer-cite-processor-during-font-lock (orig-fn &rest args)
  "Skip eager `org-cite-try-load-processor' inside `org-set-font-lock-defaults'."
  (let ((org-cite-activate-processor nil))
    (apply orig-fn args)))

(defun spacemacs//org-cite-activate-lazy (orig-fn limit)
  "Load `org-cite-activate-processor' only when a citation prefix matches."
  (if (or (null org-cite-activate-processor)
          (org-cite-get-processor org-cite-activate-processor))
      (funcall orig-fn limit)
    (when (save-excursion
            (re-search-forward org-element-citation-prefix-re limit t))
      (org-cite-try-load-processor org-cite-activate-processor)
      (funcall orig-fn limit))))

(defvar spacemacs--org-image-ext-regexp nil
  "Cached buffer-usable regexp matching image file extensions.")

(defun spacemacs//org-link-preview-region-fast-skip
    (orig-fn &optional include-linked refresh beg end)
  "Skip `org-link-preview-region' when BEG..END contains no previewable links.
Falls straight through when existing `org-link-preview-overlays' need
clearing (REFRESH with active overlays) or when any non-default link type
registers a `:preview' handler."
  (let* ((only-default
          (cl-every (lambda (entry)
                      (or (not (plist-get (cdr entry) :preview))
                          (member (car entry) '("file" "attachment"))))
                    org-link-parameters))
         (ext-re (or spacemacs--org-image-ext-regexp
                     (setq spacemacs--org-image-ext-regexp
                           (concat "\\(?:"
                                   (replace-regexp-in-string
                                    "\\\\'" "" (image-file-name-regexp) t t)
                                   "\\)\\(?:[^[:alnum:]]\\|\\'\\)")))))
    (when (or (and refresh (bound-and-true-p org-link-preview-overlays))
              (not only-default)
              (save-excursion
                (goto-char (or beg (point-min)))
                (let ((case-fold-search t))
                  (re-search-forward ext-re (or end (point-max)) t))))
      (funcall orig-fn include-linked refresh beg end))))

(defvar spacemacs--org-rich-yank-last-buffer nil
  "Last buffer where a kill happened before `org-rich-yank' was loaded.")

(defvar spacemacs--org-rich-yank-last-point nil
  "Last point where a kill happened before `org-rich-yank' was loaded.")

(defun spacemacs//org-rich-yank-record-kill (&rest _)
  "Record kill source buffer and point cheaply until `org-rich-yank' loads."
  (setq spacemacs--org-rich-yank-last-buffer (current-buffer)
        spacemacs--org-rich-yank-last-point (point)))

(defun spacemacs//org-rich-yank-treat-as-image-advice (orig-fn &rest args)
  "Check clipboard for an image before `org-rich-yank' requires `org-download'."
  (when (and org-rich-yank-download-image
             (fboundp 'gui-backend-get-selection)
             (gui-backend-get-selection 'CLIPBOARD 'image/png))
    (apply orig-fn args)))

(defconst spacemacs--org-babel-lang-aliases
  '(("sh" . "shell")
    ("bash" . "shell")
    ("zsh" . "shell")
    ("dash" . "shell")
    ("ksh" . "shell")
    ("csh" . "shell")
    ("fish" . "shell")
    ("ash" . "shell")
    ("mksh" . "shell")
    ("posh" . "shell")
    ("C++" . "C")
    ("cpp" . "C")
    ("D" . "C")
    ("elisp" . "emacs-lisp")
    ("graphviz" . "dot")
    ("matlab" . "octave")
    ("clojurescript" . "clojure"))
  "Map common Org Babel source-block language aliases to their `ob-*' module.")

(defun spacemacs//org-babel-load-language (lang)
  "Lazily load the Org Babel backend for LANG if enabled.
Respects `org-babel-load-languages': explicitly disabled entries
are never loaded and do not trigger the fallback scan."
  (when (and (stringp lang)
             (not (fboundp (intern (concat "org-babel-execute:" lang)))))
    (let* ((canonical (or (cdr (assoc lang spacemacs--org-babel-lang-aliases))
                          lang))
           (entry (assq (intern canonical) org-babel-load-languages)))
      (cond
       ;; Known entry in `org-babel-load-languages': load only if enabled.
       (entry
        (when (cdr entry)
          (require (intern (concat "ob-" canonical)) nil t)))
       ;; Unknown alias: fall back to loading remaining enabled backends.
       (t
        (dolist (pair org-babel-load-languages)
          (when (cdr pair)
            (let ((feat (intern (concat "ob-" (symbol-name (car pair))))))
              (unless (featurep feat)
                (require feat nil t))))))))))

(defun spacemacs//org-babel-get-src-block-info-advice (&optional _no-eval datum)
  "Load the Babel backend before `org-babel-get-src-block-info' reads defaults."
  (when-let* ((el (or datum (org-element-context)))
              ((memq (org-element-type el) '(src-block inline-src-block)))
              (lang (org-element-property :language el)))
    (spacemacs//org-babel-load-language lang)))

(defun spacemacs//org-babel-execute-src-block-advice (&optional _arg info &rest _)
  "Load the Babel backend when pre-built INFO is passed programmatically."
  (when (consp info)
    (spacemacs//org-babel-load-language (car info))))

(defun spacemacs//org-download-dnd (uri action)
  "Lazily load `org-download' for drag-and-drop in Org and Dired buffers."
  (if (or (derived-mode-p 'org-mode)
          (eq major-mode 'dired-mode))
      (org-download-dnd uri action)
    (let ((dnd-protocol-alist
           (rassq-delete-all 'spacemacs//org-download-dnd
                             (copy-alist dnd-protocol-alist))))
      (if (fboundp 'dnd-handle-multiple-urls)
          (dnd-handle-multiple-urls (selected-window) (list uri) action)
        (with-no-warnings
          (dnd-handle-one-url (selected-window) action uri))))))

(defun spacemacs//org-download-dnd-base64 (uri action)
  "Lazily load `org-download' for base64 drag-and-drop in Org buffers."
  (when (derived-mode-p 'org-mode)
    (org-download-dnd-base64 uri action)))

(defun spacemacs//org-download-setup-dnd ()
  "Prepend lazy `org-download' DND handlers to buffer-local `dnd-protocol-alist'.
Preserves `file://' drag-and-drop priority over Org 9.7+'s buffer-local
handler without eagerly loading `org-download'."
  (unless (or (featurep 'org-download)
              (eq (cdar dnd-protocol-alist) 'spacemacs//org-download-dnd))
    (setq-local dnd-protocol-alist
                `(("^\\(https?\\|ftp\\|file\\|nfs\\):" . spacemacs//org-download-dnd)
                  ("^data:" . spacemacs//org-download-dnd-base64)
                  ,@dnd-protocol-alist))))



(defun spacemacs//surround-drawer ()
  (let ((dname (read-from-minibuffer "" "")))
    (cons (format ":%s:" (upcase (or dname ""))) ":END:")))

(defun spacemacs//surround-code ()
  (let ((dname (read-from-minibuffer "" "")))
    (cons (format "#+BEGIN_SRC %s" (or dname "")) "#+END_SRC")))



(defun spacemacs/org-setup-evil-surround ()
  (add-to-list 'evil-surround-pairs-alist '(?: . spacemacs//surround-drawer))
  (add-to-list 'evil-surround-pairs-alist '(?# . spacemacs//surround-code)))

(defun spacemacs//org-present-start ()
  "Initiate `org-present' mode."
  (org-present-big)
  (org-display-inline-images)
  (org-present-hide-cursor)
  (org-present-read-only)
  ;; Ensure Evil activates the normal-state keymap in `org-present-mode'.
  (when (memq dotspacemacs-editing-style '(vim hybrid))
    (evil-normal-state)))

(defun spacemacs//org-present-end ()
  "Clean up after `org-present' mode exits."
  (unless org-startup-with-inline-images
    (org-remove-inline-images))
  (org-present-show-cursor))

(defun spacemacs//valign-maybe-remove-advice ()
  "Remove global `valign' advices only when no live buffer uses `valign-mode'."
  (unless (or (bound-and-true-p valign-mode)
              (cl-some (lambda (buf)
                         (and (local-variable-p 'valign-mode buf)
                              (buffer-local-value 'valign-mode buf)))
                       (buffer-list)))
    (valign-remove-advice)))

(defun spacemacs//org-appear-setup-evil ()
  "Sync `org-appear' manual trigger hooks with Evil insert/hybrid state."
  (when-let* ((hooks
               (pcase dotspacemacs-editing-style
                 ('vim '(evil-insert-state-entry-hook . evil-insert-state-exit-hook))
                 ('hybrid '(evil-hybrid-state-entry-hook . evil-hybrid-state-exit-hook)))))
    (if org-appear-mode
        (progn
          (add-hook (car hooks) #'org-appear-manual-start nil t)
          (add-hook (cdr hooks) #'org-appear-manual-stop nil t))
      (remove-hook (car hooks) #'org-appear-manual-start t)
      (remove-hook (cdr hooks) #'org-appear-manual-stop t)
      (org-appear-manual-stop))))

(defun spacemacs//org-maybe-activate-evil-insert (&rest _)
  "Switch to evil insert state if the current state is normal.
Useful as an :after advice for commands that insert something
into buffer, but are not Evil-aware (e.g. `org-insert-item')."
  (when (and (member dotspacemacs-editing-style '(vim hybrid))
             (evil-normal-state-p))
    (evil-insert-state)))



(defun spacemacs/org-trello-pull-buffer ()
  (interactive)
  (org-trello-sync-buffer 1))

(defun spacemacs/org-trello-push-buffer ()
  (interactive)
  (org-trello-sync-buffer))

(defun spacemacs/org-trello-pull-card ()
  (interactive)
  (org-trello-sync-card 1))

(defun spacemacs/org-trello-push-card ()
  (interactive)
  (org-trello-sync-card))

(autoload #'org-clock-jump-to-current-clock "org-clock")

(defun spacemacs/org-clock-jump-to-current-clock ()
  (interactive)
  (org-clock-jump-to-current-clock))



(defun spacemacs/org-reveal-advice (&rest _args)
  "Unfold the org headings for a target line.
This can be used to advice functions that might open .org files.

For example: To unfold from a magit diff buffer, evaluate the following:
(advice-add 'magit-diff-visit-file :after #'spacemacs/org-reveal-advice)"
  (when (derived-mode-p 'org-mode)
    (org-reveal)))


;; Based on the suggestion here:
;; https://orgmode.org/manual/Breaking-Down-Tasks.html
(defun spacemacs/org-summary-todo-naive-auto (_n-done n-not-done)
  "Switch entry to DONE when all subentries are done, to TODO otherwise.
In files whose own keywords don't include DONE or TODO, use the first
keyword of the same kind instead."
  (if (= n-not-done 0)
      (org-todo (if (member "DONE" org-done-keywords)
                    "DONE"
                  (car org-done-keywords)))
    (let ((was-done (org-entry-is-done-p)))
      (org-todo (if (member "TODO" org-not-done-keywords)
                    "TODO"
                  (car org-not-done-keywords)))
      ;; When a repeating subentry goes back to its TODO state, logging is off
      ;; and `org-todo' keeps the CLOSED timestamp it added a moment before.
      ;; Check the state, because a blocked change fails silently.
      (when (and was-done (org-entry-is-todo-p))
        (org-add-planning-info nil nil 'closed)))))

(defun spacemacs/org-summary-todo-semiauto (_n-done n-not-done)
  "Prompt to change entry state when the state of the subentries imply it."
  (and (org-get-todo-state) ;; Don't force a todo state if there is none yet
       ;; If either it is in a todo state but should be in a done state
       (if (or (and (org-entry-is-todo-p) (= n-not-done 0))
               ;; or it is in a done state and should be in a todo state
               (and (org-entry-is-done-p) (> n-not-done 0)))
           ;; then prompt to change the state
           (org-todo))))




(defun spacemacs/with-save-excursion (orig-fun &rest args)
  "Execute the given function with save excursion."
  (save-excursion
    (apply orig-fun args)))
