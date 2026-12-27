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

;; Compiling takes most of an installation. Do it after unpacking everything,
;; with several processes, before a package is used.
(defvar ci--to-compile nil)
(defun ci--compile-packages (&rest _)
  (when ci--to-compile
    (let* ((list (make-temp-file "compile"))
           (size (lambda (dir) (apply #'+ (mapcar (lambda (f) (file-attribute-size (file-attributes f)))
                                                  (directory-files-recursively dir "\\.el\\'")))))
           (dirs (mapcar #'cdr (sort (mapcar (lambda (dir) (cons (funcall size dir) dir)) ci--to-compile)
                                     (lambda (a b) (> (car a) (car b))))))
           (process-connection-type nil)
           (process-environment (append (list (concat "CI_COMPILE=" list) (concat "CI_COMPILE_DIR=" package-user-dir))
                                        process-environment)))
      (write-region (mapconcat #'identity dirs "\n") nil list nil 'silent)
      (let ((processes (mapcar (lambda (_) (start-process "compile" (generate-new-buffer " *compile*") "emacs" "--batch"
                                                          "-l" (expand-file-name "compile.el" (getenv "CI_LISP"))))
                               (number-sequence 1 (string-to-number (getenv "CI_JOBS"))))))
        (while processes
          (accept-process-output nil 0.1)
          (dolist (process (seq-remove #'process-live-p processes))
            (setq processes (remq process processes))
            (while (accept-process-output process))
            (with-current-buffer (process-buffer process)
              (goto-char 1)
              (unless (and (eq 0 (process-exit-status process)) (re-search-forward "^CI: all compiled$" nil t))
                (ci-report "compile error" (format "a process stopped (%s)" (process-exit-status process)))
                (error "CI: compiling the packages failed: %s" (buffer-substring (max 1 (- (point-max) 600)) (point-max))))
              (let (errors)
                (while (re-search-forward "^ *\\(?:■ *\\)?Error \\(?:(\\|in \\|enabling\\).*" nil t)
                  (push (match-string 0) errors))
                (dolist (text (delete-dups errors)) (ci-report "compile error" text)))))))
      (setq ci--to-compile nil))))
;; package.el looks up each file of a new package in the whole `load-path', to
;; load it again if another version is loaded. Skip that if no name matches.
(defun ci--some-file-loaded-p (desc &rest _)
  (let* ((name (lambda (file) (replace-regexp-in-string "\\.el.*" "" (file-name-nondirectory file))))
         (loaded (mapcar name (seq-filter #'stringp (mapcar #'car load-history)))))
    (seq-some (lambda (file) (member file loaded))
              (remove (format "%s-autoloads" (package-desc-name desc))
                      (mapcar name (directory-files-recursively (package-desc-dir desc) "\\.el\\'"))))))
(when (getenv "CI_INSTALL")
  (with-eval-after-load 'package
    (advice-add 'package--reload-previously-loaded :before-while #'ci--some-file-loaded-p)
    (advice-add 'package--compile :around
                (lambda (compile desc)
                  ;; These download a binary when first loaded, or install a package: only one process may do that.
                  (if (memq (package-desc-name desc) '(tsc tree-sitter-langs slime))
                      (funcall compile desc)
                    (push (directory-file-name (package-desc-dir desc)) ci--to-compile)))))
  (with-eval-after-load 'core-configuration-layer
    (advice-add 'configuration-layer//install-packages :after #'ci--compile-packages)))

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
