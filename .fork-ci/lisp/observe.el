;;; observe.el --- Tell the session driver what this Emacs is doing -*- lexical-binding: t; -*-
;; Loaded by init.el in sessions. Writes the state after every command and
;; every now and then; the driver only sends keys and reads this file.

(require 'json)
(defvar ci-last-commands nil)
(defvar ci-problems nil)
(defvar ci-startup nil "Seconds, and the features loaded by then. What idle timers load later is no part of it.")
;; Last of all: a timer could run while a startup hook waits for something.
(add-hook 'window-setup-hook
          (lambda () (setq ci-startup (cons (float-time (time-since before-init-time)) features))) 100)

(defvar ci-unsaved "" "The text when `save-buffer' was called last.")
(advice-add 'save-buffer :before
            (lambda (&rest _) (setq ci-unsaved (buffer-substring-no-properties (point-min) (min (point-max) (+ (point-min) 3000))))))

(defun ci-write-state (&rest _)
  (let* ((window (or (minibuffer-selected-window) (selected-window)))
         (state
          (list :buffer (buffer-name (window-buffer window))
                :file (or (buffer-file-name (window-buffer window)) "")
                :mode (symbol-name (buffer-local-value 'major-mode (window-buffer window)))
                :evil (format "%s" (bound-and-true-p evil-state))
                :minibuffer (if (active-minibuffer-window) (or (minibuffer-prompt) "") :false)
                :windows (length (window-list nil 'no-minibuffer))
                :frames (length (frame-list))
                :graphic (if (display-graphic-p) t :false)
                :text (with-current-buffer (window-buffer window)
                        (buffer-substring-no-properties (point-min) (min (point-max) (+ (point-min) 3000))))
                :line (with-current-buffer (window-buffer window) (line-number-at-pos (window-point window)))
                :lsp (if (and (fboundp 'lsp-workspaces) (buffer-local-value 'lsp-mode (window-buffer window))
                              (with-current-buffer (window-buffer window)
                                (cl-some (lambda (w) (eq (lsp--workspace-status w) 'initialized)) (lsp-workspaces))))
                         t :false)
                :candidates (vconcat (mapcar #'substring-no-properties
                                             (take 50 (and (boundp 'company-candidates)
                                                           (buffer-local-value 'company-candidates (window-buffer window))))))
                :errors (vconcat (mapcar (lambda (e) (format "%s: %s" (flycheck-error-checker e) (flycheck-error-message e)))
                                         (and (boundp 'flycheck-current-errors)
                                              (buffer-local-value 'flycheck-current-errors (window-buffer window)))))
                :modes (vconcat (mapcar #'symbol-name (append (buffer-local-value 'local-minor-modes (window-buffer window))
                                                              global-minor-modes)))
                :unsaved ci-unsaved
                :startup (or (car ci-startup) :false)
                :features (vconcat (mapcar #'symbol-name (cdr ci-startup)))
                :messages (with-current-buffer "*Messages*"
                            (buffer-substring-no-properties (max (point-min) (- (point-max) 1500)) (point-max)))
                :menu (if (bound-and-true-p hydra-curr-map) t :false)
                :numbers (format "%s" (buffer-local-value 'display-line-numbers (window-buffer window)))
                :saved (with-current-buffer (window-buffer window)
                         (if (and buffer-file-name (not (buffer-modified-p)) (file-exists-p buffer-file-name)
                                  (equal (buffer-substring-no-properties (point-min) (point-max))
                                         (let ((file buffer-file-name))
                                           (with-temp-buffer (insert-file-contents file) (buffer-string)))))
                             t :false))
                :theme (format "%s" (car custom-enabled-themes))
                :commands (vconcat (mapcar #'symbol-name (reverse ci-last-commands)))
                :problems (vconcat (reverse ci-problems))))
         (file (getenv "CI_STATE"))
         (coding-system-for-write 'utf-8))
    (write-region (json-serialize state) nil (concat file ".new") nil 'silent)
    (rename-file (concat file ".new") file t)))

(add-hook 'post-command-hook
          (lambda ()
            (when (and this-command (symbolp this-command)) (push this-command ci-last-commands))
            (ci-write-state)))
(run-with-timer 0.3 0.3 #'ci-write-state)

;; Errors which a user would see as "something is broken".
(let ((report command-error-function))
  (setq command-error-function
        (lambda (data context caller)
          (unless (memq (car data) '(quit minibuffer-quit user-error beginning-of-buffer end-of-buffer
                                          text-read-only buffer-read-only search-failed))
            (push (format "%s: %S" caller data) ci-problems))
          (funcall report data context caller))))
(advice-add 'message :before
            (lambda (&optional format &rest args)
              (when (and (stringp format)
                         (string-match-p "\\`Error \\(?:running timer\\|in \\)\\|\\`(Spacemacs) Error" format))
                (push (concat (apply #'format-message format args)
                              (when ci--timer
                                (truncate-string-to-width (format " in %S" (timer--function ci--timer)) 600)))
                      ci-problems))))
;; The message about a failed timer does not say which one it was.
(defvar ci--timer nil)
(advice-add 'timer-event-handler :around
            (lambda (run timer) (let ((ci--timer timer)) (funcall run timer))))
(dolist (text spacemacs-buffer--errors) (push text ci-problems))
(with-current-buffer "*Messages*"
  (save-excursion
    (goto-char (point-min))
    (while (re-search-forward "^(Spacemacs) Error: CI: .*" nil t)
      (push (match-string 0) ci-problems))))
