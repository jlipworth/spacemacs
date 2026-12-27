;;; emacs-lisp-utest.el --- Tests for the emacs-lisp layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
;; No installed packages are needed, stubs stand in for them.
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
(defun spacemacs/set-leader-keys-for-major-mode (&rest _))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+lang/emacs-lisp/" file)
                          emacs-lisp-test--root)
        nil t))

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
              (spacemacs/ert-run-tests-buffer))
            ;; ERT keeps the selector and evaluates it again for a rerun.
            (should (equal (mapcar #'ert-test-name (ert-select-tests selector t))
                           '(emacs-lisp-test-sample))))
        (ert-delete-test 'emacs-lisp-test-sample)))))

;;; emacs-lisp-utest.el ends here
