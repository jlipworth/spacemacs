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

;; Lazy installation does not configure built-in packages.
(ert-deftest html-scss-lsp-hook-needs-no-package ()
  (should-not (cl-find 'scss-mode html-packages :key (lambda (it) (car (ensure-list it)))))
  (let ((scss-enable-lsp t) scss-mode-hook)
    (load (concat html-test--layer "config.el") nil t)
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

(defun html-test--fold (command text &optional line at)
  "Return TEXT after calling COMMAND on LINE, or at the text AT."
  (with-temp-buffer
    (insert text)
    (let ((css-indent-offset 2)
          (inhibit-message t))
      (scss-mode)
      (setq indent-tabs-mode nil)
      (goto-char (point-min))
      (forward-line (or line 0))
      (when at
        (search-forward at)
        (goto-char (match-beginning 0)))
      ;; Without the limit, a failure would never end.
      (cl-letf* ((joins 0)
                 (join (symbol-function 'delete-indentation))
                 ((symbol-function 'join-line)
                  (lambda (&rest args)
                    (when (> (cl-incf joins) 50) (error "Endless loop"))
                    (apply join args))))
        (funcall command)))
    (buffer-string)))

(defun html-test--tokens (text)
  "Return TEXT with normalized whitespace outside of strings and comments.
It becomes one space, or nothing next to braces and semicolons."
  (with-temp-buffer
    (insert text)
    (scss-mode)
    (goto-char (point-min))
    (while (re-search-forward "[ \t\n]+" nil t)
      (let ((end (point)) (beg (match-beginning 0)))
        (cond ((nth 8 (save-excursion (syntax-ppss beg)))
               (goto-char (1+ beg)))
              (t (delete-region beg end)
                 (unless (or (memq (char-before) '(nil ?\n ?{ ?} ?\;))
                             (memq (char-after) '(nil ?{ ?} ?\;)))
                   (insert " "))))))
    (buffer-string)))

(defconst html-test--blocks
  '("[data-v=\"{inside}\"] {color:red;}\n"
    "a[b='}'] { content: \"};{:\"; top: 0 } b { left: 0; }\n"
    "a { background: url(data:image/png;base64,x{y}); top: 0 }\n"
    "a { background: url( \"x;{\" ) no-repeat; }\n"
    "a { /* { ; : */ top: 0; /* } */ left: 0 }\n"
    "a {\n  top: 0; // } ; {\n\n  left: 0; // don't\n  /* two\n  lines; } */\n  right: 0\n}\nb { }\n"
    "@media (min-width: 1px) { a { top: 0; } b:hover { left: 0 } }\n"
    "@media print {\n  a,\n  b > c {\n    margin: 0\n      auto;\n  }\n  d { top: 0 } e { left: 0; }\n}\n"
    ".a { &:hover { top: 0; } width: calc(1px + #{$b}); #{$c}: 1; }\n"
    ".a-#{$b} { top: map.get((a: 1, b: 2), b); }\n"
    "a { b: c\\ ; content: \"x\\\n  y\"; }\n")
  "Style sheets with braces and semicolons in unusual places.")

(ert-deftest html-css-fold-keeps-the-meaning ()
  "Call both commands at every position of every style sheet."
  (dolist (text html-test--blocks)
    (let ((tokens (html-test--tokens text)))
      (dolist (command '(spacemacs/css-contract-statement
                         spacemacs/css-expand-statement))
        (dotimes (i (1+ (length text)))
          (let ((result
                 (with-temp-buffer
                   (insert text)
                   (scss-mode)
                   (goto-char (1+ i))
                   (let ((inhibit-message t))
                     (condition-case nil (funcall command) (user-error nil)))
                   (buffer-string))))
            (should (equal (list command i tokens)
                           (list command i (html-test--tokens result))))))))))

(ert-deftest html-css-fold-block-at-point ()
  (let ((expand #'spacemacs/css-expand-statement)
        (two "a { top: 0; } b { left: 0; }\n"))
    (should (equal "[data-v=\"{inside}\"] {\n  color:red;\n}\n"
                   (html-test--fold
                    expand "[data-v=\"{inside}\"] {color:red;}\n")))
    (dolist (at '("a" "top" "} b"))
      (should (equal "a {\n  top: 0;\n} b { left: 0; }\n"
                     (html-test--fold expand two 0 at))))
    (dolist (at '("b" "left" "}\n" "\n"))
      (should (equal "a { top: 0; } b {\n  left: 0;\n}\n"
                     (html-test--fold expand two 0 at)))))
  (let ((contract #'spacemacs/css-contract-statement)
        (text "@media print {\n  a {\n    top: 0;\n  }\n}\n"))
    (should (equal "@media print {\n  a {top: 0;}\n}\n"
                   (html-test--fold contract text 0 "top")))
    (should (equal "@media print {a {top: 0;}}\n"
                   (html-test--fold contract text)))))

(ert-deftest html-css-fold-refuses-unclear-blocks ()
  (dolist (text '("a: b;\n" "a { top: 0;\n" "a { top: (0; }\n" "a { b: c\\ ; }\n"))
    (should-error (html-test--fold #'spacemacs/css-expand-statement text)
                  :type 'user-error)))

(ert-deftest html-css-contract-one-block ()
  (let ((next "b {\n  left: 0;\n}\n"))
    (dolist (line '(0 1 2 3))
      (should (equal (concat "a {color: red; top: 1px;}\n" next)
                     (html-test--fold
                      #'spacemacs/css-contract-statement
                      (concat "a {\n  color: red;\n  top: 1px;\n}\n" next)
                      line))))
    (dolist (text (list "a { left: 0; }\n" (concat "a { left: 0; }\n" next)))
      (should (equal text (html-test--fold #'spacemacs/css-contract-statement
                                           text))))))

(ert-deftest html-css-contract-keeps-line-comments ()
  (should (equal "a {top: 0; // x\n  left: 0;}\n"
                 (html-test--fold #'spacemacs/css-contract-statement
                                  "a {\n  top: 0; // x\n  left: 0;\n}\n"))))

(ert-deftest html-css-expand-one-block ()
  (let ((next "b { left: 0; }\n"))
    (dolist (case '(("a { color: red; top: 1px; }\n"
                     "a {\n  color: red;\n  top: 1px;\n}\n")
                    ("a {color: red; top: 1px}\n"
                     "a {\n  color: red;\n  top: 1px\n}\n")
                    ("a { content: \";\"; background: url(data:x;base64,y); }\n"
                     "a {\n  content: \";\";\n  background: url(data:x;base64,y);\n}\n")
                    ("a {\n  top: #{$x}; // y\n  left: 0;\n}\n"
                     "a {\n  top: #{$x}; // y\n  left: 0;\n}\n")))
      (should (equal (concat (cadr case) next)
                     (html-test--fold #'spacemacs/css-expand-statement
                                      (concat (car case) next)))))))

;; lsp sets `indent-region-function' to ask the server.
(ert-deftest html-css-expand-indents-without-lsp ()
  (let ((scss-mode-hook
         (list (lambda ()
                 (setq-local indent-region-function
                             (lambda (&rest _) (error "Server called")))))))
    (should (equal "a {\n  left: 0;\n}\n"
                   (html-test--fold #'spacemacs/css-expand-statement
                                    "a { left: 0; }\n")))))

(ert-deftest html-css-fold-keys ()
  (let (html-test--keys)
    (html/init-css-mode)
    (dolist (mode '(css-mode less-css-mode scss-mode))
      (should (eq 'spacemacs/css-contract-statement (html-test--key mode "zc")))
      (should (eq 'spacemacs/css-expand-statement (html-test--key mode "zo"))))))

(ert-deftest html-css-rules-key-with-lsp ()
  (dolist (lsp '(nil t))
    (let ((css-enable-lsp lsp) html-test--keys)
      (html/init-helm-css-scss)
      (dolist (mode '(css-mode scss-mode))
        (should (eq 'helm-css-scss (html-test--key mode "gh")))
        (should (eq (and lsp 'helm-css-scss) (html-test--key mode "gR")))))))

(ert-deftest html-impatient-mode-keys ()
  (let (html-test--keys)
    (html/init-impatient-mode)
    (dolist (mode '(web-mode css-mode))
      (should (eq 'spacemacs/impatient-mode (html-test--key mode "I"))))))

(defvar pug-mode-hook)
(defvar slim-mode-hook)
(ert-deftest html-hooks-and-modes-exist ()
  (let (modes css-mode-hook pug-mode-hook slim-mode-hook)
    (cl-letf (((symbol-function 'spacemacs/enable-flycheck)
               (lambda (mode) (push mode modes))))
      (html/post-init-flycheck))
    (should (memq 'less-css-mode modes))
    (html/post-init-yasnippet)
    (should (memq 'spacemacs/load-yasnippet pug-mode-hook))
    (should (memq 'spacemacs/load-yasnippet slim-mode-hook))))

(provide 'html-utest)
;;; html-utest.el ends here
