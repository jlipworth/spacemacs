;;; start.el --- Start Spacemacs in batch mode like a real session -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'json)

(defun ci-report (check detail &optional layer)
  "Print a finding of CHECK with DETAIL for ci.py."
  (let ((coding-system-for-write 'utf-8) (inhibit-message t))
    (write-region
     (concat (json-serialize
              (append (list :check check
                            :detail (replace-regexp-in-string "[\n\t ]+" " " (format "%s" detail)))
                      (when layer (list :layer (format "%s" layer)))))
             "\n")
     nil (getenv "CI_RESULTS") t 'silent)))

(defun ci-check-startup (when)
  "Report the errors that Spacemacs has shown until now, during WHEN."
  (when configuration-layer-error-count
    (ci-report (concat when " errors") configuration-layer-error-count))
  (dolist (text spacemacs-buffer--errors) (ci-report (concat when " error") text))
  (when (get-buffer "*Warnings*")
    (with-current-buffer "*Warnings*"
      (goto-char (point-min))
      (while (re-search-forward "^ *\\(?:■ *\\)?Error (.*\\(?:\n.+\\)?" nil t)
        (ci-report (concat when " error") (match-string 0)))
      (let ((inhibit-read-only t)) (erase-buffer))))
  (with-current-buffer "*Messages*"
    (goto-char (point-min))
    (while (re-search-forward "^(Spacemacs) Error.*\\|^Error in .*\\|^Error enabling.*" nil t)
      (unless (string-match-p
               ;; Reported above, or from package.el: it loads the files of a
               ;; package again after an update, which many are not made for.
               "(Spacemacs) Error: \\|^Error in package--load-files-for-activation"
               (match-string 0))
        (ci-report (concat when " error") (match-string 0))))))

(defvar ci-bindings nil "Leader bindings made so far: (SCOPE KEY COMMAND FILE).")

(defun ci--note-bindings (scope args)
  (let ((file (or load-file-name "")))
    (while args
      (let ((key (pop args)) (command (pop args)))
        (when command (push (list scope key command file) ci-bindings))))))

(with-eval-after-load 'core-keybindings
  (advice-add 'spacemacs/set-leader-keys :before
              (lambda (&rest args) (ci--note-bindings nil args)))
  (advice-add 'spacemacs/set-leader-keys-for-major-mode :before
              (lambda (mode &rest args) (ci--note-bindings mode args)))
  (advice-add 'spacemacs/set-leader-keys-for-minor-mode :before
              (lambda (mode &rest args) (ci--note-bindings mode args))))

;; package.el downloads one file at a time. Let the server of archives.py fetch
;; all of them in parallel before; what is missing here only takes longer.
(defvar ci--packages nil)
(defun ci--prefetch (&rest _)
  (let ((queue (configuration-layer//get-to-install-packages ci--packages))
        (seen (make-hash-table)) files)
    (while queue
      (let* ((name (pop queue)) (desc (cadr (assq name package-archive-contents))))
        (unless (or (gethash name seen) (not desc) (package-installed-p name))
          (puthash name t seen)
          (push (format "%s/%s%s" (package-desc-archive desc) (package-desc-full-name desc)
                        (package-desc-suffix desc))
                files)
          (setq queue (append (mapcar #'car (package-desc-reqs desc)) queue)))))
    (when files
      (let ((url-request-method "POST") (url-request-data (mapconcat #'identity files "\n")))
        (ignore-errors (kill-buffer (url-retrieve-synchronously (getenv "CI_ARCHIVES") t t 600)))))))

(when (and (getenv "CI_INSTALL") (getenv "CI_ARCHIVES"))
  (with-eval-after-load 'core-configuration-layer
    (advice-add 'configuration-layer//install-packages :before
                (lambda (packages) (setq ci--packages packages)))
    ;; Called by the function above, when it knows what is missing.
    (advice-add 'configuration-layer/retrieve-package-archives :after #'ci--prefetch)))

;; Nobody can answer here. Declining is what a user can always do.
(defun ci-decline-questions ()
  (dolist (ask '(y-or-n-p yes-or-no-p))
    (advice-add ask :override
                (lambda (prompt) (ci-report "note" (format "declined: %s" prompt)) nil))))
(when (getenv "CI_INSTALL") (ci-decline-questions))

(defvar ci-root (file-name-as-directory
                 (expand-file-name "home/.emacs.d" (getenv "CI_RUNTIME"))))

(unless (getenv "CI_NO_START")
  (load (concat ci-root "early-init.el") nil t)
  (load (concat ci-root "init.el") nil t)
  (unless (string-prefix-p (file-truename (getenv "CI_RUNTIME")) (file-truename package-user-dir))
    (error "CI: package-user-dir %s is not isolated" package-user-dir))
  ;; Batch mode does not run these, but they hold half of the startup.
  (run-hooks 'after-init-hook 'emacs-startup-hook 'window-setup-hook))
