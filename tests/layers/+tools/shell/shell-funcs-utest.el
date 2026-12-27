;;; shell-funcs-utest.el --- Shell layer tests -*- lexical-binding: t; -*-

;; Run after initializing the shell layer in an isolated Emacs.
;; The vterm tests need the compiled vterm module.

(require 'cl-lib)
(require 'ert)
(require 'evil)

(defvar shell-pop-internal-mode)
(defvar vterm--redraw-immediately)
(defvar vterm--redraw-timer)
(defvar vterm--process)

(defun shell-funcs-test--wait (predicate)
  "Handle process output until PREDICATE returns non-nil, for 10 s at most."
  (let ((end (+ (float-time) 10)) result)
    (while (not (or (setq result (funcall predicate)) (> (float-time) end)))
      (accept-process-output nil 0.05))
    result))

(defmacro shell-funcs-test--with-shell (process &rest body)
  "Run BODY with an interactive shell PROCESS in the directory \"a\".
The current directory of Emacs has the sub-directories \"a\" and \"b\"."
  (declare (indent 1))
  `(let* ((root (file-name-as-directory
                 (file-truename (make-temp-file "shell-funcs" t))))
          (default-directory root)
          (process-environment (append '("ENV=" "TERM=dumb")
                                       process-environment)))
     (make-directory "a")
     (make-directory "b")
     (unwind-protect
         (with-temp-buffer
           (let ((,process (let ((default-directory (concat root "a/")))
                             (make-process :name "shell-funcs" :noquery t
                                           :buffer (current-buffer)
                                           :connection-type 'pty
                                           :command
                                           ;; As term and vterm do.
                                           '("/bin/sh" "-c"
                                             "stty sane; PS1='ready> ' exec /bin/sh -i")))))
             (unwind-protect
                 (progn
                   (should (shell-funcs-test--wait
                            (lambda () (string-search "ready>" (buffer-string)))))
                   ,@body)
               (delete-process ,process))))
       (delete-directory root t))))

(ert-deftest spacemacs-shell-pop-cd-executes-no-part-of-a-command ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (require 'shell-pop)
  (require 'term)
  ;; Without its comment sign or its open quote, the rest is executed.
  (dolist (input (list (concat "# ; touch unexpected" (make-string 18 ?\C-b))
                       "touch unexpected &&\necho \""))
    (ert-info (input :prefix "Input: ")
      (shell-funcs-test--with-shell process
        (let ((shell-pop-internal-mode "ansi-term")
              (term-raw-map (make-sparse-keymap)))
          (process-send-string process input)
          (sleep-for 0.3)
          (shell-pop--cd-to-cwd (concat root "b/"))
          (sleep-for 0.3)
          (process-send-string process "\C-c")
          (sleep-for 0.3)
          (process-send-string process "touch done\n")
          (should (shell-funcs-test--wait
                   (lambda () (directory-files-recursively root "\\`done"))))
          (should-not (directory-files-recursively root "\\`unexpected")))))))

