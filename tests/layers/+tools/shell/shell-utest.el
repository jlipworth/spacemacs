;;; shell-utest.el --- Shell layer behaviour tests -*- lexical-binding: t; -*-

;; Run after initializing the shell layer in an isolated Emacs.  No shell is
;; started: the functions which would start one are replaced.

(require 'cl-lib)
(require 'ert)
(require 'evil)

(defvar shell-default-shell)
(defvar shell-default-term-shell)
(defvar shell-pop-term-shell)
(defvar shell-default-width)
(defvar shell-default-position)
(defvar shell-default-height)
(defvar shell-default-full-span)
(defvar shell-pop-window-position)
(defvar shell-pop-window-size)
(defvar shell-pop-full-span)
(defvar auto-completion-idle-delay)
(defvar company-idle-delay)
(defvar shell-close-window-with-terminal)
(defvar spacemacs-vterm-history-file-location)
(defvar eat-shell)

(defmacro shell-test--recording (var functions &rest body)
  "Run BODY with FUNCTIONS replaced by ones which record their calls in VAR."
  (declare (indent 2))
  `(let (,var)
     (cl-letf ,(mapcar (lambda (function)
                         `((symbol-function ',function)
                           (lambda (&rest args)
                             (interactive)
                             (push (cons ',function args) ,var)
                             (current-buffer))))
                       functions)
       ,@body)))

(ert-deftest shell-default-pop-shell-starts-the-configured-shell ()
  "`SPC \\='' starts the program of `shell-default-shell', in a popup."
  (require 'shell-pop)
  (require 'term)
  (let ((shell-pop-term-shell "/opt/my-shell"))
    (shell-test--recording calls (eshell term ansi-term shell multi-term)
      (cl-letf (((symbol-function 'switch-to-buffer) #'ignore)
                ((symbol-function 'shell-pop)
                 (lambda (&rest _) (funcall (nth 2 shell-pop-shell-type)))))
        (pcase-dolist (`(,value . ,call)
                       '((eshell eshell nil)
                         (term term "/opt/my-shell")
                         (ansi-term ansi-term "/opt/my-shell")
                         (shell shell "*shell*")
                         (multi-term multi-term)))
          (ert-info ((symbol-name value) :prefix "shell-default-shell: ")
            (let ((shell-default-shell value)
                  shell-pop-shell-type shell-pop-internal-mode
                  shell-pop-internal-mode-buffer shell-pop-internal-mode-func)
              (setq calls nil)
              (call-interactively (lookup-key spacemacs-default-map "'"))
              (should (equal (car calls) call))
              ;; Each layout has its own popup shell.
              (should (string-prefix-p
                       (format "*%s-" (spacemacs//current-layout-name))
                       shell-pop-internal-mode-buffer)))))))))

(ert-deftest shell-pop-universal-argument-opens-in-the-current-window ()
  (require 'shell-pop)
  (shell-test--recording calls (eshell shell-pop)
    (spacemacs/shell-pop-eshell '(4))
    (should (equal calls '((eshell nil))))))

(ert-deftest shell-pop-settings-come-from-the-layer-variables ()
  (let ((shell-default-position 'right)
        (shell-default-height 45)
        (shell-default-term-shell "/opt/my-shell")
        (shell-default-full-span nil)
        shell-pop-window-position shell-pop-window-size shell-pop-term-shell
        (shell-pop-full-span t))
    (shell/init-shell-pop)
    (should (equal (list shell-pop-window-position shell-pop-window-size
                         shell-pop-term-shell shell-pop-full-span)
                   '(right 45 "/opt/my-shell" nil)))))

(ert-deftest shell-pop-width-applies-to-side-windows-only ()
  (save-window-excursion
    (delete-other-windows)
    (switch-to-buffer (generate-new-buffer "*shell-test*"))
    (unwind-protect
        (let ((shell-default-width 40)
              (wanted (/ (* (frame-width) 40) 100)))
          (select-window (split-window-right))
          (setq-local shell-pop--is-shell-buffer t)
          (let ((shell-pop-window-position 'bottom)
                (width (window-width)))
            (spacemacs/resize-shell-to-desired-width)
            (should (= (window-width) width))
            (should-not (= width wanted)))
          (let ((shell-pop-window-position 'right))
            (spacemacs/resize-shell-to-desired-width)
            (should (= (window-width) wanted))))
      (kill-buffer))))

(ert-deftest shell-projectile-shell-uses-the-configured-shell-at-the-root ()
  "`SPC p $' for each shell which has a projectile or own command."
  (require 'projectile)
  (let* ((root (file-name-as-directory (make-temp-file "shell-project" t)))
         (default-directory root))
    (unwind-protect
        (progn
          (make-directory "sub")
          (setq default-directory (concat root "sub/"))
          (cl-letf (((symbol-function 'projectile-acquire-root)
                     (lambda (&rest _) root))
                    ((symbol-function 'projectile-project-root)
                     (lambda (&rest _) root)))
            (shell-test--recording calls
                (projectile-run-eshell projectile-run-shell projectile-run-term
                                       projectile-run-vterm eat-project)
              (pcase-dolist (`(,value . ,command)
                             '((eshell . projectile-run-eshell)
                               (shell . projectile-run-shell)
                               (term . projectile-run-term)
                               (vterm . projectile-run-vterm)
                               (eat . eat-project)))
                (ert-info ((symbol-name value) :prefix "shell-default-shell: ")
                  (let ((shell-default-shell value))
                    (setq calls nil)
                    (call-interactively
                     (lookup-key spacemacs-default-map (kbd "p $")))
                    (should (equal (mapcar #'car calls) (list command)))))))
            (let (directory)
              (dolist (shell '(ansi-term multi-term))
                (setq directory nil)
                (cl-letf (((symbol-function shell)
                           (lambda () (interactive)
                             (setq directory default-directory))))
                  (let ((shell-default-shell shell))
                    (spacemacs/projectile-shell)))
                (should (equal directory root))))
            ;; The popup version starts there too.
            (let (directory)
              (cl-letf (((symbol-function 'spacemacs/default-pop-shell)
                         (lambda () (interactive)
                           (setq directory default-directory))))
                (call-interactively
                 (lookup-key spacemacs-default-map (kbd "p '"))))
              (should (equal directory root)))))
      (delete-directory root t))))

(ert-deftest shell-eshell-protects-its-prompt-and-jumps-to-it ()
  (require 'eshell)
  (save-window-excursion
    (let ((buffer (eshell 'new)))
      (unwind-protect
          (with-current-buffer buffer
            (goto-char (point-max))
            (let ((inhibit-field-text-motion t))
              (should (< (line-beginning-position) (point)))
              (should-error (delete-region (line-beginning-position) (point))
                            :type 'text-read-only))
            (insert "echo some-output")
            (eshell-send-input)
            (should (string-search "some-output\n" (buffer-string)))
            ;; Line motion stops behind the prompt.
            (goto-char (point-max))
            (let ((end (point)))
              (move-beginning-of-line 1)
              (should (= (point) end)))
            ;; Entering insert state on old output goes to the prompt.
            (evil-normal-state)
            (goto-char (point-min))
            (evil-insert-state)
            (should (= (point) (point-max)))
            ;; The current command line can be edited where point is.
            (insert "echo two")
            (evil-normal-state)
            (goto-char (- (point-max) 2))
            (evil-insert-state)
            (should (= (point) (- (point-max) 2)))
            ;; C-l clears the buffer.
            (goto-char (point-max))
            (delete-region (- (point) (length "echo two")) (point))
            (call-interactively (key-binding (kbd "C-l")))
            (should-not (string-search "some-output" (buffer-string))))
        (let (kill-buffer-query-functions)
          (kill-buffer buffer))))))

(ert-deftest shell-comint-clear-empties-the-buffer ()
  (require 'comint)
  (with-temp-buffer
    (comint-mode)
    ;; `shell-mode' itself needs a process.
    (run-hooks 'shell-mode-hook)
    (let (sent)
      (cl-letf (((symbol-function 'comint-send-string)
                 (lambda (_ string) (push string sent)))
                ((symbol-function 'comint-simple-send)
                 (lambda (_ command) (push command sent))))
        (insert (propertize "old output\n" 'read-only t))
        ;; Only the command itself, not every one which starts like it.
        (funcall comint-input-sender nil "clear-cache")
        (should (string-search "old output" (buffer-string)))
        (funcall comint-input-sender nil "  clear ")
        (should (equal (buffer-string) ""))
        (should (equal sent '("\n" "clear-cache")))))))

(ert-deftest shell-terminal-buffer-is-closed-when-its-process-ends ()
  (require 'term)
  (dolist (close-window '(nil t))
    (save-window-excursion
      (delete-other-windows)
      (split-window)
      (let* ((shell-close-window-with-terminal close-window)
             (buffer (generate-new-buffer "*shell-test-term*"))
             (process (make-pipe-process :name "shell-test" :buffer buffer
                                         :noquery t)))
        (unwind-protect
            (progn
              (switch-to-buffer buffer)
              (term-mode)
              (funcall (process-sentinel process) process "stopped\n")
              (should (buffer-live-p buffer))
              (funcall (process-sentinel process) process "finished\n")
              (should-not (buffer-live-p buffer))
              (should (= (count-windows) (if close-window 1 2))))
          (when (process-live-p process) (delete-process process))
          (when (buffer-live-p buffer) (kill-buffer buffer)))))))

(ert-deftest shell-vterm-history-search-lists-recent-commands-once ()
  (cl-flet ((candidates (text)
              (let ((spacemacs-vterm-history-file-location
                     (make-temp-file "shell-history" nil nil text)))
                (unwind-protect
                    (spacemacs//vterm-make-history-candidates)
                  (delete-file spacemacs-vterm-history-file-location)))))
    (should (equal (candidates "ls\nmake\ncd /tmp\n") '("cd /tmp" "make" "ls")))
    (should (equal (candidates "make\nls\nmake\n") '("make" "ls"))))
  (let ((map (make-sparse-keymap)))
    (spacemacs//vterm-bind-m-r map)
    (should (eq (lookup-key map (kbd "M-r"))
                'spacemacs/helm-vterm-search-history))))

(ert-deftest shell-multi-term-keys-move-through-the-terminals ()
  (require 'multi-term)
  (shell-test--recording calls (multi-term-next multi-term-prev)
    (dolist (key '("n" "N" "p"))
      (call-interactively (lookup-key spacemacs-term-mode-map key)))
    (should (equal (reverse (mapcar #'car calls))
                   '(multi-term-next multi-term-prev multi-term-prev)))))

(ert-deftest shell-eshell-does-not-complete-by-itself-on-remote-hosts ()
  (let ((auto-completion-idle-delay 0.3)
        (company-idle-delay 0.2))
    (with-temp-buffer
      (setq default-directory "/ssh:host:/tmp/")
      (spacemacs//toggle-shell-auto-completion-based-on-path)
      (should-not company-idle-delay)
      (setq default-directory "/tmp/")
      (spacemacs//toggle-shell-auto-completion-based-on-path)
      (should (equal company-idle-delay 0.3)))))

(ert-deftest shell-pop-gets-the-buffer-of-eat ()
  "`eat' only returns its buffer, but `shell-pop' uses the current one."
  (let ((buffer (generate-new-buffer "*shell-test-eat*")))
    (unwind-protect
        (cl-letf (((symbol-function 'eat) (lambda (&rest _) buffer)))
          (with-temp-buffer
            (spacemacs/shell-pop-eat '(4))
            (should (eq (current-buffer) buffer))))
      (kill-buffer buffer))))

(ert-deftest shell-eat-gets-the-terminal-shell-when-it-loads ()
  "Eat is loaded on first use and then runs `shell-default-term-shell'."
  (should-not (featurep 'eat))
  (let ((shell-default-term-shell "/opt/my-shell"))
    (require 'eat)
    (should (equal eat-shell "/opt/my-shell"))))
