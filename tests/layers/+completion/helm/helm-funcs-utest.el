;;; helm-funcs-utest.el --- Helm layer tests -*- lexical-binding: t; -*-

;; Run after initializing the Helm layer in an isolated Emacs.

(require 'ert)
(require 'helm)

(defun helm-funcs-test--key (keys)
  (lookup-key spacemacs-default-map (kbd keys)))

(ert-deftest spacemacs-helm-search-current-buffer-keys ()
  (dolist (binding '(("s s" . lazy-helm/spacemacs/helm-occur)
                     ("s S" . lazy-helm/spacemacs/helm-occur-region-or-symbol)))
    (should (eq (helm-funcs-test--key (car binding)) (cdr binding)))
    (should (evil-get-command-property (cdr binding) :jump))))

(ert-deftest spacemacs-helm-search-tool-has-a-command ()
  (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t)))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-file-do" '("rg" "ack" "ag" "grep") nil)
                'spacemacs/helm-file-do-ag))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-files-do" '("rg" "ag") t)
                'spacemacs/helm-files-do-rg-region-or-symbol))
    (should-error (spacemacs//helm-do-search-find-tool
                   "helm-file-do" '("rg") nil)
                  :type 'user-error))
  (cl-letf (((symbol-function 'executable-find)
             (lambda (tool &rest _) (equal tool "ag"))))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-dir-do" '("rg" "ag") nil)
                'spacemacs/helm-dir-do-ag))))

(ert-deftest spacemacs-helm-lazy-commands-keep-the-prefix-argument ()
  (let (received)
    (cl-letf (((symbol-function 'spacemacs/set-leader-keys) #'ignore)
              ((symbol-function 'helm-funcs-test-command)
               (lambda (arg) (interactive "P") (push arg received))))
      (eval '(spacemacs||set-helm-key "o" helm-funcs-test-command) t)
      (let ((prefix-arg '(4)))
        (command-execute 'lazy-helm/helm-funcs-test-command))
      (command-execute 'lazy-helm/helm-funcs-test-command)
      (should (equal received '(nil (4)))))))

(ert-deftest spacemacs-helm-delayed-keys-override-only-the-defaults ()
  (cl-letf (((symbol-function 'dotspacemacs/user-config)
             (lambda ()
               (spacemacs/set-leader-keys
                 "hdk" 'ignore
                 dotspacemacs-emacs-command-key 'ignore))))
    (run-hooks 'emacs-startup-hook))
  (should (eq (helm-funcs-test--key "h d a") 'lazy-helm/helm-apropos))
  ;; A dotfile reload evaluates the default bindings again.
  (spacemacs/set-leader-keys "hda" 'apropos-command)
  (let ((key (helm-funcs-test--key "h d k")))
    (run-hooks 'configuration-layer-post-load-hook)
    (spacemacs/set-leader-keys "hdk" key))
  ;; Installing a layer lazily runs this hook too, but not the user-config.
  (should (eq (helm-funcs-test--key dotspacemacs-emacs-command-key) 'ignore))
  (should (eq (helm-funcs-test--key "h d a") 'lazy-helm/helm-apropos))
  (should (eq (helm-funcs-test--key "h d F") 'lazy-helm/spacemacs/helm-faces))
  (should (eq (helm-funcs-test--key "f e l") 'find-library))
  (should (eq (helm-funcs-test--key "h d t") 'describe-text-properties))
  (should (eq (helm-funcs-test--key "h d T") 'lazy-helm/describe-theme))
  (should (eq (helm-funcs-test--key "h d k") 'ignore)))

(ert-deftest spacemacs-helm-ag-output-uses-a-pipe ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (let* ((output "")
         (proc (spacemacs//helm-ag-pipe-output
                (lambda (_dir)
                  (start-file-process
                   "helm-funcs-test" nil "sh" "-c"
                   "test -t 0 && echo tty-in; test -t 1 || echo pipe-out"))
                default-directory)))
    (set-process-filter proc (lambda (_ string)
                               (setq output (concat output string))))
    (while (accept-process-output proc 5))
    (should (equal output "tty-in\npipe-out\n"))))

(ert-deftest spacemacs-helm-sessions-restore-the-display ()
  "The display settings survive nested, resumed and failed sessions."
  (dolist (session '((prepare restore)
                     ;; nested
                     (prepare prepare restore restore)
                     ;; nested resume, which does not run the init hook
                     (prepare restore restore)
                     ;; failed before the cleanup, followed by another session
                     (prepare prepare restore)
                     ;; resumed
                     (restore)))
    (let ((display-buffer-alist '(("a" (display-buffer-same-window))))
          (popwin-mode t)
          spacemacs--helm-display-state)
      (cl-letf (((symbol-function 'popwin-mode)
                 (lambda (&optional arg) (setq popwin-mode (not (eql arg -1))))))
        (dolist (step session)
          (pcase step
            ('prepare (spacemacs//helm-prepare-display)
                      (should-not display-buffer-alist))
            ('restore (spacemacs//helm-restore-display)))))
      (ert-info ((format "%S" session))
        (should popwin-mode)
        (should (equal display-buffer-alist
                       '(("a" (display-buffer-same-window)))))))))

(ert-deftest spacemacs-helm-closing-forgets-the-follow-action ()
  "Helm would run it later, without a session, and show an error."
  (let ((before (copy-sequence timer-idle-list))
        in-session)
    (cl-labels ((waiting () (length (cl-set-difference timer-idle-list before)))
                (session (buffer body &rest args)
                  (cl-letf (((symbol-function 'helm-read-from-minibuffer)
                             (lambda (&rest _)
                               (funcall body)
                               (setq helm--quit t))))
                    (apply #'helm :buffer buffer
                           :sources (helm-build-sync-source "test"
                                      :candidates '("a" "b"))
                           args)))
                (follow () (helm--execute-persistent-action-when-idle 60)))
      ;; The second session must be able to follow the selection again.
      (dotimes (_ 2)
        (session "*helm follow test*"
                 (lambda () (follow) (push (waiting) in-session)))
        (should (= (waiting) 0)))
      (should (equal in-session '(1 1)))
      ;; A nested session leaves the action of the outer one alone.
      (session "*helm follow test*"
               (lambda ()
                 (follow)
                 (session "*helm nested test*" #'ignore :allow-nest t)
                 (should helm-alive-p)
                 (should (= (waiting) 1))))
      (should (= (waiting) 0)))))

(ert-deftest spacemacs-helm-transient-state-actions ()
  (let (selected)
    (cl-letf (((symbol-function 'helm-select-nth-action)
               (lambda (n) (push n selected))))
      (dotimes (n 10)
        (funcall (intern (format "spacemacs/helm-action-%d" (1+ n))))))
    (should (equal (nreverse selected) (number-sequence 0 9)))))

(ert-deftest spacemacs-helm-idle-load-in-pieces ()
  "Load one library per idle timer, go on after errors, stop once Helm is in."
  (dolist (case '((nil a b c helm)      ; nothing else happens
                  (b a b)))             ; the user starts Helm during b
    (let ((debug-on-error nil)
          timers loaded)
      ;; `features' is not special, so `let' would bind it lexically.
      (cl-letf (((symbol-value 'features) (remq 'helm features))
                ((symbol-function 'run-with-idle-timer)
                 (lambda (_secs _repeat function &rest args)
                   (push (cons function args) timers)))
                ((symbol-function 'require)
                 (lambda (library &rest _)
                   (push library loaded)
                   (when (memq library (list 'helm (car case)))
                     (push 'helm features))
                   (when (eq library 'a) (error "Broken library")))))
        (spacemacs//helm-load-when-idle '(a b c helm))
        (should (equal loaded '(a)))
        (while timers
          (should-not (cdr timers))
          (apply (pop timers))))
      (should (equal (nreverse loaded) (cdr case))))))

(ert-deftest spacemacs-helm-idle-libraries-exist ()
  (should (eq (car (last spacemacs--helm-idle-libraries)) 'helm))
  (dolist (library spacemacs--helm-idle-libraries)
    (should (locate-library (symbol-name library)))))

;; Searching.  `helm-do-ag' and `helm-do-grep-1' would start the search, so
;; record what they were given instead.

(defun helm-funcs-test--searches (command)
  "Run COMMAND and return the searches it starts.
Each one is (COMMAND-LINE DIRECTORY INPUT)."
  (require 'helm-ag)
  (let (searches)
    (cl-letf (((symbol-function 'helm-do-ag)
               (lambda (&optional dir &rest _)
                 (push (list helm-ag-base-command dir
                             (helm-ag--insert-thing-at-point
                              helm-ag-insert-at-point))
                       searches)))
              ((symbol-function 'executable-find)
               (lambda (tool &rest _) (member tool '("rg" "ack")))))
      (funcall command))
    (nreverse searches)))

(defmacro helm-funcs-test--with-project (&rest body)
  "Run BODY in a buffer visiting a file of a project, with `root' bound."
  (declare (indent 0))
  `(let* ((root (file-name-as-directory
                 (file-truename (make-temp-file "helm-funcs-test" t))))
          (sub (file-name-as-directory (expand-file-name "sub" root))))
     (make-directory sub)
     (write-region "" nil (expand-file-name ".projectile" root))
     (unwind-protect
         (with-temp-buffer
           (setq default-directory sub)
           ,@body)
       (delete-directory root t))))

(ert-deftest spacemacs-helm-search-command-lines ()
  (require 'projectile)
  (let ((rg "rg --smart-case --no-heading --color=never --line-number")
        (dotspacemacs-search-tools '("ag" "rg" "grep"))
        (projectile-enable-caching nil))
    (helm-funcs-test--with-project
      (let ((spacemacs-helm-rg-max-column-number 80))
        (should (equal (helm-funcs-test--searches
                        #'spacemacs/helm-project-smart-do-search)
                       `((,(concat rg " --max-columns=80") ,root ""))))
        (should (equal (helm-funcs-test--searches
                        #'spacemacs/helm-dir-smart-do-search)
                       `((,(concat rg " --max-columns=80") ,sub "")))))
      (let ((spacemacs-helm-rg-max-column-number nil))
        (should (equal (helm-funcs-test--searches #'spacemacs/helm-files-do-rg)
                       `((,rg nil "")))))
      (should (equal (helm-funcs-test--searches #'spacemacs/helm-project-do-ack)
                     `(("ack --nocolor --nogroup" ,root "")))))))

(ert-deftest spacemacs-helm-search-input-is-quoted ()
  (require 'pcre2el)
  (with-temp-buffer
    (emacs-lisp-mode)
    (transient-mark-mode 1)
    (insert "foo* (a.b)")
    (goto-char (point-min))
    (should (equal (nth 2 (car (helm-funcs-test--searches
                                #'spacemacs/helm-files-do-rg-region-or-symbol)))
                   "foo\\*"))
    ;; The region wins over the symbol at point.
    (goto-char 6)
    (push-mark (point-max) t t)
    (should (equal (nth 2 (car (helm-funcs-test--searches
                                #'spacemacs/helm-files-do-rg-region-or-symbol)))
                   "\\(a\\.b\\)"))
    ;; `helm-occur' takes Emacs regexps.
    (let (input)
      (cl-letf (((symbol-function 'helm-multi-occur-1)
                 (lambda (_buffers &optional string) (setq input string))))
        (spacemacs/helm-occur-region-or-symbol)
        (should (equal input "(a\\.b)"))
        (deactivate-mark)
        (goto-char (point-min))
        (spacemacs/helm-occur-region-or-symbol)
        (should (equal input "foo\\*"))
        ;; Without the input the prompt starts empty.
        (spacemacs/helm-occur)
        (should-not input)))))

(ert-deftest spacemacs-helm-search-in-buffers ()
  (require 'helm-ag)
  (let ((dotspacemacs-search-tools '("rg" "ack"))
        found)
    (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t))
              ((symbol-function 'helm-do-ag)
               (lambda (&rest _)
                 (push (list (car (split-string helm-ag-base-command))
                             helm-ag--buffer-search)
                       found))))
      (spacemacs/helm-buffers-smart-do-search)
      (setq dotspacemacs-search-tools '("ack" "rg"))
      (spacemacs/helm-buffers-smart-do-search))
    (should (equal found '(("ack" t) ("rg" t))))))

(ert-deftest spacemacs-helm-resume-shows-the-last-results ()
  (let (shown buffers)
    (cl-letf (((symbol-function 'switch-to-buffer-other-window)
               (lambda (name) (push name shown)))
              ((symbol-function 'helm-resume)
               (lambda (name) (push (list 'resume name) shown)))
              ((symbol-function 'message) #'ignore))
      (unwind-protect
          (progn
            (spacemacs/resume-last-search-buffer)
            (should-not shown)
            ;; A saved result buffer is preferred to resuming the session.
            (dolist (name '("*hgrep*" "*helm-ag*" "*helm ag results*"))
              (push (get-buffer-create name) buffers)
              (spacemacs/resume-last-search-buffer)))
        (mapc #'kill-buffer buffers)))
    (should (equal shown '("*helm ag results*" (resume "*helm-ag*")
                           "*hgrep*")))))

(ert-deftest spacemacs-helm-grep-searches-the-files-of-buffers ()
  (require 'pcre2el)
  (require 'helm-grep)
  (let* ((root (file-name-as-directory
                (file-truename (make-temp-file "helm-funcs-test" t))))
         (file (expand-file-name "a.el" root))
         (buffer (find-file-noselect file))
         (other (generate-new-buffer "helm-funcs-test-no-file"))
         call)
    (unwind-protect
        (save-window-excursion
          (switch-to-buffer buffer)
          (insert "foo*")
          (goto-char (point-min))
          (cl-letf (((symbol-function 'helm-do-grep-1)
                     (lambda (targets &optional _recurse _zgrep _exts
                                      _default input)
                       (setq call (list targets input)))))
            (spacemacs/helm-buffers-do-grep-region-or-symbol)
            (should (member file (car call)))
            (should-not (memq nil (car call)))
            (should (equal (cadr call) "foo\\*"))
            (spacemacs/helm-file-do-grep)
            (should (equal call (list (list file) nil)))))
      (with-current-buffer buffer (set-buffer-modified-p nil))
      (kill-buffer buffer)
      (kill-buffer other)
      (delete-directory root t))))

(ert-deftest spacemacs-helm-marked-buffers-fill-the-windows ()
  (require 'winum)
  (let ((buffers (mapcar (lambda (i)
                           (get-buffer-create (format "helm-funcs-test-%d" i)))
                         '(1 2 3 4)))
        (winum winum-mode))
    (unwind-protect
        ;; winum does not number the windows of a batch Emacs.
        (cl-letf (((symbol-function 'winum--ignore-window-p) #'ignore))
         (save-window-excursion
           (winum-mode 1)
           (delete-other-windows)
           (split-window-right)
           (split-window-below)
           (winum--update)
           (select-window (winum-get-window-by-number 2))
           ;; Start in the current window and wrap around.  There is no window
           ;; for the fourth buffer.
           (spacemacs//helm-open-buffers-in-windows buffers)
           (should (equal (mapcar (lambda (n)
                                    (window-buffer
                                     (winum-get-window-by-number n)))
                                  '(2 3 1))
                          (seq-take buffers 3)))))
      (unless winum (winum-mode -1))
      (mapc #'kill-buffer buffers))))

(ert-deftest spacemacs-helm-find-files-edit-opens-wdired-on-the-file ()
  (require 'helm-files)
  (should (eq (lookup-key helm-find-files-map (kbd "C-c C-e"))
              'spacemacs/helm-find-files-edit))
  (let* ((root (file-name-as-directory
                (file-truename (make-temp-file "helm-funcs-test" t))))
         (file (expand-file-name "b.txt" root)))
    (dolist (name '("a.txt" "b.txt" "c.txt"))
      (write-region "" nil (expand-file-name name root)))
    (unwind-protect
        (save-window-excursion
          (cl-letf (((symbol-function 'helm-exit-and-execute-action)
                     (lambda (action) (funcall action file))))
            (call-interactively #'spacemacs/helm-find-files-edit))
          (should (eq major-mode 'wdired-mode))
          (should (equal (dired-get-filename) file))
          (set-buffer-modified-p nil)
          (kill-buffer))
      (delete-directory root t))))

(ert-deftest spacemacs-helm-describes-libraries-without-searching-for-each ()
  (require 'helm-mode)
  (require 'helm-elisp)
  (require 'find-func)
  (require 'jka-compr)
  (let* ((root (file-truename (make-temp-file "helm-library-test" t)))
         (one (expand-file-name "one" root))
         (two (expand-file-name "two" root))
         (load-path `(,one ,(expand-file-name "missing" root) ,two ,@load-path))
         (find-library-source-path nil)
         helm--locate-library-cache
         (helm--locate-library-doc-cache (make-hash-table :test #'equal)))
    (unwind-protect
        (progn
          (mapc #'make-directory (list one two))
          (write-region ";;; t-a.el --- First  -*- lexical-binding: t; -*-\n" nil
                        (expand-file-name "t-a.el" one))
          (write-region ";;; t-a.el --- Second\n" nil (expand-file-name "t-a.el" two))
          (write-region "" nil (expand-file-name "t-a.elc" one))
          (write-region "Not a library\n" nil (expand-file-name "t-b" one))
          (write-region (concat ";;; t-b.el --- Größe  -*- lexical-binding: t; -*-\n"
                                ;; More than is read, also when compressed.
                                (mapconcat (lambda (n) (md5 (number-to-string n)))
                                           (number-sequence 1 200) "\n"))
                        nil (expand-file-name "t-b.el.gz" two))
          (write-region ";;; t-c.el --- -*- lexical-binding: t; -*-\n" nil
                        (expand-file-name "t-c.el.gz" two))
          (should (< 1024 (file-attribute-size
                           (file-attributes (expand-file-name "t-b.el.gz" two)))))
          ;; The order of `find-library-suffixes' counts, and unreadable files
          ;; are skipped.
          (write-region "" nil (expand-file-name "t-d.el" one))
          (write-region "" nil (expand-file-name "t-d.so" one))
          ;; Root can read it, so the description is the same.
          (write-region ";;; t-e.el --- -dash\n" nil (expand-file-name "t-e.el" one))
          (set-file-modes (expand-file-name "t-e.el" one) 0)
          (write-region ";;; t-e.el --- -dash\n" nil (expand-file-name "t-e.el.gz" two))
          (let ((expected (mapcar (lambda (name) (cons name (find-library-name name)))
                                  '("t-a" "t-b" "t-c" "t-d" "t-e"))))
            (cl-letf (((symbol-function 'find-library-name)
                       (lambda (name) (error "Searched for %s" name)))
                      ;; Without zlib, Helm has to start one.
                      ((symbol-function 'jka-compr-partial-uncompress)
                       (if (and (fboundp 'zlib-available-p) (zlib-available-p))
                           (lambda (&rest _) (error "Started a program"))
                         (symbol-function 'jka-compr-partial-uncompress))))
              (let ((describe (helm-completion-library-affixation nil)))
                (dolist (case '(("t-a" "First") ("t-b" "Größe") ("t-c" "Not documented")
                                ("t-e" "dash")))
                  (should (string-suffix-p
                           (concat " " (cadr case))
                           (get-text-property
                            0 'display (nth 2 (funcall describe (car case))))))))
              (dolist (library expected)
                (should (equal (cdr (assoc (car library) helm--locate-library-cache))
                               (cdr library))))
              ;; `helm-locate-library' uses this list, and clears the cache
              ;; before when it has a prefix argument.
              (setq helm--locate-library-cache nil)
              (helm-locate-library-scan-list)
              (should (assoc "t-a" helm--locate-library-cache)))))
      (delete-directory root t))))

;;; helm-funcs-utest.el ends here
