;;; html-utest.el --- Tests for the html layer -*- lexical-binding: t; -*-

;; Run in a batch Emacs without any packages:
;; emacs -Q --batch -l FILE -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'css-mode)
(require 'ert)
(require 'use-package)

(defconst html-test--layer
  (expand-file-name "../../../../layers/+lang/html/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defvar html-test--keys nil
  "List of (MODE KEY COMMAND).")
(defmacro spacemacs|define-jump-handlers (&rest _))
(defun spacemacs/declare-prefix-for-mode (&rest _))
(defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
  (cl-loop for (key command) on bindings by #'cddr
           do (push (list mode key command) html-test--keys)))
(defun spacemacs/add-to-hooks (fun hooks)
  (dolist (hook hooks) (add-hook hook fun)))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (concat html-test--layer file) nil t))

(defun html-test--key (mode key)
  (nth 2 (cl-find-if (lambda (it) (equal (list mode key) (seq-take it 2)))
                     html-test--keys)))

(ert-deftest html-scss-mode-comes-with-emacs ()
  (should (equal '(scss-mode :location built-in)
                 (cl-find 'scss-mode html-packages :key #'car-safe)))
  (let ((scss-enable-lsp t) scss-mode-hook)
    (html/init-scss-mode)
    (should (memq #'spacemacs//setup-lsp-for-web-mode-buffers scss-mode-hook))))

(ert-deftest html-lsp-depends-on-the-file-extension ()
  (cl-letf* ((started nil)
             ((symbol-function 'spacemacs//setup-lsp-for-web-mode-buffers)
              (lambda () (setq started t))))
    (pcase-dolist (`(,file ,buffer ,expected)
                   '(("/w/index.html" "index.html" t)
                     ("/w/a.b/index.html" "index.html<a.b>" t)
                     ("/w/index.html" "index.html<2>" t)
                     ("/w/index.html.erb" "index.html.erb" nil)
                     (nil "index" nil)))
      (setq started nil)
      (with-temp-buffer
        (rename-buffer buffer t)
        (setq buffer-file-name file)
        (spacemacs//setup-lsp-for-html-buffer)
        (setq buffer-file-name nil))
      (should (eq expected started)))))

(provide 'html-utest)
;;; html-utest.el ends here
