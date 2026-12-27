;;; html-utest.el --- Tests for the html layer -*- lexical-binding: t; -*-

;; Run in a batch Emacs with `web-mode', `emmet-mode', `yasnippet',
;; `impatient-mode', `pug-mode', `sass-mode', `prettier-js', `web-beautify',
;; `company' and `use-package' on `load-path'.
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
(defmacro spacemacs|hide-lighter (&rest _))
(defmacro spacemacs|transient-state-format-hint (&rest _))
(defmacro spacemacs|define-transient-state (&rest _))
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
      (funcall command))
    (buffer-string)))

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
    (should (equal "a {\n  b: \"\\201C\";\n  d: #{f(\";\")};\n}\n"
                   (html-test--fold
                    expand "a {b: \"\\201C\"; d: #{f(\";\")};}\n")))))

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
                  "a { b: \"#{\"a;b\"}\"; }\n" "a { b: url(#{$x};y); }\n"
                  "[a=\"#{\"{b}\"}\"] {top:0;}\n"))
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

(dolist (package '("web-mode" "emmet-mode" "yasnippet" "impatient-mode"
                   "simple-httpd" "pug-mode" "sass-mode" "prettier-js"
                   "web-beautify"))
  (load (concat package "-autoloads") nil t))
(dolist (file '("+tools/prettier/config.el" "+tools/prettier/packages.el"
                "+tools/web-beautify/config.el"
                "+tools/web-beautify/packages.el"))
  (load (expand-file-name (concat "../../" file) html-test--layer) nil t))

(defvar html-test--pairs nil)
(defvar css-mode-hook)
(defvar less-css-mode-hook)
(defvar web-mode-hook)

(defun html-test--mode (name)
  "Return the major mode chosen for a file NAME."
  (with-temp-buffer
    (setq buffer-file-name (expand-file-name name temporary-file-directory))
    (unwind-protect
        (progn (set-auto-mode) major-mode)
      (setq buffer-file-name nil))))

