;;; emacs-lisp-utest.el --- Tests for the emacs-lisp layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
;; `smartparens' has to be on `load-path', stubs stand in for the rest.
(require 'cl-lib)
(require 'ert)

(defconst emacs-lisp-test--root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(add-to-list 'load-path (expand-file-name "core/" emacs-lisp-test--root))
(add-to-list 'load-path (expand-file-name "core/libs/" emacs-lisp-test--root))
(require 'core-hooks)
(require 'use-package)

(defmacro spacemacs|define-jump-handlers (&rest _))
(defmacro evilified-state-evilify-map (&rest _))
(defun spacemacs/declare-prefix-for-mode (&rest _))
(defvar emacs-lisp-test--keys nil)
(defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
  (while bindings
    (push (list mode (pop bindings) (pop bindings)) emacs-lisp-test--keys)))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+lang/emacs-lisp/" file)
                          emacs-lisp-test--root)
        nil t))

(defvar evil-intercept-maps nil)
(defvar spacemacs-jump-handlers-inferior-emacs-lisp-mode nil)
(defvar flycheck-emacs-lisp-load-path)

(defun emacs-lisp-test--key (key)
  "Return the command of the layer for KEY in `emacs-lisp-mode'."
  (unless emacs-lisp-test--keys
    (cl-letf (((symbol-function 'evil-set-custom-state-maps) #'ignore))
      (let (emacs-lisp-mode-hook)
        (emacs-lisp/init-emacs-lisp)
        (emacs-lisp/init-debug)
        (emacs-lisp/init-edebug)
        (emacs-lisp/post-init-smartparens)))
    ;; It has a test of its own.
    (advice-remove 'edebug-mode 'spacemacs//edebug-mode))
  (nth 2 (seq-find (lambda (binding)
                     (equal (seq-take binding 2) (list 'emacs-lisp-mode key)))
                   emacs-lisp-test--keys)))

(defvar flycheck-mode)
(defvar flycheck-mode-hook)

(defmacro emacs-lisp-test--with-file (name &rest body)
  "Visit a new file called NAME in `emacs-lisp-mode' and evaluate BODY there."
  (declare (indent 1))
  `(let* ((dir (make-temp-file "emacs-lisp-test" t))
          (buffer (find-file-noselect (expand-file-name ,name dir))))
     (unwind-protect
         (with-current-buffer buffer ,@body)
       (with-current-buffer buffer (set-buffer-modified-p nil))
       (kill-buffer buffer)
       (delete-directory dir t))))

(ert-deftest emacs-lisp-overseer-loads-only-for-test-files ()
  (let ((emacs-lisp-mode-hook '(overseer-enable-mode))
        calls)
    (cl-letf (((symbol-function 'overseer-enable-mode)
               (lambda () (push 'autoload calls)))
              ((symbol-function 'overseer-mode)
               (lambda (&rest _) (push (buffer-name) calls))))
      (emacs-lisp/init-overseer)
      (emacs-lisp-test--with-file "foo.el")
      (emacs-lisp-test--with-file "foo-tests.el")
      (with-temp-buffer (emacs-lisp-mode))
      (should-not calls)
      (emacs-lisp-test--with-file "foo-test.el")
      (should (equal calls '("foo-test.el"))))))

(ert-deftest emacs-lisp-overseer-mode-is-enabled-once-per-buffer ()
  (let* ((dir (make-temp-file "emacs-lisp-test" t))
         (load-path (cons dir load-path))
         (emacs-lisp-mode-hook '(overseer-enable-mode))
         (calls 0))
    (unwind-protect
        (cl-letf (((symbol-function 'overseer-enable-mode)
                   (lambda () (overseer-mode)))
                  ((symbol-function 'overseer-mode)
                   (lambda (&rest _)
                     (require 'overseer)
                     (cl-incf calls))))
          ;; Like the package, the stub adds its function when it is loaded.
          (with-temp-file (expand-file-name "overseer.el" dir)
            (insert "(add-hook 'emacs-lisp-mode-hook 'overseer-enable-mode)\n"
                    "(provide 'overseer)\n"))
          (emacs-lisp/init-overseer)
          (dotimes (i 3)
            (emacs-lisp-test--with-file "foo-test.el")
            (should (= calls (1+ i)))))
      (setq features (delq 'overseer features))
      (delete-directory dir t))))

(ert-deftest emacs-lisp-overseer-commands-are-autoloaded ()
  (let ((emacs-lisp-mode-hook nil)
        keys)
    (cl-letf (((symbol-function 'spacemacs/set-leader-keys-for-major-mode)
               (lambda (_mode &rest bindings) (setq keys bindings))))
      (emacs-lisp/init-overseer))
    (should keys)
    (cl-loop for (_key command) on keys by #'cddr
             do (should (commandp command)))))

(ert-deftest emacs-lisp-flycheck-setup-waits-for-flycheck-in-a-file ()
  (let ((emacs-lisp-mode-hook nil)
        (flycheck-mode-hook nil)
        (flycheck-mode nil)
        calls)
    (cl-letf (((symbol-function 'flycheck-package-setup)
               (lambda () (push 'package calls)))
              ((symbol-function 'flycheck-elsa-setup)
               (lambda () (push 'elsa calls))))
      (emacs-lisp/init-flycheck-package)
      (emacs-lisp/init-flycheck-elsa)
      ;; Flycheck is off.
      (emacs-lisp-test--with-file "a.el")
      (should-not calls)
      (setq flycheck-mode t)
      ;; Buffers without a file and other modes must not use up the setup.
      (with-temp-buffer
        (emacs-lisp-mode)
        (run-hooks 'flycheck-mode-hook))
      (emacs-lisp-test--with-file "a.txt"
        (run-hooks 'flycheck-mode-hook))
      (should-not calls)
      (dotimes (_ 2)
        (emacs-lisp-test--with-file "a.el"
          (run-hooks 'flycheck-mode-hook)))
      (should (equal (sort calls #'string<) '(elsa package))))))

(ert-deftest emacs-lisp-ert-run-tests-buffer-can-be-rerun ()
  (emacs-lisp-test--with-file "sample.el"
    (insert "(ert-deftest emacs-lisp-test-sample () (should t))\n")
    (let (selector)
      (unwind-protect
          (progn
            (cl-letf (((symbol-function 'ert)
                       (lambda (s &rest _) (setq selector s))))
              (call-interactively (emacs-lisp-test--key "tb")))
            ;; ERT keeps the selector and evaluates it again for a rerun.
            (should (equal (mapcar #'ert-test-name (ert-select-tests selector t))
                           '(emacs-lisp-test-sample))))
        (ert-delete-test 'emacs-lisp-test-sample)))))

;;; Format on save

(ert-deftest emacs-lisp-format-on-save-follows-the-variable ()
  (let ((text "(defun f ()\n(list 1\n2))  \n\n\n")
        (formatted "(defun f ()\n  (list 1\n\t2))\n"))
    (cl-flet ((saved (on-save for-buffer)
                (let ((emacs-lisp-format-on-save on-save)
                      emacs-lisp-mode-hook)
                  (emacs-lisp/init-emacs-lisp)
                  (emacs-lisp-test--with-file "a.el"
                    (setq-local emacs-lisp-format-on-save for-buffer
                                indent-tabs-mode t
                                tab-width 8
                                make-backup-files nil)
                    (insert text)
                    (search-backward "1")
                    (save-buffer)
                    (list (buffer-string) (char-after))))))
      (should (equal (saved t t) (list formatted ?1)))
      ;; Turned off for one file, or globally.
      (should (equal (saved t nil) (list text ?1)))
      (should (equal (saved nil nil) (list text ?1))))))

;;; Evaluation

(defvar emacs-lisp-test-inner)
(defvar emacs-lisp-test-outer)

(ert-deftest emacs-lisp-eval-current-form-takes-the-nearest-definition ()
  (makunbound 'emacs-lisp-test-inner)
  (setq emacs-lisp-test-outer nil)
  (with-temp-buffer
    (emacs-lisp-mode)
    (insert "(progn (setq emacs-lisp-test-outer t)\n"
            "  (when t (setq emacs-lisp-test-inner (+ 1 2)) nil))\n")
    (search-backward "2")
    (let ((point (point)))
      (call-interactively (emacs-lisp-test--key "eC"))
      (should (= (point) point))))
  (should (equal emacs-lisp-test-inner 3))
  (should-not emacs-lisp-test-outer))

(ert-deftest emacs-lisp-eval-commands-work-from-inside-the-form ()
  (require 'smartparens)
  (with-temp-buffer
    (emacs-lisp-mode)
    (smartparens-mode 1)
    (insert "(concat \"a)b\" \"c\") ; end\nemacs-lisp-test-inner\n")
    (let (values)
      (cl-letf (((symbol-function 'eval-last-sexp)
                 (lambda (&rest _)
                   (interactive)
                   (let ((value (eval (elisp--preceding-sexp) t)))
                     (push value values)
                     value))))
        ;; From inside a string, which has a parenthesis of its own.
        (goto-char (point-min))
        (search-forward "a)")
        (let ((point (point)))
          (call-interactively (emacs-lisp-test--key "ec"))
          (should (= (point) point)))
        (setq emacs-lisp-test-inner 7)
        (search-forward "test-")
        (call-interactively (emacs-lisp-test--key "es"))
        (goto-char (point-min))
        (forward-char 3)
        (call-interactively (emacs-lisp-test--key "e;")))
      (should (equal (reverse values) '("a)bc" 7 "a)bc"))))
    (should (equal (buffer-string)
                   (concat "(concat \"a)b\" \"c\") ; end\n"
                           ";; \"a)bc\"\n"
                           "emacs-lisp-test-inner\n")))))

;;; Debugging

(ert-deftest emacs-lisp-debug-expression-is-toggled-and-saved ()
  (emacs-lisp-test--with-file "a.el"
    (setq-local make-backup-files nil)
    (let ((text "(defun emacs-lisp-test-traced ()\n  (list 1))\n"))
      (insert text)
      (search-backward "(list")
      (unwind-protect
          (cl-flet ((on-disk ()
                      (with-temp-buffer
                        (insert-file-contents
                         (expand-file-name "a.el" dir))
                        (buffer-string))))
            (call-interactively (emacs-lisp-test--key "dt"))
            (should (equal (on-disk) "(defun emacs-lisp-test-traced ()\n  (debug)\n  (list 1))\n"))
            (should (string-match-p
                     "(debug)"
                     (format "%S" (symbol-function 'emacs-lisp-test-traced))))
            (forward-line -1)
            (spacemacs/elisp-toggle-debug-expr-and-eval-func)
            (should (equal (on-disk) text))
            (should (equal (emacs-lisp-test-traced) '(1))))
        (fmakunbound 'emacs-lisp-test-traced)))))

(ert-deftest emacs-lisp-edebug-instrumentation-is-toggled ()
  (require 'edebug)
  (with-temp-buffer
    (emacs-lisp-mode)
    (insert "(defun emacs-lisp-test-debugged () 1)\n")
    (backward-char 3)
    (unwind-protect
        (progn
          (cl-flet ((instrumented-p ()
                      (string-match-p
                       "edebug-enter"
                       (format "%S" (symbol-function
                                     'emacs-lisp-test-debugged)))))
            (call-interactively (emacs-lisp-test--key "df"))
            (should (instrumented-p))
            (call-interactively (emacs-lisp-test--key "dF"))
            (should-not (instrumented-p))
            (should (equal (emacs-lisp-test-debugged) 1))))
      (fmakunbound 'emacs-lisp-test-debugged))))

(ert-deftest emacs-lisp-edebug-uses-the-evilified-state ()
  (require 'edebug)
  (let (states)
    (cl-letf (((symbol-function 'evil-set-custom-state-maps) #'ignore)
              ((symbol-function 'spacemacs//support-evilified-buffer-p) #'always)
              ((symbol-function 'evil-evilified-state)
               (lambda () (push 'enter states)))
              ((symbol-function 'evil-evilified-state-exit)
               (lambda () (push 'leave states))))
      (unwind-protect
          (let (emacs-lisp-test--keys)
            (emacs-lisp/init-edebug)
            (with-temp-buffer
              (emacs-lisp-mode)
              (edebug-mode 1)
              (edebug-mode -1)))
        (advice-remove 'edebug-mode 'spacemacs//edebug-mode)))
    (should (equal (reverse states) '(enter leave)))))

(ert-deftest emacs-lisp-ielm-indents-from-its-prompt ()
  (cl-letf (((symbol-function 'spacemacs/register-repl) #'ignore)
            ((symbol-function 'configuration-layer/layer-used-p) #'ignore))
    (let (emacs-lisp-test--keys)
      (emacs-lisp/init-ielm)))
  (require 'ielm)
  (with-temp-buffer
    (emacs-lisp-mode)
    ;; The open parenthesis of the output is not part of the input.
    (insert "(output\nELISP> (list 1\n2)")
    (ielm-indent-line)
    (should (= (current-indentation) (length "ELISP> (list ")))))

(ert-deftest emacs-lisp-flycheck-finds-the-packages ()
  (setq flycheck-emacs-lisp-load-path nil)
  (emacs-lisp/post-init-flycheck)
  (should (eq flycheck-emacs-lisp-load-path 'inherit)))

;;; Help and navigation

(defvar spacemacs-jump-handlers-emacs-lisp-mode)
(defvar spacemacs-jump-handlers-lisp-interaction-mode)

(ert-deftest emacs-lisp-help-and-jumps-depend-on-the-helpful-layer ()
  (dolist (expected '((nil . elisp-slime-nav-describe-elisp-thing-at-point)
                      (t . helpful-at-point)))
    (let ((spacemacs-jump-handlers-emacs-lisp-mode nil)
          (spacemacs-jump-handlers-lisp-interaction-mode nil)
          emacs-lisp-mode-hook keys)
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                 (lambda (_) (car expected)))
                ((symbol-function 'spacemacs/set-leader-keys-for-major-mode)
                 (lambda (mode key command) (push (list mode key command) keys))))
        (emacs-lisp/init-elisp-def)
        (emacs-lisp/init-elisp-slime-nav))
      (should (memq 'elisp-slime-nav-mode emacs-lisp-mode-hook))
      (should (member (list 'emacs-lisp-mode "hh" (cdr expected)) keys))
      (should (member (list 'lisp-interaction-mode "hh" (cdr expected)) keys))
      ;; Slime-nav is tried first, then elisp-def.
      (should (equal spacemacs-jump-handlers-emacs-lisp-mode
                     '(elisp-slime-nav-find-elisp-thing-at-point elisp-def))))))

(ert-deftest emacs-lisp-gG-finds-variables-and-functions ()
  (let (found)
    (cl-letf (((symbol-function 'find-variable-other-window)
               (lambda (symbol) (push (list 'variable symbol) found)))
              ((symbol-function 'find-function-at-point)
               (lambda () (push (list 'function (function-called-at-point)) found))))
      (dolist (text '("(list fill-column" "(list"))
        (with-temp-buffer
          (emacs-lisp-mode)
          (insert text)
          (call-interactively (emacs-lisp-test--key "gG")))))
    (should (equal (reverse found) '((variable fill-column) (function list))))))

;;; emacs-lisp-utest.el ends here
