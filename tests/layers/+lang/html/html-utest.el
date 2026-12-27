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

;; This does not use the syntax tables of Emacs, unlike the tested commands.
(defun html-test--tokens (text css)
  "Return the tokens of TEXT, which is plain CSS if CSS is non-nil.
Whitespace becomes one space, or nothing next to the braces of blocks and
semicolons and after comments to the end of the line."
  (let ((interpolation (if css "\\`never" "[#@]{"))
        (word "\\(?:\\\\[[:xdigit:]]\\{1,6\\}[ \t\n]?\\|\\\\\\(?:.\\|\n\\)\\|[^][ \t\n(){};:,\"'/\\#@]\\)+")
        tokens)
    (with-temp-buffer
      (insert text)
      (goto-char (point-min))
      (cl-labels
          ((take (type) (push (cons type (match-string 0)) tokens)
                 (goto-char (match-end 0)))
           (skip-interpolation ()
             ;; Point is after the opening brace.
             (while (not (looking-at "}")) (next))
             (forward-char))
           (next ()
             (cond
              ((eobp) (error "Unexpected end"))
              ((looking-at "[ \t\n]+") (take 'space))
              ((looking-at "/\\*\\(?:.\\|\n\\)*?\\*/") (take 'comment))
              ((and (not css) (looking-at "//.*\n")) (take 'line-comment))
              ((looking-at "url([ \t\n]*[^\"' \t\n]")
               (let ((beg (point)))
                 (while (not (looking-at ")"))
                   (cond ((looking-at "\\\\") (forward-char 2))
                         ((looking-at interpolation)
                          (goto-char (match-end 0))
                          (let ((tokens nil)) (skip-interpolation)))
                         (t (forward-char))))
                 (forward-char)
                 (push (cons 'url (buffer-substring beg (point))) tokens)))
              ((looking-at "[\"']")
               (let ((beg (point)) (quote (match-string 0)))
                 (forward-char)
                 (while (not (looking-at quote))
                   (cond ((looking-at "\\\\") (forward-char 2))
                         ((looking-at interpolation)
                          (goto-char (match-end 0))
                          (let ((tokens nil)) (skip-interpolation)))
                         (t (forward-char))))
                 (forward-char)
                 (push (cons 'string (buffer-substring beg (point))) tokens)))
              ((looking-at interpolation)
               (take 'interpolation)
               (skip-interpolation)
               (push '(interpolation . "}") tokens))
              ((looking-at "[{};]") (take 'break))
              ((looking-at word) (take 'word))
              ((looking-at "\\(?:.\\|\n\\)") (take 'other)))))
        (while (not (eobp)) (next))))
    (setq tokens (nreverse tokens))
    (cl-loop for (prev token next) on (cons nil tokens)
             while token
             unless (and (eq (car token) 'space)
                         (or (memq (car prev) '(nil break line-comment))
                             (memq (car next) '(nil break))
                             (equal (cdr next) "}")
                             (member (cdr prev) '("#{" "@{"))))
             collect (if (eq (car token) 'space) 'space token))))

(defconst html-test--css
  '("[data-v=\"{inside}\"] {color:red;}\n"
    "a[b='}'] { content: \"};{:\"; top: 0 } b { left: 0; }\n"
    "a { background: url(data:image/png;base64,x{y}); top: 0 }\n"
    "a { background: url( \"x;{\" ) no-repeat; }\n"
    "a { background: url(a\\)b;c) no-repeat; left: 0 }\n"
    "a { /* { ; : */ top: 0; /* } */ left: 0 }\n"
    "a {\n  /* two\n  lines; } */\n  right: 0\n}\nb { }\n"
    "@media (min-width: 1px) { a { top: 0; } b:hover { left: 0 } }\n"
    "@media print {\n  a,\n  b > c {\n    margin: 0\n      auto;\n  }\n  d { top: 0 } e { left: 0; }\n}\n"
    "p{x:1;} a{--token: foo\\;bar;} b{color:blue;}\n"
    "a{--a: x\\{y;--b: x\\}y;--c: x\\:y;--d: x\\\"y;--e: x\\\\;--f: 1} b{c:d;}\n"
    "a {\n  --a: x\\{\n    y;\n  --b: x\\;\n    y;\n  --c: x\\}\n    y;\n}\n"
    "a{--json: {\"a;b\": [1, 2]; c: d};--empty: ;--x:{a:b;c:d};} b{c:d;}\n"
    ".a\\:hover\\{b\\;c {top:0;left:0} .d\\} {top:0;left:0}\n"
    "a{content:\"\\\";\\\\\";top:0;left:\"\\201C ;\"}\n"
    "a {\n  b: \\20\n    x;\n  c: \\20  y;\n}\n"
    "a { b: \\20\n z; c { top: 0; left: 0 } }\n"
    "a { b: c\\ ; content: \"x\\\n  y\"; }\n")
  "CSS with braces and semicolons in unusual places.")

(defconst html-test--interpolation
  '("a {\n  top: 0; // } ; {\n\n  left: 0; // don't\n  right: 0\n}\nb { }\n"
    ".a { &:hover { top: 0; } width: calc(1px + #{$b}); #{$c}: 1; }\n"
    ".a-#{$b} { top: map.get((a: 1, b: 2), b); }\n"
    ".a-#{$x} {color:red;} .b { .c-#{f(\"{;\")}-d {top:0;left:0} }\n"
    "a{b-#{$x}-c:1;#{$y}:2;z:x#{$z}y;}\n"
    "a {\n  b: #{$x}\n    #{\n      $y\n    }\n    z;\n}\n"
    "a{content:\"#{$a};{\";top:0;} b{c:d;}\n"
    "a{content: \"#{\"a;b\"}\";top:0;} b{c:d;}\n"
    "a{content: \"#{f('a;b', \"}\")}\";top:0;}\n"
    "a{content: \"#{\"it's\"}\";top:0;} b{c:d;} c{e:'f;g';h:i}\n"
    "a{content: \"#{f('k')}\";top:0;}\n"
    "a{b: \"\\#{;\";top:0;}\n"
    "a{b:url(x#{$y};z);c:url(#{f(\"a;b\")}/x;y);top:0;}\n")
  "SCSS with interpolation, and Less if \"#\" is replaced with \"@\".")

(ert-deftest html-css-fold-keeps-the-meaning ()
  "Call both commands at every position of every style sheet."
  (require 'less-css-mode)
  (dolist (mode '(css-mode scss-mode less-css-mode))
    (dolist (text (append html-test--css
                          (pcase mode
                            ('scss-mode html-test--interpolation)
                            ('less-css-mode
                             (mapcar (lambda (it) (string-replace "#{" "@{" it))
                                     html-test--interpolation)))))
      (let* ((css (eq mode 'css-mode))
             (tokens (html-test--tokens text css)))
        (dolist (command '(spacemacs/css-contract-statement
                           spacemacs/css-expand-statement))
          (dotimes (i (1+ (length text)))
            (let ((result
                   (with-temp-buffer
                     (insert text)
                     (funcall mode)
                     (goto-char (1+ i))
                     (let ((inhibit-message t))
                       (condition-case nil (funcall command) (user-error nil)))
                     (buffer-string))))
              (unless (equal text result)
                (should (equal (list mode command i tokens)
                               (list mode command i
                                     (html-test--tokens result css))))))))))))

(ert-deftest html-css-fold-with-escapes-and-interpolation ()
  (let ((expand #'spacemacs/css-expand-statement))
    (should (equal "p{x:1;} a{\n  --token: foo\\;bar;\n} b{color:blue;}\n"
                   (html-test--fold
                    expand "p{x:1;} a{--token: foo\\;bar;} b{color:blue;}\n"
                    0 "a{")))
    (dolist (selector '(".a-#{$x}" ".a-@{x}" ".#{$x}-#{f(\"{;\")}:hover"))
      (should (equal (concat selector " {\n  color:red;\n}\n")
                     (html-test--fold expand (concat selector " {color:red;}\n"))))
      (should (equal (concat ".b {\n  " selector " {\n    color:red;\n  }\n}\n")
                     (html-test--fold
                      expand (concat ".b {\n  " selector " {color:red;}\n}\n")
                      1))))
    (should (equal "a {\n  b: \"\\201C\";\n  c: \"#{$x};\";\n  d: #{f(\";\")};\n}\n"
                   (html-test--fold
                    expand
                    "a {b: \"\\201C\"; c: \"#{$x};\"; d: #{f(\";\")};}\n")))))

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
  (dolist (text '("a: b;\n" "a { top: 0;\n" "a { top: (0; }\n" "a { b: c\\ ; }\n"
                  "a { b: \"#{\"a;b\"}\"; }\n"
                  "a { b: \"#{'}' + \"a;b\"}\"; }\n"
                  "a { b: '#{\"}\" + 'a;b'}'; }\n"
                  "a { b: \"#{/* } */ \"a;b\"}\"; }\n"))
    (should-error (html-test--fold #'spacemacs/css-expand-statement text)
                  :type 'user-error)))

(ert-deftest html-css-fold-accepts-other-quotes-in-interpolation ()
  (dolist (value '("\"#{map.get($m, 'k')}\"" "'#{map.get($m, \"k\")}'"))
    (should (equal (format "a {\n  b: %s;\n}\n" value)
                   (html-test--fold #'spacemacs/css-expand-statement
                                    (format "a { b: %s; }\n" value))))))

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