(ert-deftest html-files-open-in-their-modes ()
  (dolist (leex '(nil t))
    (let ((auto-mode-alist auto-mode-alist)
          (html-enable-leex-support leex)
          web-mode-hook)
      (html/init-web-mode)
      (html/init-less-css-mode)
      (html/init-pug-mode)
      (html/init-sass-mode)
      (dolist (name '("a.html" "a.htm" "a.phtml" "a.tpl" "a.twig" "a.jsp"
                      "a.gsp" "a.asp" "a.aspx" "a.ascx" "a.eex" "a.erb"
                      "a.mustache" "a.handlebars" "a.hbs" "a.eco" "a.ejs"
                      "a.ctp" "a.djhtml"))
        (ert-info (name)
          (should (eq (html-test--mode name) 'web-mode))))
      (should (eq (html-test--mode "a.less") 'less-css-mode))
      (should (eq (html-test--mode "a.pug") 'pug-mode))
      (should (eq (html-test--mode "a.sass") 'sass-mode))
      (should (eq (eq (html-test--mode "a.leex") 'web-mode) leex)))))

(ert-deftest html-lsp-starts-where-it-is-enabled ()
  (let (started messages)
    (cl-letf (((symbol-function 'lsp-deferred)
               (lambda () (push (file-name-nondirectory buffer-file-name)
                                started)))
              ((symbol-function 'message)
               (lambda (format &rest args)
                 (when format (push (apply #'format format args) messages)))))
      (dolist (case '((nil nil nil t nil) (t nil nil t ("a.css"))
                      (nil t nil t ("a.less")) (nil nil t t ("a.html"))
                      (t t t nil nil)))
        (pcase-let ((`(,css-enable-lsp ,less-enable-lsp ,html-enable-lsp
                       ,layer ,expected)
                     case))
          (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                     (lambda (_) layer)))
            (let ((auto-mode-alist auto-mode-alist)
                  css-mode-hook less-css-mode-hook web-mode-hook)
              (setq started nil
                    messages nil)
              (html/init-css-mode)
              (html/init-less-css-mode)
              (html/init-web-mode)
              ;; A template in web-mode gets no server.  Less is derived from
              ;; CSS: only check it while `css-enable-lsp' is off.
              (mapc #'html-test--mode
                    (if css-enable-lsp
                        '("a.css" "a.html" "a.erb")
                      '("a.css" "a.less" "a.html" "a.erb")))
              (should (equal (nreverse started) expected))
              (should (eq (and (seq-some (lambda (it)
                                           (string-match-p "`lsp' layer" it))
                                         messages)
                               t)
                          (not layer))))))))))

(ert-deftest html-web-keys-hidden-by-lsp-move ()
  (dolist (lsp '(nil t))
    (let ((html-enable-lsp lsp)
          (auto-mode-alist auto-mode-alist)
          web-mode-hook html-test--keys)
      (require 'web-mode)
      (html/init-web-mode)
      (should (eq (html-test--key 'web-mode "gb") 'web-mode-element-beginning))
      (should (eq (html-test--key 'web-mode "gB")
                  (and lsp 'web-mode-element-beginning)))
      (should (eq (html-test--key 'web-mode "gn")
                  (and lsp 'web-mode-element-sibling-next))))))

(ert-deftest html-format-key-runs-the-selected-formatter ()
  (pcase-dolist (`(,tool . ,expected)
                 '((prettier (css-mode . prettier-js) (less-css-mode . prettier-js)
                             (scss-mode . prettier-js) (web-mode . prettier-js))
                   (web-beautify (css-mode . web-beautify-css)
                                 (web-mode . web-beautify-html))))
    (let ((web-fmt-tool tool)
          (spacemacs--prettier-modes nil)
          (spacemacs--web-beautify-modes nil)
          html-test--keys)
      (html/pre-init-prettier-js)
      (html/pre-init-web-beautify)
      (prettier/init-prettier-js)
      (web-beautify/init-web-beautify)
      (should (equal (sort (mapcar (lambda (it)
                                     (should (equal (nth 1 it) "=="))
                                     (cons (car it) (nth 2 it)))
                                   html-test--keys)
                           (lambda (a b) (string< (car a) (car b))))
                     expected)))))

(ert-deftest html-emmet-expands-or-indents ()
  (require 'emmet-mode)
  (require 'yasnippet)
  (let ((auto-mode-alist auto-mode-alist)
        css-mode-hook web-mode-hook)
    (html/init-emmet-mode)
    (html/init-web-mode)
    (dolist (yas '(nil t))
      (with-temp-buffer
        (web-mode)
        (when yas (yas-minor-mode 1))
        (should emmet-mode)
        (should (eq (key-binding (kbd "C-<return>")) 'spacemacs/emmet-expand))
        (insert "ul>li")
        (call-interactively #'spacemacs/emmet-expand)
        (should (string-match-p "<ul>[ \t\n]*<li>[ \t\n]*</li>[ \t\n]*</ul>"
                                (buffer-string)))))
    ;; Without an abbreviation the line is indented.
    (with-temp-buffer
      (css-mode)
      (should emmet-mode)
      (insert "a {\n}")
      (forward-line 0)
      (open-line 1)
      (let ((css-indent-offset 2)
            (indent-tabs-mode nil))
        (call-interactively #'spacemacs/emmet-expand))
      (should (equal (buffer-string) "a {\n  \n}")))))

(ert-deftest html-impatient-mode-toggles-and-serves-html ()
  (require 'impatient-mode)
  (let (calls running)
    (cl-letf (((symbol-function 'process-status)
               (lambda (_) (and running 'listen)))
              ((symbol-function 'httpd-start)
               (lambda () (push 'start calls) (setq running t)))
              ((symbol-function 'imp-visit-buffer)
               (lambda (&rest _) (push 'visit calls))))
      (dolist (case '(("impatient.html" start visit) ("impatient.css")))
        (with-temp-buffer
          (rename-buffer (car case) t)
          (setq calls nil)
          (spacemacs/impatient-mode)
          (should impatient-mode)
          (should (equal (nreverse calls) (cdr case)))
          (spacemacs/impatient-mode)
          (should-not impatient-mode))))))

;; The real macro which adds Company backends.
(defmacro spacemacs|add-toggle (&rest _))
(load (expand-file-name "../../../core/core-funcs.el" html-test--layer) nil t)
(dolist (file '("config.el" "funcs.el"))
  (load (expand-file-name (concat "../../+completion/auto-completion/" file)
                          html-test--layer)
        nil t))
(load "company-autoloads" nil t)

(ert-deftest html-css-completion-comes-from-company-or-lsp ()
  (require 'company)
  (dolist (lsp '(nil t))
    (let ((css-enable-lsp lsp)
          css-mode-hook)
      (html/post-init-company)
      (with-temp-buffer
        (css-mode)
        (should (eq (and (local-variable-p 'company-backends)
                         (memq 'company-css company-backends)
                         t)
                    (not lsp)))))))

(ert-deftest html-smartparens-is-off-in-templates ()
  ;; `web-mode' closes tags and brackets itself.
  (cl-letf (((symbol-function 'spacemacs//activate-smartparens)
             (lambda () (setq-local html-test--pairs 'on)))
            ((symbol-function 'spacemacs//deactivate-smartparens)
             (lambda () (setq-local html-test--pairs 'off))))
    (let (css-mode-hook web-mode-hook)
      (html/post-init-smartparens)
      (pcase-dolist (`(,mode . ,expected) '((css-mode . on) (web-mode . off)))
        (with-temp-buffer
          (funcall mode)
          (should (eq html-test--pairs expected)))))))

(provide 'html-utest)
;;; html-utest.el ends here
