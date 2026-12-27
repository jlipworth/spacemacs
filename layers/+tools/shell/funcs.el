;;; funcs.el --- Shell Layer functions File  -*- lexical-binding: nil; -*-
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


(defun spacemacs/projectile-shell-pop ()
  "Pop-up a shell buffer at the project root.
Customize `shell-default-shell' to control what type of shell
buffer you create. This function will pop-up a full-width buffer
and move your focus to it; to switch the current buffer view, use
`spacemacs/projectile-shell'."
  (interactive)
  (let ((default-directory (projectile-acquire-root)))
    (call-interactively 'spacemacs/default-pop-shell)))

(defun spacemacs/projectile-shell ()
  "Create a shell buffer at the project root and switch to it.
Customize `shell-default-shell' to control what type of shell
buffer you create. This function switches the current buffer
view; to pop-up a full width buffer, use
`spacemacs/projectile-shell-pop'."
  (interactive)
  (pcase shell-default-shell
    ((or 'multi-term 'multi-vterm)
     (projectile-with-default-dir (projectile-acquire-root)
       (call-interactively shell-default-shell)))
    ('eat (call-interactively #'eat-project))
    (_ (call-interactively (or (intern-soft (format "projectile-run-%s" shell-default-shell))
                               #'projectile-run-shell)))))

(defun spacemacs/disable-hl-line-mode ()
  "Locally disable global-hl-line-mode"
  (interactive)
  (setq-local global-hl-line-mode nil))

(defun ansi-term-handle-close ()
  "Close current term buffer when `exit' from term buffer."
  (when (ignore-errors (get-buffer-process (current-buffer)))
    (set-process-sentinel (get-buffer-process (current-buffer))
                          (lambda (proc change)
                            (when (string-match "\\(finished\\|exited\\)"
                                                change)
                              (kill-buffer (process-buffer proc))
                              (when (and shell-close-window-with-terminal
                                         (> (count-windows) 1))
                                (delete-window)))))))

(defun spacemacs/default-pop-shell ()
  "Open the default shell in a popup using `shell-pop'.
Additionally changes to working directory when the value of
`shell-pop-autocd-to-working-dir' is non-nil (default)."
  (interactive)
  (let ((shell (cl-case shell-default-shell
                 (multi-vterm 'multivterm)
                 (multi-term 'multiterm)
                 (shell 'inferior-shell)
                 (t shell-default-shell))))
    (call-interactively (intern (format "spacemacs/shell-pop-%S" shell)))))

(defun spacemacs/resize-shell-to-desired-width ()
  ;; `shell-pop--is-shell-buffer' is a buffer-local flag set by shell-pop on
  ;; managed buffers (replaces the removed `shell-pop-last-shell-buffer-name'
  ;; comparison). `bound-and-true-p' keeps this safe on shell-pop versions
  ;; that predate the rewrite.
  (when (and (bound-and-true-p shell-pop--is-shell-buffer)
             (memq shell-pop-window-position '(left right)))
    (enlarge-window-horizontally (- (/ (* (frame-width) shell-default-width)
                                       100)
                                    (window-width)))))

(defmacro make-shell-pop-command (name func &optional shell)
  "Create a function to open a shell via the function FUNC.
SHELL is the SHELL function to use (i.e. when FUNC represents a terminal)."
  `(defun ,(intern (concat "spacemacs/shell-pop-" name)) (index)
     ,(format (concat "Toggle a popup window with `%S'.\n"
                      "Multiple shells can be opened with a numerical prefix "
                      "argument. Using the universal prefix argument will "
                      "open the shell in the current buffer instead of a "
                      "popup buffer.")
              func)
     (interactive "P")
     (require 'shell-pop)
     (if (equal '(4) index)
         ;; no popup
         (,func ,shell)
       (shell-pop--set-shell-type
        'shell-pop-shell-type
        ;; `shell-pop' only knows how to handle a comint shell as "shell".
        (list ,(if (equal name "inferior-shell") "shell" name)
              ,(if (bound-and-true-p layouts-enable-local-variables)
                   `(concat "*" (spacemacs//current-layout-name) "-"
                            (if (file-remote-p default-directory)
                                "remote-"
                              "")
                            ,name "*")
                 (concat "*" name "*"))
              (lambda nil (,func ,shell))))
       (shell-pop index)
       (spacemacs/resize-shell-to-desired-width))))

(defun spacemacs//eat-for-shell-pop (&rest args)
  "Like `eat', but make the new shell buffer current.

Used to satisfy `shell-pop's assumptions."
  ;; `eat' unexpectedly selects the window displaying the returned buffer, but
  ;; doesn't actually leave the buffer current when it returns.  The fix is
  ;; suggested upstream at https://codeberg.org/akib/emacs-eat/pulls/193, but
  ;; meanwhile we work around it in Spacemacs.  We can replace this function at
  ;; its callsite with just `eat' if/when the above is merged.
  (set-buffer (apply #'eat args)))

(defun spacemacs//toggle-shell-auto-completion-based-on-path ()
  "Deactivates automatic completion on remote paths.
Retrieving completions for Eshell blocks Emacs. Over remote
connections the delay is often annoying, so it's better to let
the user activate the completion manually."
  (if (file-remote-p default-directory)
      (setq-local company-idle-delay nil)
    (setq-local company-idle-delay auto-completion-idle-delay)))

(defun spacemacs//eshell-switch-company-frontend ()
  "Sets the company frontend to `company-preview-frontend' in e-shell mode."
  (require 'company)
  (setq-local company-frontends '(company-preview-frontend)))

(defun spacemacs//eshell-auto-end ()
  "Move point to end of current prompt when switching to insert state."
  (when (and (eq major-mode 'eshell-mode)
             ;; Not on last line, we might want to edit within it.
             (not (>= (point) eshell-last-output-end))
             ;; Not on the last sent command if we use smart-eshell so we can
             ;; edit it.
             (not (and shell-enable-smart-eshell
                       (>= (point) eshell-last-input-start)
                       (< (point) eshell-last-input-end))))
    (end-of-buffer)))

(defun spacemacs//protect-eshell-prompt ()
  "Protect Eshell's prompt like Comint's prompts.

E.g. `evil-change-whole-line' won't wipe the prompt. This
is achieved by adding the relevant text properties."
  (let ((inhibit-field-text-motion t))
    (add-text-properties
     (line-beginning-position)
     (point)
     '(rear-nonsticky t
                      inhibit-line-move-field-capture t
                      field output
                      read-only t
                      front-sticky (field inhibit-line-move-field-capture)))))

(defun spacemacs//init-eshell ()
  "Stuff to do when enabling eshell."
  (setq pcomplete-cycle-completions nil)
  ;; autojump to prompt line if not on one already
  (add-hook 'evil-insert-state-entry-hook
            'spacemacs//eshell-auto-end nil t)
  (add-hook 'evil-hybrid-state-entry-hook
            'spacemacs//eshell-auto-end nil t)
  ;; This is an eshell alias
  (defun eshell/clear ()
    (let ((inhibit-read-only t))
      (erase-buffer)))
  ;; This is a key-command
  (defun spacemacs/eshell-clear-keystroke ()
    "Allow for keystrokes to invoke eshell/clear"
    (interactive)
    (eshell/clear)
    (eshell-send-input))
  ;; Caution! this will erase buffer's content at C-l
  (define-key eshell-mode-map (kbd "C-l") 'spacemacs/eshell-clear-keystroke)
  (define-key eshell-mode-map (kbd "C-d") 'eshell-delchar-or-maybe-eof)

  ;; These don't work well in normal state
  ;; due to evil/emacs cursor incompatibility
  (evil-define-key 'insert eshell-mode-map
    (kbd "C-k") 'eshell-previous-matching-input-from-input
    (kbd "C-j") 'eshell-next-matching-input-from-input))

(defun spacemacs/helm-eshell-history ()
  "Correctly revert to insert state after selection."
  (interactive)
  (helm-eshell-history)
  (evil-insert-state))

(defun spacemacs/helm-shell-history ()
  "Correctly revert to insert state after selection."
  (interactive)
  (helm-comint-input-ring)
  (evil-insert-state))

(defun spacemacs/init-helm-eshell ()
  "Initialize helm-eshell."
  (define-key eshell-mode-map (kbd "<tab>") 'helm-esh-pcomplete)
  (spacemacs/set-leader-keys-for-major-mode 'eshell-mode
    "H" 'spacemacs/helm-eshell-history)
  (define-key eshell-mode-map
              (kbd "M-l") 'spacemacs/helm-eshell-history))

(defun spacemacs/ivy-eshell-history ()
  (interactive)
  (counsel-esh-history)
  (evil-insert-state))

(defun spacemacs/pcomplete-std-complete ()
  (interactive)
  (pcomplete-std-complete)
  (evil-insert-state))

(defun spacemacs/init-ivy-eshell ()
  "Initialize ivy-eshell."
  (spacemacs/set-leader-keys-for-major-mode 'eshell-mode
    "H" #'spacemacs/ivy-eshell-history)
  (define-key eshell-mode-map (kbd "M-l") #'spacemacs/ivy-eshell-history)
  (define-key eshell-mode-map (kbd "<tab>") #'spacemacs/pcomplete-std-complete))

(defun spacemacs/consult-eshell-history ()
  "Correctly revert to insert state after selection."
  (interactive)
  (consult-history)
  (evil-insert-state))

(defun spacemacs/consult-shell-history ()
  "Correctly revert to insert state after selection."
  (interactive)
  (consult-history)
  (evil-insert-state))

(defun spacemacs/init-consult-eshell ()
  "Initialize consult-eshell."
  (spacemacs/set-leader-keys-for-major-mode 'eshell-mode
    "H" 'spacemacs/consult-eshell-history)
  (define-key eshell-mode-map
              (kbd "M-l") 'spacemacs/consult-eshell-history))

(defun term-send-tab ()
  "Send tab in term mode."
  (interactive)
  (term-send-raw-string "\t"))

;; Wrappers for non-standard shell commands
(defun multiterm (&optional ARG)
  "Wrapper to be able to call multi-term from shell-pop"
  (interactive)
  (multi-term))

(defun multivterm (&optional ARG)
  "Wrapper to be able to call multi-vterm from shell-pop"
  (interactive)
  (multi-vterm))

(defun multighostel (&optional _)
  "Wrapper to call ghostel with `t' to create a new ghostel frame"
  (interactive)
  (ghostel t))

(defun inferior-shell (&optional ARG)
  "Wrapper to open shell in current window"
  (interactive)
  (switch-to-buffer "*shell*")
  (shell "*shell*"))

;; https://stackoverflow.com/a/6839968
(defun spacemacs//inhibit-global-centered-cursor-mode ()
  "Counter-act `global-centered-cursor-mode'."
  (add-hook 'after-change-major-mode-hook
            (lambda ()
              (centered-cursor-mode 0))
            :append
            :local))

(defun spacemacs/ghostel-switch-buffer ()
  "Switch between the multi-vterm buffers."
  (interactive)
  (pop-to-buffer-same-window
   (completing-read "Ghostel buffer: "
                    (mapcar 'buffer-name
                            (remq (current-buffer) (ghostel-buffer-list)))
                    nil t)))

(defun spacemacs//vterm-make-history-candidates ()
  (with-temp-buffer
    (insert-file-contents spacemacs-vterm-history-file-location)
    (reverse
     (delete-dups
      (split-string (buffer-string) "\n")))))

(defun spacemacs/multi-vterm-switch-buffer ()
  "Switch between the multi-vterm buffers."
  (interactive)
  (pop-to-buffer-same-window
   (completing-read "Vterm buffer: "
                    (mapcar 'buffer-name
                            (remq (current-buffer) multi-vterm-buffer-list))
                    nil t)))

(defun spacemacs/helm-vterm-search-history ()
  "Narrow down bash history with helm."
  (interactive)
  (cl-assert (string-equal mode-name "VTerm") nil "Not in VTerm mode")
  (helm :sources (helm-build-sync-source "Bash history"
                   :candidates (spacemacs//vterm-make-history-candidates)
                   :action #'vterm-send-string)
        :buffer "*helm-bash-history*"
        :candidate-number-limit 10000))

(defun spacemacs/counsel-vterm-search-history ()
  "Narrow down bash history with ivy."
  (interactive)
  (cl-assert (string-equal mode-name "VTerm") nil "Not in VTerm mode")
  (ivy-read "Bash history: "
            (spacemacs//vterm-make-history-candidates)
            :keymap counsel-describe-map
            :preselect (ivy-thing-at-point)
            :history 'spacemacs/counsel-shell-search-history-history
            :require-match t
            :action #'vterm-send-string
            :caller 'spacemacs/counsel-vterm-search-history))

(defun spacemacs//vterm-bind-m-r (mode-map)
  (cond
   ((configuration-layer/layer-used-p 'helm)
    (define-key mode-map (kbd "M-r") 'spacemacs/helm-vterm-search-history))
   ((configuration-layer/layer-used-p 'ivy)
    (define-key mode-map (kbd "M-r") 'spacemacs/counsel-vterm-search-history))))

;; vterm

(defvar-local spacemacs--vterm-cursor nil
  "Position of the terminal cursor after the last redraw.")

(defun spacemacs//vterm-keep-position (redraw buffer)
  "Call REDRAW with BUFFER, but stay where the user reads earlier output.
A redraw moves point to the terminal cursor.  Undo that in normal, visual
and motion state when point was above the line of the cursor."
  (let ((window (and (buffer-live-p buffer)
                     (if (eq (window-buffer) buffer)
                         (selected-window)
                       (get-buffer-window buffer t)))))
    (if (not window)
        (funcall redraw buffer)
      (with-current-buffer buffer
        (let ((reading
               (and spacemacs--vterm-cursor
                    (memq (bound-and-true-p evil-state) '(normal visual motion))
                    ;; Set when a key was sent to the terminal.
                    (not vterm--redraw-immediately)
                    (< (window-point window)
                       (save-excursion
                         (goto-char spacemacs--vterm-cursor)
                         (line-beginning-position)))))
              anchor anchor-line places)
          (when reading
            ;; A redraw replaces the lines of the screen, so markers do not
            ;; work there.  Lines keep their number, except that the oldest
            ;; ones are deleted; a line above the screen tells how many.
            (let ((positions (list (window-point window) (window-start window)
                                   (or (mark t) (point-min)))))
              (save-excursion
                (goto-char (point-max))
                (forward-line (- (frame-height)))
                (setq anchor (point-marker)
                      anchor-line (line-number-at-pos)
                      places (mapcar (lambda (position)
                                       (goto-char position)
                                       (cons (line-number-at-pos)
                                             (current-column)))
                                     positions)))))
          (funcall redraw buffer)
          (setq spacemacs--vterm-cursor (point))
          (when reading
            (let ((deleted (- anchor-line (line-number-at-pos anchor))))
              (set-marker anchor nil)
              (pcase-let ((`(,point ,start ,mark)
                           (mapcar (lambda (place)
                                     (goto-char (point-min))
                                     (forward-line (- (car place) deleted 1))
                                     (move-to-column (cdr place))
                                     (point))
                                   places)))
                (when (mark t) (set-marker (mark-marker) mark))
                (goto-char point)
                (set-window-point window point)
                (set-window-start window start t)))))))))

;; shell-pop

(defun spacemacs//process-in-directory-p (process directory)
  "Return non-nil if the local PROCESS is known to run in DIRECTORY.
Ask the operating system, most shells do not tell Emacs where they are."
  (let* ((pid (process-id process))
         (current
          (if (eq system-type 'darwin)
              (with-temp-buffer
                (ignore-errors
                  (call-process "lsof" nil t nil
                                "-a" "-d" "cwd" "-Fn" "-p" (format "%d" pid)))
                (goto-char (point-min))
                (when (re-search-forward "^n\\(/.*\\)" nil t)
                  (match-string 1)))
            (file-symlink-p (format "/proc/%d/cwd" pid)))))
    (and current (file-equal-p current directory))))

(defun spacemacs//shell-pop-prepare-cd (cwd)
  "Return non-nil if `shell-pop' should type a cd to CWD into this shell.

`shell-pop' types \"cd CWD\" and \"clear\" whenever it shows a shell.  Do
not let it type into a program running in the shell, nor erase the output
of a shell that already is in CWD.  Otherwise delete a half-typed command
first, the cd would become a part of it and execute it."
  (let ((process (get-buffer-process (current-buffer))))
    (cond ((or (null process) (string= shell-pop-internal-mode "eshell")))
          ;; A remote shell does not understand a TRAMP file name, and there
          ;; is no way to know whether a program runs in it.
          ((or (file-remote-p default-directory) (file-remote-p cwd)) nil)
          ;; This is t instead of a number when it cannot be determined.
          ((numberp (process-running-child-p process)) nil)
          ((spacemacs//process-in-directory-p process cwd) nil)
          ;; Not C-c: a program started with exec or without job control, and
          ;; a builtin like read, look like a shell at its prompt.
          (t (unless (string= shell-pop-internal-mode "shell")
               (process-send-string process "\C-u"))
             t))))
