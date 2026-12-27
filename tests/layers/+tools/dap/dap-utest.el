;;; dap-utest.el --- Unit tests for the DAP layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with `dap-mode' and `lsp-mode' on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst dap-test--layer-dir
  (expand-file-name "../../../../layers/+tools/dap/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun dap-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "dap-utest-" nil ".el"))
        (state (make-temp-file "dap-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                ,form)
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))

(ert-deftest dap-init-stays-deferred-across-lsp-load-and-registers-keys ()
  (dap-test--run-isolated
   `(let ((global-keys nil)
          (major-keys nil)
          (global-prefixes nil)
          (major-prefixes nil))
      (defmacro spacemacs|add-toggle (name &rest _)
        `(defun ,(intern (format "spacemacs/toggle-%s-on" name)) () nil))
      (defun spacemacs/declare-prefix (&rest args) (push args global-prefixes))
      (defun spacemacs/set-leader-keys (&rest args) (push args global-keys))
      (defun spacemacs/declare-prefix-for-mode (mode prefix name)
        (push (list mode prefix name) major-prefixes))
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest args)
        (push (cons mode args) major-keys))
      (load ,(expand-file-name "config.el" dap-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" dap-test--layer-dir) nil t)
      (add-to-list 'spacemacs--dap-supported-modes 'python-mode)
      (dap/init-dap-mode)
      ;; `dap-mode' and `dap-ui' must NOT load at init.
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-ui))
      ;; Global keys and autoloads are registered immediately.
      (should global-keys)
      (should (autoloadp (symbol-function 'dap-breakpoint-toggle)))
      (should (autoloadp (symbol-function 'dap-switch-stack-frame)))
      (should (autoloadp (symbol-function 'dap-ui-breakpoints)))
      (should (autoloadp (symbol-function 'dap-ui-expressions-add)))
      ;; `evil-evilified-state' must NOT be autoloaded from `dap-mode'.
      (should-not (fboundp 'evil-evilified-state))
      ;; No duplicate `"det"` and no removed `dap-ui-inspect*` / `dap-switch-frame`.
      (let* ((flat (car global-keys))
             (pairs (cl-loop for (k v) on flat by #'cddr collect (cons k v))))
        (should (= 1 (cl-count "det" pairs :key #'car :test #'equal)))
        (should (eq (cdr (assoc "det" pairs)) #'dap-eval-thing-at-point))
        (should (eq (cdr (assoc "dea" pairs)) #'dap-ui-expressions-add))
        (should (eq (cdr (assoc "dSf" pairs)) #'dap-switch-stack-frame))
        (should (equal (mapcar (lambda (key) (cdr (assoc key pairs)))
                               '("ddd" "dc" "ds" "di" "do" "dbb"))
                       '(dap-debug dap-continue dap-next dap-step-in
                         dap-step-out dap-breakpoint-toggle)))
        ;; Everything but the transient state works before DAP is loaded.
        (load "dap-mode-autoloads" nil t)
        (dolist (pair pairs)
          (should (or (commandp (cdr pair))
                      (eq (cdr pair) 'spacemacs/toggle-dap-mouse))))
        (should-not (assoc "dIi" pairs))
        (should-not (assoc "dv" pairs)))
      ;; Loading `lsp-mode' registers major-mode DAP keys WITHOUT loading `dap-mode'/`dap-ui'.
      (let ((fake-lsp (expand-file-name "lsp-mode.el" temporary-file-directory)))
        (with-temp-file fake-lsp (insert "(defvar lsp-mode-map (make-sparse-keymap))\n"
                                         "(provide 'lsp-mode)\n"))
        (load fake-lsp nil t))
      (should-not (featurep 'dap-mode))
      (should-not (featurep 'dap-ui))
      (should (assq 'python-mode major-keys))
      (should (member '(python-mode "md" "debug") major-prefixes)))))

(defconst dap-test--load-layer
  `(progn
     (dolist (package '("lsp-mode" "lsp-treemacs" "treemacs" "dap-mode"))
       (load (concat package "-autoloads") nil t))
     (defmacro spacemacs|add-toggle (name &rest props)
       `(progn (defun ,(intern (format "spacemacs/toggle-%s-on" name)) ()
                 ,(plist-get props :on))
               (defun ,(intern (format "spacemacs/toggle-%s-off" name)) ()
                 ,(plist-get props :off))))
     (dolist (f '(spacemacs/declare-prefix spacemacs/set-leader-keys
                  spacemacs/declare-prefix-for-mode
                  spacemacs/set-leader-keys-for-major-mode))
       (defalias f #'ignore))
     (dolist (file '("funcs.el" "config.el" "packages.el"))
       (load (expand-file-name file ,dap-test--layer-dir) nil t))
     (dap/init-dap-mode)
     (require 'lsp-mode)
     (defun test-open (name)
       "Visit a new file NAME like a buffer managed by LSP."
       (let ((file (expand-file-name name temporary-file-directory)))
         (write-region "one\ntwo\nthree\n" nil file nil 'quiet)
         (set-buffer (find-file-noselect file))
         (setq-local lsp-managed-mode t)
         (run-hooks 'lsp-after-open-hook)
         (current-buffer)))
     (defun test-save-breakpoint (name position)
       "Save a breakpoint for file NAME at POSITION."
       (let ((table (make-hash-table :test 'equal)))
         (puthash (expand-file-name name temporary-file-directory)
                  (list (list :point position)) table)
         (with-temp-file dap-breakpoints-file
           (prin1 table (current-buffer)))))
     (defun test-overlay-lines ()
       (mapcar (lambda (o) (line-number-at-pos (overlay-start o)))
               (seq-filter (lambda (o) (overlay-get o 'dap-ui-overlay))
                           (overlays-in (point-min) (point-max))))))
  "Form that loads the layer with stubs for the key binding functions.")

(ert-deftest dap-lsp-does-not-enable-dap-by-itself ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (should-not lsp-enable-dap-auto-configure)
      (test-open "a.txt")
      (lsp-configure-buffer)
      (should-not (featurep 'dap-mode)))))

(ert-deftest dap-saved-breakpoints-load-dap-for-their-file-only ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-save-breakpoint "b.txt" 5)
      (test-open "a.txt")
      (should-not (featurep 'dap-mode))
      (test-open "b.txt")
      (should (featurep 'dap-mode))
      (should (equal (test-overlay-lines) '(2))))))

(ert-deftest dap-first-command-sets-up-open-buffers ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (let ((a (test-open "a.txt")))
        (test-save-breakpoint "a.txt" 5)
        (test-open "b.txt")
        (should-not (featurep 'dap-mode))
        (goto-char (point-min))
        (call-interactively #'dap-breakpoint-toggle)
        (should dap-ui-many-windows-mode)
        (should (equal (test-overlay-lines) '(1)))
        (with-current-buffer a
          (should (equal (test-overlay-lines) '(2)))
          (should (memq 'dap--buffer-killed kill-buffer-hook)))))))

(ert-deftest dap-reloading-the-layer-keeps-breakpoints-in-place ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-open "a.txt")
      (goto-char 5)
      (call-interactively #'dap-breakpoint-toggle)
      (goto-char (point-min))
      (insert "new\nnew\n")
      (dap/init-dap-mode)
      (should (equal (mapcar (lambda (breakpoint)
                               (line-number-at-pos
                                (dap-breakpoint-get-point breakpoint)))
                             (gethash buffer-file-name (dap--get-breakpoints)))
                     '(4))))))

(ert-deftest dap-mouse-support-follows-the-debug-sessions ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-open "a.txt")
      (setq-local lsp-mode t)
      (call-interactively #'dap-breakpoint-toggle)
      (should-not dap-tooltip-mode)
      (should-not track-mouse)
      (let ((one (make-dap--debug-session :state 'running))
            (two (make-dap--debug-session :state 'running)))
        ;; A new session is not in the list of sessions yet.
        (dap--set-cur-session one)
        (run-hook-with-args 'dap-session-created-hook one)
        (should dap-tooltip-mode)
        (should track-mouse)
        (dap--set-sessions (list one two))
        (setf (dap--debug-session-state one) 'terminated)
        (run-hook-with-args 'dap-terminated-hook one)
        (should dap-tooltip-mode)
        (setf (dap--debug-session-state two) 'failed)
        (run-hook-with-args 'dap-terminated-hook two)
        (should-not dap-tooltip-mode)
        (should-not track-mouse)))))

(ert-deftest dap-list-windows-use-the-evilified-state ()
  (dap-test--run-isolated
   `(let (evilified)
      (defalias 'evil-evilified-state (lambda () (push (buffer-name) evilified)))
      ,dap-test--load-layer
      (require 'dap-mode)
      (dolist (mode '(dap-ui-sessions-mode dap-ui-breakpoints-mode
                      dap-ui-breakpoints-ui-list-mode))
        (with-current-buffer (get-buffer-create (symbol-name mode))
          (funcall mode)))
      (should (equal evilified '("dap-ui-breakpoints-ui-list-mode"
                                 "dap-ui-breakpoints-mode"
                                 "dap-ui-sessions-mode"))))))

(ert-deftest dap-mouse-support-survives-overlapping-sessions ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-open "a.txt")
      (call-interactively #'dap-breakpoint-toggle)
      (let ((one (make-dap--debug-session :name "one"))
            (two (make-dap--debug-session :name "two")))
        (cl-flet ((start (session)
                    (dap--set-cur-session session)
                    (run-hook-with-args 'dap-session-created-hook session))
                  (end (session)
                    (setf (dap--debug-session-state session) 'terminated)
                    (run-hook-with-args 'dap-terminated-hook session)))
          (start one)
          (dap--set-sessions (list one))
          (start two)
          ;; End ONE before the adapter of TWO has answered.
          (dap--switch-to-session one)
          (end one)
          (dap--set-sessions (list two one))
          (should dap-tooltip-mode)
          ;; Switching sessions keeps a manual setting.
          (dap-tooltip-mode -1)
          (dap--switch-to-session two)
          (should-not dap-tooltip-mode)
          (dap-tooltip-mode 1)
          (end two)
          (should-not dap-tooltip-mode))))))

(ert-deftest dap-saved-breakpoints-ignore-other-buffers ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      ;; No file of saved breakpoints yet.
      (test-open "a.txt")
      (test-save-breakpoint "b.txt.orig" 5)
      (test-open "b.txt")
      (with-temp-buffer
        (run-hooks 'lsp-after-open-hook))
      (should-not (featurep 'dap-mode)))))

(ert-deftest dap-fringe-click-sets-a-breakpoint-before-dap-loads ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-open "a.txt")
      (should-not (featurep 'dap-mode))
      (dolist (area '(left-fringe left-margin))
        (should (eq (lookup-key lsp-mode-map (vector area 'mouse-1))
                    'dap-mode-mouse-set-clear-breakpoint))))))

(ert-deftest dap-mouse-support-and-controls-can-be-turned-off ()
  (dap-test--run-isolated
   `(progn
      (defvar dap-enable-mouse-support nil)
      (defvar dap-enable-ui-controls nil)
      ,dap-test--load-layer
      (test-open "a.txt")
      (call-interactively #'dap-breakpoint-toggle)
      (let ((session (make-dap--debug-session :state 'running)))
        (dap--set-cur-session session)
        (run-hook-with-args 'dap-session-created-hook session))
      (should-not (memq 'spacemacs//dap-update-mouse-support
                        dap-session-created-hook))
      (should-not dap-ui-controls-mode))))

(ert-deftest dap-ui-controls-are-on-by-default ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (should-not (bound-and-true-p dap-ui-controls-mode))
      (test-open "a.txt")
      (call-interactively #'dap-breakpoint-toggle)
      (should dap-ui-controls-mode))))

(ert-deftest dap-python-debugs-with-debugpy ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (require 'dap-python)
      (let* ((conf (dap-python--populate-start-file-args
                    (list :type "python" :request "launch"
                          :program "/src/app.py")))
             (command (format "%S" conf)))
        (should (string-match-p "debugpy" command))
        (should-not (string-match-p "ptvsd" command))))))

(ert-deftest dap-keys-replace-the-debug-keys-of-a-language-layer ()
  "\"db\" and \"dd\" are prefixes here, but may be commands before."
  (dap-test--run-isolated
   `(progn
      (defvar test-maps nil)
      ,dap-test--load-layer
      (setq spacemacs--dap-supported-modes '(python-mode))
      (defalias 'spacemacs/set-leader-keys-for-major-mode
        (lambda (mode key command &rest bindings)
          (unless (assq mode test-maps)
            (push (cons mode (make-sparse-keymap)) test-maps))
          (while key
            (define-key (alist-get mode test-maps) (kbd key) command)
            (setq key (pop bindings)
                  command (pop bindings)))))
      (spacemacs/set-leader-keys-for-major-mode
       'python-mode "db" #'ignore "dd" #'ignore)
      (dap/init-dap-mode)
      (let ((map (alist-get 'python-mode test-maps)))
        (should (eq (lookup-key map "dbb") 'dap-breakpoint-toggle))
        (should (eq (lookup-key map "ddd") 'dap-debug))))))

(ert-deftest dap-toggles-turn-the-modes-on-and-off ()
  (dap-test--run-isolated
   `(progn
      ,dap-test--load-layer
      (test-open "a.txt")
      (call-interactively #'dap-breakpoint-toggle)
      (spacemacs/toggle-dap-ui-controls-off)
      (should-not dap-ui-controls-mode)
      (spacemacs/toggle-dap-ui-controls-on)
      (should dap-ui-controls-mode)
      (spacemacs/toggle-dap-mouse-on)
      (should dap-tooltip-mode)
      (spacemacs/toggle-dap-mouse-off)
      (should-not dap-tooltip-mode))))
