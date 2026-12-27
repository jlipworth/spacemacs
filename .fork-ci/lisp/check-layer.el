;;; check-layer.el --- Check one layer in a started Spacemacs -*- lexical-binding: t; -*-
;; CI_LAYER is the layer, `distribution' for the default ones together, or
;; `all' for a whole group, which only checks the startup.

(defvar ci-layer (intern (getenv "CI_LAYER")))
(defvar ci-dirs
  (pcase ci-layer
    ('all nil)
    ('distribution (mapcar (lambda (d) (concat ci-root d)) '("core/" "layers/+spacemacs/" "layers/+distributions/")))
    (_ (list (file-name-as-directory (oref (configuration-layer/get-layer ci-layer) :dir))))))

(defun ci-own-p (file) (cl-some (lambda (d) (string-prefix-p d file)) ci-dirs))
(defun ci-rel (file) (file-relative-name file ci-root))

(define-error 'ci-timeout "Timed out")
(defmacro ci-try (check what &rest body)
  "Run BODY; report an error in it as CHECK about WHAT."
  (declare (indent 2))
  `(condition-case err
       (let ((inhibit-message t) (debug-on-error nil))
         (with-timeout (60 (signal 'ci-timeout nil)) ,@body))
     (ci-timeout (ci-report "timeout" (format "%s: %s" ,check ,what)))
     ((error quit) (ci-report ,check (format "%s: %S" ,what err)))))

;;;; Startup

;; isolate.el prints this instead of installing.  Packages which are really
;; missing are reported below.
(defun ci-check-installs (when ignored)
  (with-current-buffer "*Messages*"
    (goto-char (point-min))
    (while (re-search-forward "Error: CI: package \\(\\S-+\\) is not installed" nil t)
      (let* ((name (intern (match-string 1))) (pkg (configuration-layer/get-package name)))
        (when (and (package-installed-p name)
                   ;; A layer which was IGNORED and its dependencies are new.
                   (or (not ignored) (and pkg (oref pkg :owners)
                                          (not (cl-intersection ignored (oref pkg :owners))))))
          (ci-report (concat when " installs a package again") name))))))

(defun ci-own-package-p (pkg)
  (if (eq ci-layer 'distribution)
      (cl-some (lambda (o) (ci-own-p (concat (oref (configuration-layer/get-layer o) :dir) "/")))
               (oref pkg :owners))
    (memq ci-layer (oref pkg :owners))))

(defvar ci-not-installed nil)
(defun ci-check-packages (check)
  "Report packages of the layer that are used, but not installed, as CHECK."
  (dolist (name configuration-layer--used-packages)
    (let ((pkg (configuration-layer/get-package name)))
      (when (and (ci-own-package-p pkg) (cfgl-package-used-p pkg)
                 (not (memq (oref pkg :location) '(built-in site local)))
                 (not (stringp (oref pkg :location)))
                 (not (package-installed-p name))
                 (not (memq name ci-not-installed)))
        (push name ci-not-installed)
        (ci-report check name)))))

(ci-check-startup "startup")
(ci-check-installs "startup" nil)

(ci-decline-questions)
(ci-check-packages "package not installed")

;;;; Keys bound twice

(defun ci-key (mode key) (format "SPC %s%s" (if mode (format "m [%s] " mode) "") key))

(let ((seen (make-hash-table :test 'equal)) (told nil))
  (dolist (binding (reverse ci-bindings))
    (pcase-let ((`(,scope ,key ,command ,file) binding))
      (when (string-prefix-p (concat ci-root "layers/") file)
        (push (cons command file) (gethash (cons scope key) seen)))))
  (maphash
   (lambda (where uses)
     (let ((commands (delete-dups (mapcar #'car uses))))
       (when (and (cdr commands) (cl-some (lambda (use) (ci-own-p (cdr use))) uses)
                  ;; Overriding the distribution is what layers are for.
                  (if (eq ci-layer 'distribution)
                      (= 1 (length (delete-dups (mapcar (lambda (use) (file-name-directory (cdr use))) uses))))
                    (cl-every (lambda (use) (not (string-match-p "/\\+spacemacs/\\|/\\+distributions/" (cdr use)))) uses)))
         (unless (member (cons (cdr where) commands) told)
          (push (cons (cdr where) commands) told)
          (ci-report "key bound twice"
                    (format "%s: %s" (ci-key (car where) (cdr where))
                            (mapconcat (lambda (use) (format "%s (%s)" (if (symbolp (car use)) (car use) "a form")
                                                             (ci-rel (cdr use))))
                                       (reverse uses) ", ")))))))
   seen))

;;;; Every package of the layer loads, and every bound command exists

(defun ci-own-packages ()
  (cl-remove-if-not
   (lambda (name)
     (let ((pkg (configuration-layer/get-package name)))
       (and (cfgl-package-used-p pkg) (not (oref pkg :lazy-install))
            (ci-own-package-p pkg))))
   configuration-layer--used-packages))

(unless (eq ci-layer 'all)
  (dolist (name (ci-own-packages))
    (ci-try "package does not load" name
      (unless (require name nil t)
        ;; Many layers use a package without a library just to hold settings.
        (dolist (dir ci-dirs)
          (let ((local (format "%slocal/%s" dir name)))
            (when (and (file-directory-p local)
                       (not (directory-files local nil (format "\\`%s" name))))
              (error "There is no such library"))))
        (when (assq name package-alist)
          (ci-report "note" (format "no library named %s" name))))))
  (let (missing)
    (dolist (binding ci-bindings)
      (pcase-let ((`(,scope ,key ,command ,file) binding))
        (when (and (symbolp command) (ci-own-p file))
          (when (autoloadp (symbol-function command))
            (ci-try "command does not load" (format "SPC %s %s" key command)
              (autoload-do-load (symbol-function command) command)))
          (unless (or (commandp command) (keymapp (symbol-function command)))
            (push (list scope key command file) missing)))))
    ;; The command may be in another file of its package: load those, too.
    (when missing
      (let ((names (mapcar (lambda (m) (symbol-name (nth 2 m))) missing)))
        (dolist (name configuration-layer--used-packages)
          (when-let* ((desc (cadr (assq name package-alist))) (dir (package-desc-dir desc)))
            (dolist (file (and (stringp dir) (directory-files dir t "\\.el\\'")))
              (when (with-temp-buffer
                      (insert-file-contents file)
                      (cl-some (lambda (n) (goto-char (point-min))
                                 (re-search-forward (concat "(\\(?:cl-\\)?def[a-z-]+ +'?" (regexp-quote n) "[ \n]") nil t))
                               names))
                (ignore-errors (load (file-name-sans-extension file) t t))))))))
    (let (done)
      (dolist (m (reverse missing))
        (unless (or (commandp (nth 2 m)) (member (cdr m) done))
          (push (cdr m) done)
          (ci-report "key bound to a missing command"
                     (format "%s: %s (%s)" (ci-key (car m) (nth 1 m)) (nth 2 m) (ci-rel (nth 3 m)))))))))

;;;; Every major mode of the layer starts, with all its hooks

;; Emacs only logs errors of `MODE-local-vars-hook', where layers set up their
;; backends.
(defun ci-check-local-vars (mode)
  "Report the errors logged since the start of MODE."
  (with-current-buffer "*Messages*"
    (goto-char (point-max))
    (let ((end (point)))
      (search-backward (format "Starting %s\n" mode))
      (while (re-search-forward "^File local-variables error: \\(.*?\\)\\(?: \\[[0-9]+ times\\]\\)?$" end t)
        (ci-report "mode does not start" (format "%s: %s" mode (match-string 1)))))))

(let (modes)
  (dolist (binding ci-bindings)
    (cond ((not (symbolp (car binding)))
           (when (ci-own-p (nth 3 binding))
             (ci-report "keys for an invalid mode" (format "%S in %s" (car binding) (ci-rel (nth 3 binding))))))
          ((and (car binding) (ci-own-p (nth 3 binding))) (cl-pushnew (car binding) modes))))
  ;; Starting a language server is for a real session: it asks questions.
  (dolist (command '(lsp lsp-deferred eglot eglot-ensure))
    (advice-add command :override #'ignore))
  (dolist (mode modes)
    (when (and (fboundp mode) (string-suffix-p "-mode" (symbol-name mode)) (not (memq mode minor-mode-list))
               ;; These belong to a process.
               (not (string-match-p "inferior\\|repl\\|comint\\|shell-mode\\|interactive" (symbol-name mode)))
               (or (get mode 'derived-mode-parent) (autoloadp (symbol-function mode))))
      (let ((file (expand-file-name (format "sample-%s" mode) temporary-file-directory)))
        (ci-try "mode does not start" mode
          (message "Starting %s" mode)
          (with-current-buffer (generate-new-buffer " *ci*")
            (setq buffer-file-name file)
            (unwind-protect
                (progn (funcall mode) (font-lock-ensure))
              (ci-check-local-vars mode)
              (set-buffer-modified-p nil)
              (let ((kill-buffer-query-functions nil)) (kill-buffer)))))))))

;;;; Compiler warnings which are always mistakes

(defconst ci-always-bugs
  "called with [0-9]+ arguments?, but\\|with empty body\\|that may never match\\|Malformed\\|attempt to \\(?:set\\|let-bind\\) \\(?:constant\\|nonvariable\\)\\|Duplicate\\|defined multiple times\\|misplaced interactive\\|used not within backquote")

(unless (eq ci-layer 'all)
  (let ((out (make-temp-file "ci-elc" t)))
    (cl-letf* ((byte-compile-dest-file-function
                (lambda (file) (expand-file-name (concat (md5 file) ".elc") out)))
               (current nil)
               ((symbol-function 'byte-compile-log-warning)
                (lambda (text &optional _fill level)
                  (when (or (eq level :error)
                            (and (string-match-p ci-always-bugs (format "%s" text))
                                 ;; From macros of evil and use-package.
                                 (not (string-match-p "memql\\|Malformed function .(\\[remap" (format "%s" text)))))
                    (ci-report "compiler" (format "%s: %s" (ci-rel current) text))))))
      (dolist (dir ci-dirs)
        (dolist (file (directory-files-recursively dir "\\.el\\'" nil (lambda (d) (not (string-match-p "/\\(?:libs\\|local\\|templates\\)\\'" d)))))
          (setq current file)
          (ci-try "file does not compile" (ci-rel file)
            (unless (byte-compile-file file) (error "No result"))))))))

;;;; Reloading the dotfile, like SPC f e R

;; It only shows a warning when it does not reload.
(let ((layers (copy-sequence configuration-layer--used-layers)) done)
  (dolist (step '(configuration-layer/load dotspacemacs/user-config))
    (advice-add step :after (lambda (&rest _) (push step done))))
  (ci-try "dotfile reload" "SPC f e R" (dotspacemacs/sync-configuration-layers))
  (dolist (step '(configuration-layer/load dotspacemacs/user-config))
    (unless (memq step done) (ci-report "dotfile reload" (format "%s did not run" step))))
  (let ((added (cl-set-difference configuration-layer--used-layers layers)))
    ;; In a group it is reported for the layer which does it.
    (unless (eq ci-layer 'all)
      (dolist (layer added) (ci-report "reload adds a layer" layer)))
    (ci-check-installs "reload" added)
    (ci-check-packages "package used after a reload, but not installed")))
(ci-check-startup "reload")

(ci-report "done" ci-layer)
(kill-emacs 0)
