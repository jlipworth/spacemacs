;;; boot.el --- Start an interactive Spacemacs in the runtime -*- lexical-binding: t; -*-
;; `-Q' plus this file, since --init-directory would skip isolate.el. It runs
;; from `emacs-startup-hook', so load the init files before that hook ends.

(let ((root (file-name-as-directory (expand-file-name "home/.emacs.d" (getenv "CI_RUNTIME")))))
  (setq inhibit-startup-screen t)
  (load (concat root "early-init.el") nil t)
  (load (concat root "init.el") nil t)
  (run-hooks 'after-init-hook))

;; The driver writes the file to open into CI_VISIT. Open it with a command, not
;; from the timer: only commands start a new idle period and display the buffer.
(defun ci-visit ()
  (interactive)
  (let ((file (getenv "CI_VISIT")))
    (find-file (prog1 (with-temp-buffer (insert-file-contents file) (buffer-string))
                 (delete-file file)))))
(global-set-key [ci-visit] #'ci-visit)
(run-with-timer
 0.2 0.2
 (lambda ()
   (when (and (file-exists-p (getenv "CI_VISIT")) (not unread-command-events))
     (setq unread-command-events (list 'ci-visit)))))