;; `process-running-child-p' takes all of these for a shell at its prompt.
(ert-deftest spacemacs-shell-pop-cd-interrupts-nothing ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (require 'shell-pop)
  (require 'term)
  (dolist (command '("exec sh -c 'echo $((40+2)); cat; echo survived >../log'"
                     "echo $((40+2)); read line; echo survived >../log"
                     "set +m; sh -c 'echo $((40+2)); cat; echo survived >../log'"))
    (ert-info (command :prefix "Command: ")
      (shell-funcs-test--with-shell process
        (let ((shell-pop-internal-mode "ansi-term")
              (term-raw-map (make-sparse-keymap)))
          (process-send-string process (concat command "\n"))
          (should (shell-funcs-test--wait
                   (lambda () (string-match-p "^42" (buffer-string)))))
          (should-not (process-running-child-p process))
          (shell-pop--cd-to-cwd (concat root "b/"))
          (process-send-string process "\n\C-d")
          (should (shell-funcs-test--wait
                   (lambda () (file-exists-p (concat root "log"))))))))))

(ert-deftest spacemacs-shell-pop-cd-only-when-needed ()
  (skip-unless (and (not (memq system-type '(windows-nt ms-dos)))
                    (or (file-directory-p "/proc/self")
                        (executable-find "lsof"))))
  (require 'shell-pop)
  (shell-funcs-test--with-shell process
    (let ((shell-pop-internal-mode "vterm")
          typed)
      (cl-letf (((symbol-function 'shell-pop--cd-to-cwd-vterm)
                 (lambda (directory) (push directory typed))))
        ;; The shell already is there.
        (shell-pop--cd-to-cwd (concat root "a"))
        (should-not typed)
        ;; Nothing is known about the shell on a remote host.
        (let ((default-directory "/ssh:host:/tmp/"))
          (shell-pop--cd-to-cwd "/ssh:host:/tmp/other/")
          (should-not typed))
        (shell-pop--cd-to-cwd (concat root "b"))
        (should (equal typed (list (concat root "b"))))
        ;; A program runs in the shell.
        (setq typed nil)
        (process-send-string process "sleep 20\n")
        (should (shell-funcs-test--wait
                 (lambda () (numberp (process-running-child-p process)))))
        (shell-pop--cd-to-cwd (concat root "b"))
        (should-not typed)
        (should (process-running-child-p process))))))

(ert-deftest spacemacs-eshell-truncates-its-buffer ()
  (require 'eshell)
  (require 'esh-mode)
  (should (memq 'eshell-truncate-buffer
                (default-value 'eshell-output-filter-functions))))

(ert-deftest spacemacs-shell-pop-knows-the-inferior-shell ()
  (require 'shell-pop)
  (let (shell-pop-shell-type shell-pop-internal-mode shell-pop-internal-mode-buffer
        shell-pop-internal-mode-func)
    (cl-letf (((symbol-function 'shell-pop) #'ignore))
      (spacemacs/shell-pop-inferior-shell nil)
      (should (equal shell-pop-internal-mode "shell"))
      (should (string-search "inferior-shell" shell-pop-internal-mode-buffer)))))

(ert-deftest spacemacs-shell-man-command ()
  (with-temp-buffer
    (setq-local comint-input-sender nil)
    (shell-comint-input-sender-hook)
    (let (topics sent)
      (cl-letf (((symbol-function 'man) (lambda (topic) (push topic topics)))
                ((symbol-function 'comint-send-string) #'ignore)
                ((symbol-function 'comint-simple-send)
                 (lambda (_ command) (push command sent))))
        (funcall comint-input-sender nil "manage.py runserver")
        (funcall comint-input-sender nil " man  ls "))
      (should (equal topics '("ls")))
      (should (equal sent '("manage.py runserver"))))))

(defun shell-funcs-test--line ()
  (buffer-substring-no-properties (line-beginning-position)
                                  (line-end-position)))

(ert-deftest spacemacs-vterm-keeps-the-position-while-reading ()
  (skip-unless (locate-library "vterm-module"))
  (require 'vterm)
  (let ((vterm-shell "/bin/sh")
        (process-environment (cons "ENV=" process-environment))
        (vterm-timer-delay 0.01)
        (buffer (generate-new-buffer "*shell-funcs*")))
    (cl-flet ((output (text)
                ;; Output that is not the echo of a key.
                (setq vterm--redraw-immediately nil)
                (vterm--filter vterm--process text)
                (shell-funcs-test--wait
                 (lambda () (null vterm--redraw-timer)))))
      (save-window-excursion
        (unwind-protect
            (progn
              (switch-to-buffer buffer)
              (vterm-mode)
              (set-process-query-on-exit-flag vterm--process nil)
              (should (shell-funcs-test--wait
                       (lambda () (string-match-p "[$#%] " (buffer-string)))))
              (output (mapconcat (lambda (n) (format "line %d\r\n" n))
                                 (number-sequence 1 200) ""))
              ;; On the line of the cursor, follow the output.
              (evil-normal-state)
              (output "more\r\n")
              (should (> (point) (- (point-max) 3)))
              ;; Both in the scrollback and on the screen, stay.
              (dolist (line '("line 50" "line 199"))
                (goto-char (point-min))
                (search-forward line)
                (beginning-of-line)
                (dotimes (_ 3) (output "more\r\n"))
                (should (equal (shell-funcs-test--line) line)))
              ;; Also when the oldest lines are deleted.
              (output (apply #'concat (make-list 900 "more\r\n")))
              (should (equal (shell-funcs-test--line) "line 199"))
              (evil-insert-state)
              (output "more\r\n")
              (should (> (point) (- (point-max) 3))))
          (let (kill-buffer-query-functions)
            (kill-buffer buffer)))))))
