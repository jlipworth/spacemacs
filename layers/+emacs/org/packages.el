;;; packages.el --- Org Layer packages File for Spacemacs  -*- lexical-binding: t; -*-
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


(defconst org-packages
  '(
    company
    company-emoji
    emoji-cheat-sheet-plus
    evil-org
    evil-surround
    gnuplot
    (helm-org-rifle :toggle (configuration-layer/layer-used-p 'helm)
                    :location (recipe :fetcher github
                                      :repo "jlipworth/org-rifle"
                                      :commit "ae59592f48341508c115d64bd3f1f0857f7c9717"))
    htmlize
    ;; `ob' and `org-agenda' are part of `org'; `org-expiry' is provided by `org-contrib'.
    (ob :location built-in)
    (ob-mermaid :toggle org-enable-mermaid-support)
    (org :location elpa)
    (org-agenda :location built-in)
    (org-alert  :toggle org-enable-notifications)
    (org-contacts :toggle org-enable-org-contacts-support)
    org-contrib
    (org-vcard :toggle org-enable-org-contacts-support)
    (org-brain :toggle org-enable-org-brain-support)
    (org-expiry :location built-in :requires org-contrib)
    (org-journal :toggle org-enable-org-journal-support)
    org-download
    (org-jira :toggle org-enable-jira-support)
    org-mime
    (org-modern :toggle org-enable-modern-support)
    org-superstar
    org-pomodoro
    org-present
    org-cliplink
    org-rich-yank
    (org-project-capture :requires projectile)
    (org-projectile :requires projectile)
    (ox-epub :toggle org-enable-epub-support)
    (ox-twbs :toggle org-enable-bootstrap-support)
    (ox-gfm :toggle org-enable-github-support)
    (org-re-reveal :toggle org-enable-reveal-js-support)
    persp-mode
    (ox-hugo :toggle org-enable-hugo-support)
    (ox-jira :toggle org-enable-jira-support)
    (org-trello :toggle org-enable-trello-support)
    (org-sticky-header :toggle org-enable-sticky-header
                       :location (recipe :fetcher github
                                         :repo "jlipworth/org-sticky-header"
                                         :commit "76212289c66ecbc3a9dba1186e9c408791c6a062"))
    (verb :toggle org-enable-verb-support)
    (org-roam :toggle org-enable-roam-support)
    (org-roam-ui :toggle org-enable-roam-ui)
    (valign :toggle org-enable-valign
            :location (recipe :fetcher github
                              :repo "jlipworth/valign"
                              :commit "3197d44dca3a4517d05a9c3ff10febb69e3664d2"))
    (org-appear :toggle org-enable-appear-support)
    (org-sidebar :toggle org-enable-sidebar-support)
    (org-transclusion :toggle org-enable-transclusion-support)
    helm
    (ox-asciidoc :toggle org-enable-asciidoc-support)))

