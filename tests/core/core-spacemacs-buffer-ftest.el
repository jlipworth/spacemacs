;;; core-spacemacs-buffer-ftest.el --- Spacemacs Unit Test File
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
(require 'core-spacemacs-buffer)

(setq-default fill-column 80
	      spacemacs-buffer--window-width 75)

(ert-deftest test-startup-lists--remote-project-without-connection ()
  (require 'projectile)
  (require 'tramp-sh)
  (let* ((project "/ssh:startup.invalid:~/repo/")
         (projectile-known-projects (list project))
         (projectile-auto-cleanup-known-projects nil)
         (projectile-auto-discover-projects nil)
         (spacemacs-initialized t)
         (dotspacemacs-startup-lists '(projects))
         (dotspacemacs-startup-buffer-show-icons nil)
         (spacemacs-buffer--startup-list-nr 1)
         (non-essential nil))
    (with-temp-buffer
      ;; A remote tilde can require a shell to resolve the home directory.
      ;; Stop before TRAMP starts that shell, even if it catches errors.
      (should-not
       (catch 'connection-attempt
         (cl-letf (((symbol-function 'make-process)
                    (lambda (&rest _) (throw 'connection-attempt t))))
           (spacemacs-buffer//do-insert-startupify-lists)
           nil)))
      (should (string-search project (buffer-string))))))

;; ---------------------------------------------------------------------------
;; spacemacs-buffer//notes-render-framed-text
;; ---------------------------------------------------------------------------

(defvar test-text
  "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.")

(ert-deftest test-render-framed-text--msg-width-caption-and-padding ()
  (should (equal (spacemacs-buffer//notes-render-framed-text test-text "Caption" "Botcaption" 4 32 32)
		 "╭─ Caption ────────────────────╮
│                              │
│    Lorem ipsum dolor sit     │
│    amet, consectetur         │
│    adipiscing elit, sed      │
│    do eiusmod tempor         │
│    incididunt ut labore      │
│    et dolore magna           │
│    aliqua.                   │
│                              │
╰─ Botcaption ─────────────────╯
"
                 )))

(ert-deftest test-render-framed-text--msg-width-caption-no-padding ()
  (should (equal (spacemacs-buffer//notes-render-framed-text test-text "Caption" "Botcaption" nil 32 32)
		 "╭─ Caption ────────────────────╮
│                              │
│ Lorem ipsum dolor sit amet,  │
│ consectetur adipiscing elit, │
│ sed do eiusmod tempor        │
│ incididunt ut labore et      │
│ dolore magna aliqua.         │
│                              │
╰─ Botcaption ─────────────────╯
"
                 )))

(ert-deftest test-render-framed-text--msg-width-no-caption-no-padding ()
  (should (equal (spacemacs-buffer//notes-render-framed-text test-text nil nil nil 32 32)
                 "╭──────────────────────────────╮
│                              │
│ Lorem ipsum dolor sit amet,  │
│ consectetur adipiscing elit, │
│ sed do eiusmod tempor        │
│ incididunt ut labore et      │
│ dolore magna aliqua.         │
│                              │
╰──────────────────────────────╯"
                 )))

(ert-deftest test-render-framed-text--msg-no-width-no-caption-no-padding ()
  (should (equal (spacemacs-buffer//notes-render-framed-text test-text)
		 "╭─────────────────────────────────────────────────────────────────────────╮
│                                                                         │
│ Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod │
│ tempor incididunt ut labore et dolore magna aliqua.                     │
│                                                                         │
╰─────────────────────────────────────────────────────────────────────────╯"
                 )))

(ert-deftest test-render-framed-text--msg-short-text ()
  (should (equal (spacemacs-buffer//notes-render-framed-text "Short content.")
		 "╭────────────────╮
│                │
│ Short content. │
│                │
╰────────────────╯"
                 )))

(ert-deftest test-render-framed-text--msg-several-paragraphs ()
  (should (equal (spacemacs-buffer//notes-render-framed-text
                  (concat "\n"
                          test-text "\n\n\n"
                          test-text "\n\n"
			  test-text "\n"))
		 "╭─────────────────────────────────────────────────────────────────────────╮
│                                                                         │
│                                                                         │
│ Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod │
│ tempor incididunt ut labore et dolore magna aliqua.                     │
│                                                                         │
│                                                                         │
│ Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod │
│ tempor incididunt ut labore et dolore magna aliqua.                     │
│                                                                         │
│ Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod │
│ tempor incididunt ut labore et dolore magna aliqua.                     │
│                                                                         │
│                                                                         │
╰─────────────────────────────────────────────────────────────────────────╯"
                 )))

(ert-deftest test-render-framed-text--file-caption-and-padding ()
  (should (equal (spacemacs-buffer//notes-render-framed-text
                  (concat spacemacs-test-directory "core/data/framed-text.txt")
		  "Caption" "Botcaption" 4 62 62)
		 "╭─ Caption ──────────────────────────────────────────────────╮
│                                                            │
│    Lorem ipsum dolor sit amet, consectetur adipiscing      │
│    elit, sed do eiusmod tempor incididunt ut labore et     │
│    dolore magna aliqua. Ut enim ad minim veniam, quis      │
│    nostrud exercitation ullamco laboris nisi ut aliquip    │
│    ex ea commodo consequat. Duis aute irure dolor in       │
│    reprehenderit in voluptate velit esse cillum dolore     │
│    eu fugiat nulla pariatur. Excepteur sint occaecat       │
│    cupidatat non proident, sunt in culpa qui officia       │
│    deserunt mollit anim id est laborum.                    │
│                                                            │
╰─ Botcaption ───────────────────────────────────────────────╯
"
                 )))

(ert-deftest test-banner-fit-height-size--does-not-call-recentf-before-init ()
  "Computing banner height before initialization must not toggle `recentf-mode'."
  (let ((spacemacs-initialized nil)
        (dotspacemacs-startup-lists '((recents . 5)))
        (recentf-calls 0))
    (cl-letf (((symbol-function 'recentf-mode)
               (lambda (&rest _) (setq recentf-calls (1+ recentf-calls)))))
      (should (>= (spacemacs-buffer//banner-fit-height-size) 3))
      (should (= 0 recentf-calls)))))

(ert-deftest test-goto-buffer--auto-banner-renders-startup-lists-once ()
  "Refreshing `*spacemacs*' with `'auto' banner scale renders startup lists once."
  (let ((spacemacs-buffer-name "*spacemacs-test-banner*")
        (spacemacs-initialized t)
        (dotspacemacs-startup-banner 'official)
        (dotspacemacs-startup-banner-scale 'auto)
        (dotspacemacs-startup-lists '((recents . 3)))
        (dotspacemacs-startup-buffer-show-version nil)
        (dotspacemacs-startup-buffer-show-icons nil)
        (spacemacs-buffer--window-width spacemacs-buffer--window-width)
        (spacemacs-buffer--last-width nil)
        (spacemacs--default-mode-line nil)
        (orig-fit-height (symbol-function 'spacemacs-buffer//banner-fit-height-size))
        (list-render-count 0)
        (fit-height-seen nil))
    (unwind-protect
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'image-type-available-p) (lambda (_) t))
                  ((symbol-function 'create-image) (lambda (&rest _) '(image :type png)))
                  ((symbol-function 'image-size) (lambda (&rest _) '(20.0 . 10.0)))
                  ((symbol-function 'insert-image)
                   (lambda (&rest _) (insert "[BANNER-IMAGE]")))
                  ((symbol-function 'spacemacs-buffer//do-insert-startupify-lists)
                   (lambda ()
                     (setq list-render-count (1+ list-render-count))
                     (insert "Recent Files:\n  a\n  b\n  c\n")))
                  ((symbol-function 'spacemacs-buffer//banner-fit-height-size)
                   (lambda ()
                     (setq fit-height-seen spacemacs-buffer--startup-list-line-height)
                     (funcall orig-fit-height)))
                  ((symbol-function 'spacemacs-buffer//notes-redisplay-current-note) #'ignore)
                  ((symbol-function 'configuration-layer/display-summary) #'ignore)
                  ((symbol-function 'spacemacs//redisplay) #'ignore))
          ;; First render and second refresh (while `spacemacs-buffer-mode' is read-only)
          (spacemacs-buffer/goto-buffer t t)
          (should (= 1 list-render-count))
          (should (= 5 fit-height-seen))
          (spacemacs-buffer/goto-buffer t t)
          (should (= 2 list-render-count))
          (should (= 5 fit-height-seen))
          (with-current-buffer spacemacs-buffer-name
            (let ((text (buffer-string)))
              (should (string-search "[BANNER-IMAGE]" text))
              (should (string-search "Recent Files:" text))
              (should (< (string-search "[BANNER-IMAGE]" text)
                         (string-search "Recent Files:" text))))))
      (when (get-buffer spacemacs-buffer-name)
        (kill-buffer spacemacs-buffer-name)))))

(ert-deftest test-recent-files-by-project--slices-projects-and-stops-early ()
  "Recent files by project limits projects, caps per-project files, and hoists expand."
  (let* ((recentf-list '("/tmp/p1/a.el"
                         "/tmp/p1/b.el"
                         "/tmp/p2/x.el"
                         "/tmp/p1/c.el"
                         "/tmp/p2/y.el"
                         "/tmp/p3/z.el"
                         "/tmp/p1/d.el"))
         (expand-calls 0)
         (count-expand (lambda (&rest _) (setq expand-calls (1+ expand-calls)))))
    (advice-add 'expand-file-name :before count-expand)
    (unwind-protect
        (cl-letf (((symbol-function 'projectile-known-projects)
                   (lambda () '("/tmp/p1/" "/tmp/p2/" "/tmp/p3/"))))
          (let ((res (spacemacs-buffer//recent-files-by-project '(2 . 2))))
            (should (= 2 (length res)))
            (should (equal (mapcar (lambda (g) (cons (car g) (reverse (cdr g)))) res)
                           '(("/tmp/p1/" "a.el" "b.el")
                             ("/tmp/p2/" "x.el" "y.el"))))
            ;; 2 projects + first 5 recentf entries before early exit (stops at /tmp/p2/y.el)
            (should (= 7 expand-calls))))
      (advice-remove 'expand-file-name count-expand))))

(ert-deftest test-resize-on-hook--debounces-repeated-calls ()
  "Repeated `spacemacs-buffer//resize-on-hook' calls coalesce into one idle timer."
  (let ((dotspacemacs-startup-buffer-responsive t)
        (spacemacs-buffer--resize-timer nil)
        (spacemacs-buffer-name "*spacemacs-resize-test*")
        (this-command 'other-window)
        (goto-calls 0)
        (cancelled nil)
        (scheduled nil)
        (buf (get-buffer-create "*spacemacs-resize-test*")))
    (unwind-protect
        (with-current-buffer buf
          (cl-letf (((symbol-function 'get-buffer-window)
                     (lambda (&rest _) (selected-window)))
                    ((symbol-function 'window-buffer) (lambda (_) buf))
                    ((symbol-function 'window-minibuffer-p) (lambda (&rest _) nil))
                    ((symbol-function 'spacemacs-buffer/goto-buffer)
                     (lambda (&rest _) (setq goto-calls (1+ goto-calls))))
                    ((symbol-function 'cancel-timer)
                     (lambda (tm) (push tm cancelled)))
                    ((symbol-function 'run-with-idle-timer)
                     (lambda (_secs _repeat fn &rest args)
                       (let ((tm (timer-create)))
                         (timer-set-function tm fn args)
                         (push tm scheduled)
                         tm))))
            (spacemacs-buffer//resize-on-hook)
            (spacemacs-buffer//resize-on-hook)
            (spacemacs-buffer//resize-on-hook)
            (should (= 0 goto-calls))
            (should (= 3 (length scheduled)))
            ;; First two timers were cancelled by subsequent resize events
            (should (= 2 (length cancelled)))
            (should (memq (nth 1 scheduled) cancelled))
            (should (memq (nth 2 scheduled) cancelled))
            ;; Fire the latest timer; only one goto-buffer should execute
            (let ((latest (car scheduled)))
              (apply (timer--function latest) (timer--args latest)))
            (should (= 1 goto-calls))
            (should (null spacemacs-buffer--resize-timer))))
      (when (timerp spacemacs-buffer--resize-timer)
        (cancel-timer spacemacs-buffer--resize-timer))
      (when (buffer-live-p buf)
        (kill-buffer buf)))))

(ert-deftest test-git-status-text--describes-the-checkout ()
  "The status line tells a clean checkout from one with work to push."
  (should (equal "working ✓ up to date"
                 (substring-no-properties
                  (spacemacs-buffer//git-status-text
                   "# branch.oid 123\n# branch.head working\n# branch.upstream origin/working\n# branch.ab +0 -0\n"))))
  (should (equal "working 1 changed, 2 unpushed, 13 behind"
                 (substring-no-properties
                  (spacemacs-buffer//git-status-text
                   "# branch.head working\n# branch.ab +2 -13\n1 .M N... 100644 100644 100644 1 2 init.el\n"))))
  (should (equal "topic no upstream"
                 (substring-no-properties
                  (spacemacs-buffer//git-status-text "# branch.head topic\n")))))

(ert-deftest test-insert-status--updates-its-line-in-a-narrowed-buffer ()
  "A late Git result replaces the status line, not the text being drawn."
  (with-temp-buffer
    (insert "[Rollback]\n")
    (let ((spacemacs-buffer--status-marker (point-marker))
          (spacemacs-buffer--status-summary "1.0 s")
          (spacemacs-buffer--status-git nil)
          (spacemacs-buffer--window-width 0))
      (insert "\nErrors")
      (spacemacs-buffer//insert-status)
      (setq spacemacs-buffer--status-git "working")
      (narrow-to-region (line-beginning-position) (point-max))
      (spacemacs-buffer//insert-status)
      (widen)
      (should (equal "[Rollback]\n1.0 s · working\nErrors" (buffer-string))))))

(ert-deftest test-toggle-note--opens-and-closes-below-the-status-line ()
  "The quick help sits between the status line and the startup lists."
  (let ((spacemacs-buffer--current-note-type nil)
        (spacemacs-buffer--note-widgets nil)
        (spacemacs-buffer--window-width 80)
        (spacemacs-buffer--release-note-version nil)
        (spacemacs-buffer--status-git nil))
    (cl-letf (((symbol-function 'spacemacs/dump-vars-to-file) #'ignore))
      (with-temp-buffer
        (spacemacs-buffer//insert-buttons)
        (let ((spacemacs-buffer--status-summary "STATUS"))
          (spacemacs-buffer//insert-status))
        (goto-char (point-max))
        (insert "\nLISTS")
        (spacemacs-buffer/toggle-note 'quickhelp)
        (goto-char (point-min))
        (search-forward "STATUS")
        (search-forward "Quick Help")
        (search-forward "[Close note")
        (save-excursion (should (search-forward "LISTS" nil t)))
        (widget-apply (widget-at (1- (point))) :action)
        (should (looking-at-p "\\[Search\\]"))))))