(defun org/post-init-company ()
  ;; Exclude C/IDE tag backends (`company-etags', `company-semantic',
  ;; `company-dabbrev-code', `company-gtags', `company-keywords') from
  ;; `org-mode' so opening an Org buffer does not eagerly load `etags'/`xref'/
  ;; `project'/`semantic'.
  (defvar company-backends-org-mode-raw '(company-files company-dabbrev))
  (setq company-backends-org-mode-raw
        (cl-remove '(company-semantic company-dabbrev-code company-gtags
                                      company-etags company-keywords)
                   company-backends-org-mode-raw :test #'equal))
  (spacemacs|add-company-backends :backends company-capf :modes org-mode))

(defun org/post-init-company-emoji ()
  (spacemacs|add-company-backends :backends company-emoji :modes org-mode))

(defun org/post-init-emoji-cheat-sheet-plus ()
  (add-hook 'org-mode-hook 'spacemacs/delay-emoji-cheat-sheet-hook))

(defun org/init-evil-org ()
  (use-package evil-org
    :defer t
    :init
    (add-hook 'org-mode-hook #'evil-org-mode)
    (setq evil-org-use-additional-insert t
          evil-org-key-theme `(textobjects
                               navigation
                               additional
                               ,@(when org-want-todo-bindings '(todo))))
    :config
    (spacemacs|hide-lighter evil-org-mode)))

(defun org/post-init-evil-surround ()
  (with-eval-after-load 'evil-surround
    (add-hook 'org-mode-hook #'spacemacs/org-setup-evil-surround)))

(defun org/init-gnuplot ()
  (use-package gnuplot
    :defer t
    :init (spacemacs/set-leader-keys-for-major-mode 'org-mode
            "tp" 'org-plot/gnuplot)))

(defun org/init-helm-org-rifle ()
  (use-package helm-org-rifle
    :defer t
    :init (spacemacs/set-leader-keys "ao/" 'helm-org-rifle)))

(defun org/init-htmlize ()
  (use-package htmlize
    :defer t))

(defun org/init-ob ()
  (use-package ob
    :defer t
    :init
    (advice-add 'org-babel-get-src-block-info :before
                #'spacemacs//org-babel-get-src-block-info-advice)
    (advice-add 'org-babel-execute-src-block :before
                #'spacemacs//org-babel-execute-src-block-advice)
    ;; Fix redisplay of inline images after a code block evaluation.
    (add-hook 'org-babel-after-execute-hook 'spacemacs/ob-fix-inline-images)))

(defun org/init-ob-mermaid ()
  (use-package ob-mermaid
    :defer t
    :init
    (spacemacs|use-package-add-hook org
      :post-config (add-to-list 'org-babel-load-languages '(mermaid . t)))
    ;; `mermaid-mode' redefines `org-babel-execute:mermaid' with fewer header
    ;; arguments, so (re)load `ob-mermaid' after it, whichever came first.
    (with-eval-after-load 'mermaid-mode
      (load "ob-mermaid" nil t))))

(defun org/init-org ()
  (use-package org
    :defer t
    :commands (orgtbl-mode)
    :init
    (setq org-clock-persist-file (concat spacemacs-cache-directory
                                         "org-clock-save.el")
          org-id-locations-file (concat spacemacs-cache-directory
                                        ".org-id-locations")
          org-persist-directory (concat spacemacs-cache-directory
                                        "org-persist/")
          org-publish-timestamp-directory (concat spacemacs-cache-directory
                                                  ".org-timestamps/")
          org-directory "~/org" ;; needs to be defined for `org-default-notes-file'
          org-default-notes-file (expand-file-name "notes.org" org-directory)
          org-log-done 'time
          org-latex-prefer-user-labels t
          org-image-actual-width nil
          org-src-tab-acts-natively t)

    ;; `org-read-date' pops up the Calendar buffer but it is not usually useful
    ;; to switch to it.
    (with-eval-after-load 'calendar
      (cl-pushnew (regexp-quote calendar-buffer)
                  spacemacs-useless-buffers-regexp
                  :test #'equal))

    (when-let* ((fn (pcase org-todo-dependencies-strategy
                      ('naive-auto #'spacemacs/org-summary-todo-naive-auto)
                      ('semiauto #'spacemacs/org-summary-todo-semiauto))))
      (setq org-enforce-todo-dependencies t)
      (add-hook 'org-after-todo-statistics-hook fn))

    (with-eval-after-load 'org-indent
      (spacemacs|hide-lighter org-indent-mode))

    ;; Follow the confirm and abort conventions
    (with-eval-after-load 'org-capture
      (spacemacs/set-leader-keys-for-minor-mode 'org-capture-mode
        dotspacemacs-major-mode-leader-key 'org-capture-finalize
        "a" 'org-capture-kill
        "c" 'org-capture-finalize
        "k" 'org-capture-kill
        "r" 'org-capture-refile)
      ;; Normalize Evil keymaps on capture entry so minor-mode leader keys
      ;; are active immediately without entering insert state first.
      (add-hook 'org-capture-mode-hook #'evil-normalize-keymaps))

    (with-eval-after-load 'org-src
      (spacemacs/set-leader-keys-for-minor-mode 'org-src-mode
        dotspacemacs-major-mode-leader-key 'org-edit-src-exit
        "c" 'org-edit-src-exit
        "a" 'org-edit-src-abort
        "k" 'org-edit-src-abort)
      ;; We add this key mapping because an Emacs user can change
      ;; `dotspacemacs-major-mode-emacs-leader-key' to `C-c' and the key binding
      ;; C-c ' is shadowed by `spacemacs/default-pop-shell', effectively making
      ;; the Emacs user unable to exit src block editing.
      (when (spacemacs//acceptable-leader-p dotspacemacs-major-mode-emacs-leader-key)
        (define-key org-src-mode-map
                    (kbd (concat dotspacemacs-major-mode-emacs-leader-key " '"))
                    'org-edit-src-exit)))

    (let ((dir (configuration-layer/get-layer-local-dir 'org)))
      (setq org-export-async-init-file (concat dir "org-async-init.el")))

    (dolist (prefix `(
                      ("mb" . "babel")
                      ("mC" . ,(org-clocks-prefix))
                      ("md" . "dates")
                      ("me" . "export")
                      ("mf" . "feeds")
                      ("mi" . "insert")
                      ("mm" . "more")
                      ("ms" . "trees/subtrees")
                      ("mT" . "toggles")
                      ("mt" . "tables")
                      ("mtd" . "delete")
                      ("mti" . "insert")
                      ("mtt" . "toggle")
                      ("mx" . "text")))

      (spacemacs/declare-prefix-for-mode 'org-mode (car prefix) (cdr prefix)))
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "'" 'org-edit-special
      "c" 'org-capture

      ;; Clock
      ;; These keybindings should match those under the "aoC" prefix (below)
      "Cc" 'org-clock-cancel
      "Cd" 'org-clock-display
      "Ce" 'org-evaluate-time-range
      "Cg" 'org-clock-goto
      "Ci" 'org-clock-in
      "CI" 'org-clock-in-last
      "Cj" 'spacemacs/org-clock-jump-to-current-clock
      "Co" 'org-clock-out
      "CR" 'org-clock-report
      "Cr" 'org-resolve-clocks

      "dd" 'org-deadline
      "ds" 'org-schedule
      "dt" 'org-time-stamp
      "dT" 'org-time-stamp-inactive
      "ee" 'org-export-dispatch
      "fi" 'org-feed-goto-inbox
      "fu" 'org-feed-update-all

      "a" 'org-agenda
      "[" 'org-agenda-file-to-front
      "]" 'org-remove-file

      "p" 'org-priority

      "Tc" 'org-toggle-checkbox
      "Te" 'org-toggle-pretty-entities
      "Ti" 'org-toggle-inline-images
      "Tn" 'org-num-mode
      "Tl" 'org-toggle-link-display
      "Tt" 'org-show-todo-tree
      "TT" 'org-todo
      "TV" 'space-doc-mode
      "Tx" 'org-latex-preview

      ;; More cycling options (timestamps, headlines, items, properties)
      "L" 'org-shiftright
      "H" 'org-shiftleft
      "J" 'org-shiftdown
      "K" 'org-shiftup

      ;; Change between TODO sets
      "C-S-l" 'org-shiftcontrolright
      "C-S-h" 'org-shiftcontrolleft
      "C-S-j" 'org-shiftcontroldown
      "C-S-k" 'org-shiftcontrolup

      ;; Subtree editing
      "sa" 'org-toggle-archive-tag
      "sA" 'org-archive-subtree-default
      "sb" 'org-tree-to-indirect-buffer
      "sd" 'org-cut-subtree
      "sy" 'org-copy-subtree
      "sp" 'org-paste-subtree
      "sh" 'org-promote-subtree
      "sj" 'org-move-subtree-down
      "sk" 'org-move-subtree-up
      "sl" 'org-demote-subtree
      "sn" 'org-narrow-to-subtree
      "sw" 'widen
      "sr" 'org-refile
      "ss" 'org-sparse-tree
      "sS" 'org-sort

      ;; tables
      "ta" 'org-table-align
      "tb" 'org-table-blank-field
      "tc" 'org-table-convert
      "tdc" 'org-table-delete-column
      "tdr" 'org-table-kill-row
      "te" 'org-table-eval-formula
      "tE" 'org-table-export
      "tf" 'org-table-field-info
      "th" 'org-table-previous-field
      "tH" 'org-table-move-column-left
      "tic" 'org-table-insert-column
      "tih" 'org-table-insert-hline
      "tiH" 'org-table-hline-and-move
      "tir" 'org-table-insert-row
      "tI" 'org-table-import
      "tj" 'org-table-next-row
      "tJ" 'org-table-move-row-down
      "tK" 'org-table-move-row-up
      "tl" 'org-table-next-field
      "tL" 'org-table-move-column-right
      "tn" 'org-table-create
      "tN" 'org-table-create-with-table.el
      "tr" 'org-table-recalculate
      "tR" 'org-table-recalculate-buffer-tables
      "ts" 'org-table-sort-lines
      "ttf" 'org-table-toggle-formula-debugger
      "tto" 'org-table-toggle-coordinate-overlays
      "tw" 'org-table-wrap-region

      ;; Source blocks / org-babel
      "bp"     'org-babel-previous-src-block
      "bn"     'org-babel-next-src-block
      "be"     'org-babel-execute-maybe
      "bo"     'org-babel-open-src-block-result
      "bv"     'org-babel-expand-src-block
      "bu"     'org-babel-goto-src-block-head
      "bg"     'org-babel-goto-named-src-block
      "br"     'org-babel-goto-named-result
      "bb"     'org-babel-execute-buffer
      "bs"     'org-babel-execute-subtree
      "bd"     'org-babel-demarcate-block
      "bt"     'org-babel-tangle
      "bf"     'org-babel-tangle-file
      "bc"     'org-babel-check-src-block
      "bj"     'org-babel-insert-header-arg
      "bl"     'org-babel-load-in-session
      "bi"     'org-babel-lob-ingest
      "bI"     'org-babel-view-src-block-info
      "bz"     'org-babel-switch-to-session
      "bZ"     'org-babel-switch-to-session-with-code
      "ba"     'org-babel-sha1-hash
      "bx"     'org-babel-do-key-sequence-in-edit-buffer
      "b."     'spacemacs/org-babel-transient-state/body
      ;; Multi-purpose keys
      (or dotspacemacs-major-mode-leader-key ",") 'org-ctrl-c-ctrl-c
      "*" 'org-ctrl-c-star
      "-" 'org-ctrl-c-minus
      "#" 'org-update-statistics-cookies
      "RET"   'org-ctrl-c-ret
      "M-RET" 'org-meta-return
      ;; attachments
      "A" 'org-attach
      ;; insertion
      "ib" 'org-insert-structure-template
      "id" 'org-insert-drawer
      "ie" 'org-set-effort
      "if" 'org-footnote-new
      "ih" 'org-insert-heading
      "iH" 'org-insert-heading-after-current
      "ii" 'org-insert-item
      "iK" 'spacemacs/insert-keybinding-org
      "il" 'org-insert-link
      "in" 'org-add-note
      "ip" 'org-set-property
      "is" 'org-insert-subheading
      "it" 'org-set-tags-command
      ;; region manipulation
      "xb" (spacemacs|org-emphasize spacemacs/org-bold ?*)
      "xc" (spacemacs|org-emphasize spacemacs/org-code ?~)
      "xi" (spacemacs|org-emphasize spacemacs/org-italic ?/)
      "xo" 'org-open-at-point
      "xr" (spacemacs|org-emphasize spacemacs/org-clear ? )
      "xs" (spacemacs|org-emphasize spacemacs/org-strike-through ?+)
      "xu" (spacemacs|org-emphasize spacemacs/org-underline ?_)
      "xv" (spacemacs|org-emphasize spacemacs/org-verbatim ?=))

    ;; Add global evil-leader mappings. Used to access org-agenda
    ;; functionalities – and a few others commands – from any other mode.
    (spacemacs/declare-prefix
      "ao"  "org"
      "aof" "feeds"
      "aoC" (org-clocks-prefix))
    ;; org-agenda
    (unless (configuration-layer/package-used-p 'helm-org-rifle)
      (spacemacs/set-leader-keys "ao/" 'org-occur-in-agenda-files))
    (spacemacs/set-leader-keys
      "ao#" 'org-agenda-list-stuck-projects
      "aoa" 'org-agenda-list
      "aoo" 'org-agenda
      "aoc" 'org-capture
      "aoe" 'org-store-agenda-views
      "aofi" 'org-feed-goto-inbox
      "aofu" 'org-feed-update-all

      ;; Clock
      ;; These keybindings should match those under the "mC" prefix (above)
      "aoCc" 'org-clock-cancel
      "aoCg" 'org-clock-goto
      "aoCi" 'org-clock-in
      "aoCI" 'org-clock-in-last
      "aoCj" 'spacemacs/org-clock-jump-to-current-clock
      "aoCo" 'org-clock-out
      "aoCr" 'org-resolve-clocks

      "aol" 'org-store-link
      "aom" 'org-tags-view
      "aos" 'org-search-view
      "aot" 'org-todo-list
      ;; SPC C- capture/colors
      "Cc" 'org-capture)

    (define-key global-map "\C-cl" 'org-store-link)
    (define-key global-map "\C-ca" 'org-agenda)
    (define-key global-map "\C-cc" 'org-capture)
    :config
    (spacemacs/set-leader-keys-for-minor-mode 'spacemacs//org-note-mode
      dotspacemacs-major-mode-leader-key 'org-ctrl-c-ctrl-c
      "c" 'org-ctrl-c-ctrl-c
      "k" 'org-kill-note-or-show-branches)
    (add-hook 'org-log-buffer-setup-hook 'spacemacs//org-note-mode)

    ;; Defer heavy default `ol-*' link modules (e.g. `ol-gnus', `ol-eww',
    ;; `ol-docview'), `oc-basic' citation activation, and 0-image startup
    ;; `org-link-preview-region' scans until actually needed.
    (spacemacs//org-setup-lazy-link-modules)
    (advice-add 'org-set-font-lock-defaults :around
                #'spacemacs//org-defer-cite-processor-during-font-lock)
    (advice-add 'org-cite-activate :around
                #'spacemacs//org-cite-activate-lazy)
    (when (fboundp 'org-link-preview-region)
      (advice-add 'org-link-preview-region :around
                  #'spacemacs//org-link-preview-region-fast-skip))

    ;; Activate evil insert state after these commands.
    (dolist (fn '(org-insert-drawer
                  org-insert-heading
                  org-insert-item
                  org-insert-structure-template))
      (advice-add fn :after #'spacemacs//org-maybe-activate-evil-insert))

    ;; Evilify the calendar tool on C-c .
    (unless (eq 'emacs dotspacemacs-editing-style)
      (define-key org-read-date-minibuffer-local-map (kbd "M-h") #'org-calendar-backward-day)
      (define-key org-read-date-minibuffer-local-map (kbd "M-l") #'org-calendar-forward-day)
      (define-key org-read-date-minibuffer-local-map (kbd "M-k") #'org-calendar-backward-week)
      (define-key org-read-date-minibuffer-local-map (kbd "M-j") #'org-calendar-forward-week)
      (define-key org-read-date-minibuffer-local-map (kbd "M-H") #'org-calendar-backward-month)
      (define-key org-read-date-minibuffer-local-map (kbd "M-L") #'org-calendar-forward-month)
      (define-key org-read-date-minibuffer-local-map (kbd "M-K") #'org-calendar-backward-year)
      (define-key org-read-date-minibuffer-local-map (kbd "M-J") #'org-calendar-forward-year))

    (spacemacs|define-transient-state org-babel
      :title "Org Babel Transient state"
      :doc "
[_j_/_k_] navigate src blocks         [_e_] execute src block
[_g_]^^   goto named block            [_'_] edit src block
[_z_]^^   recenter screen             [_q_] quit"
      :bindings
      ("q" nil :exit t)
      ("j" org-babel-next-src-block)
      ("k" org-babel-previous-src-block)
      ("g" org-babel-goto-named-src-block)
      ("z" recenter-top-bottom)
      ("e" org-babel-execute-maybe)
      ("'" org-edit-special :exit t))

    (evilified-state-evilify-map org-lint--report-mode-map
      :mode org-lint--report-mode
      :eval-after-load org-lint)))

(defun org/init-org-agenda ()
  (use-package org-agenda
    :defer t
    :init
    (setq org-agenda-restore-windows-after-quit t)
    (dolist (prefix `(("mC" . ,(org-clocks-prefix))
                      ("md" . "dates")
                      ("mi" . "insert")
                      ("ms" . "trees/subtrees")))
      (spacemacs/declare-prefix-for-mode 'org-agenda-mode
        (car prefix) (cdr prefix)))
    (spacemacs/set-leader-keys-for-major-mode 'org-agenda-mode
      (or dotspacemacs-major-mode-leader-key ",") 'org-agenda-ctrl-c-ctrl-c
      "a" 'org-agenda
      "c" 'org-agenda-capture
      "Cc" 'org-agenda-clock-cancel
      "Ci" 'org-agenda-clock-in
      "Co" 'org-agenda-clock-out
      "Cj" 'org-agenda-clock-goto
      "dd" 'org-agenda-deadline
      "ds" 'org-agenda-schedule
      "ie" 'org-agenda-set-effort
      "ip" 'org-agenda-set-property
      "iP" 'org-agenda-priority
      "it" 'org-agenda-set-tags
      "sr" 'org-agenda-refile
      "TT" 'org-agenda-todo)
    :config
    (spacemacs|define-transient-state org-agenda
      :title "Org-agenda transient state"
      :on-enter (setq which-key-inhibit t)
      :on-exit (setq which-key-inhibit nil)
      :evil-leader-for-mode (org-agenda-mode . ".")
      :foreign-keys run
      :doc
      "
Headline^^            Visit entry^^               Filter^^                    Date^^                  Toggle mode^^        View^^             Clock^^        Other^^
--------^^---------   -----------^^------------   ------^^-----------------   ----^^-------------     -----------^^------  ----^^---------    -----^^------  -----^^-----------
[_ht_] set status     [_SPC_] in other window     [_ft_] by tag               [_ds_] schedule         [_tf_] follow        [_vd_] day         [_cI_] in      [_gr_] reload
[_hk_] kill           [_TAB_] & go to location    [_fc_] by category          [_dS_] un-schedule      [_tl_] log           [_vw_] week        [_cO_] out     [_._]  go to today
[_hr_] refile         [_RET_] & del other windows [_fh_] by top headline      [_dd_] set deadline     [_ta_] archive       [_vt_] fortnight   [_cq_] cancel  [_gd_] go to date
[_hA_] archive        [_o_]   link                [_fx_] by regexp            [_dD_] remove deadline  [_tr_] clock report  [_vm_] month       [_cj_] jump    ^^
[_h:_] set tags       ^^                          [_fd_] delete all filters   [_dt_] timestamp        [_ti_] clock issues  [_vy_] year        ^^             ^^
[_hp_] set priority   ^^                          ^^                          [_+_]  do later         [_td_] diaries       [_vn_] next span   ^^             ^^
^^                    ^^                          ^^                          [_-_]  do earlier       ^^                   [_vp_] prev span   ^^             ^^
^^                    ^^                          ^^                          ^^                      ^^                   [_vr_] reset       ^^             ^^
[_q_] quit
"
      :bindings
      ;; Entry
      ("h:" org-agenda-set-tags)
      ("hA" org-agenda-archive-default)
      ("hk" org-agenda-kill)
      ("hp" org-agenda-priority)
      ("hr" org-agenda-refile)
      ("ht" org-agenda-todo)

      ;; Visit entry
      ("SPC" org-agenda-show-and-scroll-up)
      ("<tab>" org-agenda-goto :exit t)
      ("TAB" org-agenda-goto :exit t)
      ("RET" org-agenda-switch-to :exit t)
      ("o"   link-hint-open-link :exit t)

      ;; Date
      ("+" org-agenda-do-date-later)
      ("-" org-agenda-do-date-earlier)
      ("dd" org-agenda-deadline)
      ("dD" spacemacs//org-agenda-remove-deadline)
      ("ds" org-agenda-schedule)
      ("dS" spacemacs//org-agenda-remove-schedule)
      ("dt" org-agenda-date-prompt)

      ;; View
      ("vd" org-agenda-day-view)
      ("vm" org-agenda-month-view)
      ("vn" org-agenda-later)
      ("vp" org-agenda-earlier)
      ("vr" org-agenda-reset-view)
      ("vt" org-agenda-fortnight-view)
      ("vw" org-agenda-week-view)
      ("vy" org-agenda-year-view)

      ;; Toggle mode
      ("ta" org-agenda-archives-mode)
      ("td" org-agenda-toggle-diary)
      ("tf" org-agenda-follow-mode)
      ("ti" org-agenda-show-clocking-issues)
      ("tl" org-agenda-log-mode)
      ("tr" org-agenda-clockreport-mode)

      ;; Filter
      ("fc" org-agenda-filter-by-category)
      ("fd" org-agenda-filter-remove-all)
      ("fh" org-agenda-filter-by-top-headline)
      ("ft" org-agenda-filter-by-tag)
      ("fx" org-agenda-filter-by-regexp)

      ;; Clock
      ("cI" org-agenda-clock-in :exit t)
      ("cj" org-agenda-clock-goto :exit t)
      ("cO" org-agenda-clock-out)
      ("cq" org-agenda-clock-cancel)

      ;; Other
      ("q" nil :exit t)
      ("gr" org-agenda-redo)
      ("." org-agenda-goto-today)
      ("gd" org-agenda-goto-date))
    (add-to-list 'org-modules 'org-habit)
    (require 'org-habit nil t)
    (evilified-state-evilify-map org-agenda-mode-map
      :mode org-agenda-mode
      :pre-bindings
      ;; Remove some key bindings that cannot be evilified.  These commands are
      ;; bound to other keys, below.
      ;;
      ;; `org-agenda-filter-remove-all' is not bound (`org-agenda-set-tags' is
      ;; bound to ":", which is mapped to "|")
      ;;
      ;; `org-agenda-filter-by-tag' is not bound, but "\\" is bound to
      ;; `org-agenda-filter' instead, which is a good enough substitute.
      (kbd "C-n") nil                   ;`org-agenda-next-line'
      "G" nil                           ;`org-agenda-toggle-time-grid'
      "|" nil                           ;`org-agenda-filter-remove-all'
      "\\" nil                          ;`org-agenda-filter-by-tag'
      :bindings
      "j" 'org-agenda-next-line
      "k" 'org-agenda-previous-line
      "K" nil
      ;; C-h should not be rebound by evilification so we unshadow it manually
      ;; TODO add the rule in auto-evilification to ignore C-h (like we do
      ;; with C-g)
      (kbd "C-h") nil
      (kbd "M-j") 'org-agenda-next-item
      (kbd "M-k") 'org-agenda-previous-item
      (kbd "M-h") 'org-agenda-earlier
      (kbd "M-l") 'org-agenda-later
      (kbd "gd") 'org-agenda-toggle-time-grid
      (kbd "gr") 'org-agenda-redo
      (kbd "M-RET") 'org-agenda-show-and-scroll-up
      (kbd "M-SPC") 'spacemacs/org-agenda-transient-state/body
      (kbd "s-M-SPC") 'spacemacs/org-agenda-transient-state/body)))

(defun org/init-org-alert ()
  (use-package org-alert
    :defer t
    :init
    (when org-start-notification-daemon-on-startup
      (spacemacs/defer-until-after-user-config #'org-alert-enable))
    :commands (org-alert-check org-alert-enable org-alert-disable)))

(defun org/init-org-brain ()
  (use-package org-brain
    :defer t
    :init
    (spacemacs/declare-prefix "aoB" "org-brain")
    (spacemacs/set-leader-keys
      "aoBv" 'org-brain-visualize
      "aoBa" 'org-brain-agenda)
    (spacemacs/declare-prefix-for-mode 'org-mode "mB" "org-brain")
    (spacemacs/declare-prefix-for-mode 'org-mode "mBa" "add")
    (spacemacs/declare-prefix-for-mode 'org-mode "mBg" "goto")
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "Bv" 'org-brain-visualize
      "Bac" 'org-brain-add-child
      "Bah" 'org-brain-add-child-headline
      "Bap" 'org-brain-add-parent
      "Bar" 'org-brain-add-resource
      "Baf" 'org-brain-add-friendship
      "Bgg" 'org-brain-goto
      "Bgc" 'org-brain-goto-child
      "Bgp" 'org-brain-goto-parent
      "Bgf" 'org-brain-goto-friend
      "BR"  'org-brain-refile
      "Bx"  'org-brain-delete-entry)
    (evil-set-initial-state 'org-brain-visualize-mode 'emacs)
    (when (memq dotspacemacs-editing-style '(vim hybrid))
      (with-eval-after-load 'org-brain
        (define-key org-brain-visualize-mode-map (kbd "SPC") 'spacemacs-cmds)))))

(defun org/init-org-expiry ()
  (use-package org-expiry
    :commands (org-expiry-insinuate
               org-expiry-deinsinuate
               org-expiry-insert-created
               org-expiry-insert-expiry
               org-expiry-add-keyword
               org-expiry-archive-subtree
               org-expiry-process-entry
               org-expiry-process-entries)))

(defun org/init-org-download ()
  (use-package org-download
    :commands (org-download-enable
               org-download-dnd
               org-download-dnd-base64
               org-download-yank
               org-download-screenshot)
    :init
    ;; Register lightweight drag-and-drop dispatchers instead of hooking
    ;; `org-download-enable' on `org-mode-hook', so `org-download' (and its
    ;; `url-http'/`async'/`org-attach' dependency chain) stays unloaded until
    ;; drag-and-drop or a download command is actually used.
    (unless (rassq 'spacemacs//org-download-dnd (default-value 'dnd-protocol-alist))
      (setq-default dnd-protocol-alist
                    `(("^\\(https?\\|ftp\\|file\\|nfs\\):" . spacemacs//org-download-dnd)
                      ("^data:" . spacemacs//org-download-dnd-base64)
                      ,@(default-value 'dnd-protocol-alist))))
    (add-hook 'org-mode-hook #'spacemacs//org-download-setup-dnd)
    (spacemacs/declare-prefix-for-mode 'org-mode "miD" "download")
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "iDy" 'org-download-yank
      "iDs" 'org-download-screenshot)
    :config
    (remove-hook 'org-mode-hook #'spacemacs//org-download-setup-dnd)
    (setq-default dnd-protocol-alist
                  (rassq-delete-all 'spacemacs//org-download-dnd
                                    (rassq-delete-all 'spacemacs//org-download-dnd-base64
                                                      (default-value 'dnd-protocol-alist))))
    (when (local-variable-p 'dnd-protocol-alist)
      (setq dnd-protocol-alist
            (rassq-delete-all 'spacemacs//org-download-dnd
                              (rassq-delete-all 'spacemacs//org-download-dnd-base64
                                                dnd-protocol-alist))))))

(defun org/init-org-jira ()
  (use-package org-jira
    :defer t
    :init
    (let ((prefixes '((""  . "jira")
                      ("p" . "projects")
                      ("i" . "issues")
                      ("s" . "subtasks")
                      ("c" . "comments")
                      ("t" . "todos")))
          (bindings '(("pg" . org-jira-get-projects)
                      ("ib" . org-jira-browse-issue)
                      ("ig" . org-jira-get-issues)
                      ("ih" . org-jira-get-issues-headonly)
                      ("if" . org-jira-get-issues-from-filter-headonly)
                      ("iu" . org-jira-update-issue)
                      ("iw" . org-jira-progress-issue)
                      ("ir" . org-jira-refresh-issue)
                      ("ic" . org-jira-create-issue)
                      ("iy" . org-jira-copy-current-issue-key)
                      ("sc" . org-jira-create-subtask)
                      ("sg" . org-jira-get-subtasks)
                      ("cu" . org-jira-update-comment)
                      ("tj" . org-jira-todo-to-jira))))
      (dolist (p prefixes)
        (spacemacs/declare-prefix (concat "aoJ" (car p)) (cdr p))
        (spacemacs/declare-prefix-for-mode 'org-mode (concat "mmj" (car p)) (cdr p)))
      (dolist (b bindings)
        (spacemacs/set-leader-keys (concat "aoJ" (car b)) (cdr b))
        (spacemacs/set-leader-keys-for-major-mode 'org-mode (concat "mj" (car b)) (cdr b))))))

(defun org/init-org-mime ()
  (use-package org-mime
    :defer t
    :init
    (spacemacs/set-leader-keys-for-major-mode 'message-mode
      "em" 'org-mime-htmlize)
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "em" 'org-mime-org-buffer-htmlize
      "es" 'org-mime-org-subtree-htmlize)))

(defun org/init-org-modern ()
  (use-package org-modern
    :after org
    :init
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "Tm" 'org-modern-mode
      "TM" 'global-org-modern-mode)
    ;; Both style tables, and together they misalign the separator rows.
    (when (and org-enable-valign (not (boundp 'org-modern-table)))
      (setq org-modern-table nil))
    :config
    (global-org-modern-mode)))

(defun org/post-init-org-superstar ()
  ;; `org-modern' already styles headings and list bullets; avoid double
  ;; font-lock work and visual conflicts with `org-superstar-mode'.
  (when org-enable-modern-support
    (remove-hook 'org-mode-hook 'org-superstar-mode)))

(defun org/init-org-pomodoro ()
  (use-package org-pomodoro
    :defer t
    :init
    (when (spacemacs/system-is-mac)
      (setq org-pomodoro-audio-player "/usr/bin/afplay"))
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "Cp" 'org-pomodoro)
    (spacemacs/set-leader-keys-for-major-mode 'org-agenda-mode
      "Cp" 'org-pomodoro)))

(defun org/init-org-present ()
  (use-package org-present
    :defer t
    :init
    (add-hook 'org-present-mode-hook #'spacemacs//org-present-start)
    (add-hook 'org-present-mode-quit-hook #'spacemacs//org-present-end)
    :config
    (evil-define-key 'normal org-present-mode-keymap
      "h"             'org-present-prev
      (kbd "<left>")  'org-present-prev
      "l"             'org-present-next
      (kbd "<right>") 'org-present-next
      "q"             'org-present-quit)))

(defun org/init-org-cliplink ()
  (use-package org-cliplink
    :defer t
    :init
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "iL" 'org-cliplink)))

(defun org/init-org-rich-yank ()
  (use-package org-rich-yank
    :defer t
    :commands (org-rich-yank)
    :init
    (advice-add 'kill-new :after #'spacemacs//org-rich-yank-record-kill)
    (advice-add 'kill-append :after #'spacemacs//org-rich-yank-record-kill)
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      ;; ir = "insert rich"
      "ir" 'org-rich-yank)
    :config
    (advice-remove 'kill-new #'spacemacs//org-rich-yank-record-kill)
    (advice-remove 'kill-append #'spacemacs//org-rich-yank-record-kill)
    (when (buffer-live-p spacemacs--org-rich-yank-last-buffer)
      (with-current-buffer spacemacs--org-rich-yank-last-buffer
        (save-excursion
          (when spacemacs--org-rich-yank-last-point
            (goto-char (min spacemacs--org-rich-yank-last-point (point-max))))
          (setq org-rich-yank--buffer (current-buffer)
                org-rich-yank--lang (org-rich-yank--get-lang)))))
    (advice-add 'org-rich-yank--treat-as-image :around
                #'spacemacs//org-rich-yank-treat-as-image-advice)))

(defun org/init-org-project-capture ()
  (use-package org-project-capture
    :defer t
    :init
    (spacemacs/set-leader-keys
      "aop" 'spacemacs/org-project-capture-capture
      "po" 'spacemacs/org-project-capture-goto-todos)
    :config
    (if (and (stringp org-project-capture-projects-file)
             (file-name-absolute-p org-project-capture-projects-file))
        (progn
          (push (org-project-capture-project-todo-entry :empty-lines 1)
                org-capture-templates)
          (org-project-capture-single-file))
      (setq org-project-capture-per-project-filepath org-project-capture-projects-file)
      (org-project-capture-per-project))))

(defun org/init-org-projectile ()
  (use-package org-projectile
    :after org-project-capture ; backend for projectile after org-project-capture
    :config
    (setq org-project-capture-default-backend
          (make-instance 'org-project-capture-projectile-backend))))

(defun org/init-ox-epub ()
  (use-package ox-epub :after ox))

(defun org/init-ox-twbs ()
  (use-package ox-twbs :after ox))

(defun org/init-ox-gfm ()
  (use-package ox-gfm :after ox))

(defun org/init-org-re-reveal ()
  (use-package org-re-reveal :after ox))

(defun org/post-init-persp-mode ()
  (spacemacs|define-custom-layout "@Org"
    :binding "o"
    :body
    (let ((agenda-files (org-agenda-files)))
      (if agenda-files
          (progn
            (find-file (or org-persp-startup-org-file (car agenda-files)))
            (when org-persp-startup-with-agenda
              (org-agenda nil org-persp-startup-with-agenda)))
        (user-error "Error: No agenda files configured, nothing to display.")))))

(defun org/init-org-contacts ()
  (use-package org-contacts
    :after org-agenda
    :init
    (spacemacs/set-leader-keys-for-major-mode 'org-agenda-mode
      "Cf" 'org-contacts-find-file)
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "Cf" 'org-contacts-find-file)
    (spacemacs/set-leader-keys
      "aoCf" 'org-contacts-find-file)))

(defun org/init-org-contrib ()
  (use-package org-contrib
    :defer t))

(defun org/init-org-vcard ()
  (use-package org-vcard
    :defer t))

(defun org/init-org-journal ()
  (use-package org-journal
    :defer t
    :commands (org-journal-new-entry org-journal-search-forever)
    :init
    (spacemacs/declare-prefix "aoj" "org-journal")
    (spacemacs/set-leader-keys
      "aojf" 'org-journal-open-current-journal-file
      "aojj" 'org-journal-new-entry
      "aojs" 'org-journal-search-forever
      "aojt" 'org-journal-new-scheduled-entry
      "aojv" 'org-journal-schedule-view)

    (spacemacs/inherit-leader-keys-from-parent-mode 'org-journal-mode 'org-mode)

    (spacemacs/set-leader-keys-for-major-mode 'calendar-mode
      "r" 'org-journal-read-entry
      "i" 'org-journal-new-date-entry
      "n" 'org-journal-next-entry
      "p" 'org-journal-previous-entry
      "s" 'org-journal-search-forever
      "w" 'org-journal-search-calendar-week
      "m" 'org-journal-search-calendar-month
      "y" 'org-journal-search-calendar-year)

    (spacemacs/set-leader-keys-for-major-mode 'org-journal-mode
      "j" 'org-journal-new-entry
      "n" 'org-journal-next-entry
      "p" 'org-journal-previous-entry)))

(defun org/init-ox-hugo ()
  (use-package ox-hugo :after ox))

(defun org/init-ox-jira ()
  (use-package ox-jira :after ox))

(defun org/init-org-trello ()
  (use-package org-trello
    :defer t
    :init
    (spacemacs/declare-prefix-for-mode 'org-mode "mmt" "trello")
    (spacemacs/declare-prefix-for-mode 'org-mode "mmtd" "sync down")
    (spacemacs/declare-prefix-for-mode 'org-mode "mmtu" "sync up")
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "mtI" 'org-trello-install-key-and-token
      "mta" 'org-trello-archive-card
      "mtc" 'org-trello-create-board-and-install-metadata
      "mti" 'org-trello-install-board-metadata
      "mtm" 'org-trello-update-board-metadata
      "mtdb" 'spacemacs/org-trello-pull-buffer
      "mtdc" 'spacemacs/org-trello-pull-card
      "mtub" 'spacemacs/org-trello-push-buffer
      "mtuc" 'spacemacs/org-trello-push-card)))

(defun org/init-org-roam ()
  (use-package org-roam
    :defer t
    ;; Do not enable automatic db update until after user had a chance to setup
    ;; org-roam. See https://github.com/syl20bnr/spacemacs/issues/15724
    ;; :hook (after-init . org-roam-setup)
    :init

    ;; Fix org roam issue https://github.com/org-roam/org-roam/pull/2334 until
    ;; upstream is merged.
    (advice-add 'org-roam-fontify-like-in-org-mode :around #'spacemacs/with-save-excursion)

    (let ((prefixes '((""  . "org-roam")
                      ("d" . "org-roam-dailies")
                      ("t" . "org-roam-tags")))
          (bindings '(("dy" . org-roam-dailies-goto-yesterday)
                      ("dt" . org-roam-dailies-goto-today)
                      ("dT" . org-roam-dailies-goto-tomorrow)
                      ("dd" . org-roam-dailies-goto-date)
                      ("c"  . org-roam-capture)
                      ("f"  . org-roam-node-find)
                      ("g"  . org-roam-graph)
                      ("i"  . org-roam-node-insert)
                      ("l"  . org-roam-buffer-toggle)
                      ("ta" . org-roam-tag-add)
                      ("tr" . org-roam-tag-remove)
                      ("a"  . org-roam-alias-add))))
      (dolist (p prefixes)
        (spacemacs/declare-prefix (concat "aor" (car p)) (cdr p))
        (spacemacs/declare-prefix-for-mode 'org-mode (concat "mr" (car p)) (cdr p)))
      (dolist (b bindings)
        (spacemacs/set-leader-keys (concat "aor" (car b)) (cdr b))
        (spacemacs/set-leader-keys-for-major-mode 'org-mode (concat "r" (car b)) (cdr b))))

    :config
    (spacemacs|hide-lighter org-roam-mode)

    (evilified-state-evilify-map org-roam-mode-map
      :mode org-roam-mode
      :bindings
      "o" 'link-hint-open-link
      "r" 'org-roam-buffer-refresh))

  (use-package org-roam-protocol
    :if org-enable-roam-protocol
    :after org-protocol))

(defun org/init-org-sticky-header ()
  (use-package org-sticky-header
    :defer t
    :init
    (add-hook 'org-mode-hook 'org-sticky-header-mode)))

(defun org/init-verb ()
  (use-package verb
    :defer t
    :commands verb-set-var
    :init
    (spacemacs/declare-prefix-for-mode 'org-mode "mv" "verb")
    (spacemacs/set-leader-keys-for-major-mode
      'org-mode
      "vf" #'verb-send-request-on-point
      "vs" #'verb-send-request-on-point-other-window
      "vr" #'verb-send-request-on-point-display
      "vm" #'verb-send-request-on-point-no-window
      "vk" #'verb-kill-all-response-buffers
      "ve" #'verb-export-request-on-point
      "vu" #'verb-export-request-on-point-curl
      "vb" #'verb-export-request-on-point-verb
      "vv" #'verb-set-var)
    :config
    (spacemacs/set-leader-keys-for-minor-mode
      'verb-response-body-mode
      "rr" #'verb-toggle-show-headers
      "rk" #'verb-kill-response-buffer-and-window
      "rf" #'verb-re-send-request)
    (spacemacs/set-leader-keys-for-major-mode
      'verb-response-headers-mode
      "rq" #'verb-kill-buffer-and-window)))

(defun org/pre-init-verb ()
  (spacemacs|use-package-add-hook org
    :post-config (add-to-list 'org-babel-load-languages '(verb . t))))

(defun org/init-valign ()
  (use-package valign
    :defer t
    :init
    (add-hook 'org-mode-hook 'valign-mode)
    (add-hook 'valign-mode-hook #'spacemacs//valign-maybe-remove-advice)
    :config
    (spacemacs|diminish valign-mode " ㊣" " E")))

(defun org/init-org-appear ()
  (use-package org-appear
    :defer t
    :init
    (add-hook 'org-mode-hook 'org-appear-mode)
    (setq org-appear-autolinks t
          org-appear-autoemphasis t
          org-appear-autosubmarkers t)
    :config
    (when (eq org-appear-trigger 'manual)
      (add-hook 'org-appear-mode-hook #'spacemacs//org-appear-setup-evil))))

(defun org/init-org-sidebar ()
  (use-package org-sidebar
    :commands org-sidebar-tree-toggle
    :init
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "Ts" #'org-sidebar-tree-toggle)))

(defun org/init-org-transclusion ()
  (use-package org-transclusion
    :defer t
    :init
    (spacemacs/declare-prefix-for-mode 'org-mode "mu" "org-transclusion")
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "uu" #'org-transclusion-add
      "uU" #'org-transclusion-add-all
      "ud" #'org-transclusion-remove
      "uD" #'org-transclusion-remove-all
      "ul" #'org-transclusion-demote-subtree
      "uh" #'org-transclusion-promote-subtree
      "ur" #'org-transclusion-refresh
      "ug" #'org-transclusion-move-to-source)))

(defun org/init-ox-asciidoc ()
  (use-package ox-asciidoc
    :after ox))

(defun org/post-init-helm ()
  (with-eval-after-load 'helm-imenu
    (add-to-list 'helm-imenu-extra-modes 'org-mode)))

(defun org/init-org-roam-ui ()
  (use-package org-roam-ui
    :defer t
    :init
    (setq org-roam-ui-sync-theme t
          org-roam-ui-follow t
          org-roam-ui-update-on-save t
          org-roam-ui-open-on-start t)
    (spacemacs/set-leader-keys
      "aoru" 'org-roam-ui-mode)
    (spacemacs/set-leader-keys-for-major-mode 'org-mode
      "ru" 'org-roam-ui-mode)))
