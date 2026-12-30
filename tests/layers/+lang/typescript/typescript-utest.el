;;; typescript-utest.el --- Unit tests for the typescript layer -*- lexical-binding: t; -*-

;; Run in a batch Emacs with `typescript-mode', `web-mode', `flycheck',
;; `emmet-mode', `yasnippet' and `use-package' on `load-path'.
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(defconst typescript-test--root
  (expand-file-name "../../../../" (file-name-directory
                                    (or load-file-name buffer-file-name))))

(defvar typescript-test--layers '(lsp tide) "Layers reported as used.")
(defvar typescript-test--keys nil "List of (MODE KEY COMMAND).")

(defmacro spacemacs|define-jump-handlers (&rest _) nil)
(defun configuration-layer/layer-used-p (layer)
  (memq layer typescript-test--layers))
(defun spacemacs/declare-prefix-for-mode (&rest _) nil)
(defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
  (cl-loop for (key command) on bindings by #'cddr
           do (push (list mode key command) typescript-test--keys)))
(defun spacemacs/enable-flycheck (_mode) nil)

;; The real hooks: `spacemacs/add-to-hooks' and `...-local-vars-hook'.
(load (concat typescript-test--root "core/core-versions.el") nil t)
(defvar dotspacemacs-scroll-bar-while-scrolling nil)
(load (concat typescript-test--root "core/core-hooks.el") nil t)
(load (concat typescript-test--root
              "layers/+spacemacs/spacemacs-defaults/funcs.el") nil t)
(add-hook 'hack-local-variables-hook #'spacemacs//run-local-vars-mode-hook)

(dolist (file '("+lang/javascript/config.el" "+lang/javascript/funcs.el"
                "+lang/typescript/config.el" "+lang/typescript/funcs.el"
                "+lang/typescript/packages.el"))
  (load (concat typescript-test--root "layers/" file) nil t))

(dolist (package '("typescript-mode" "web-mode" "emmet-mode" "yasnippet"))
  (load (concat package "-autoloads") nil t))

(defvar web-mode-hook)
(defvar typescript-mode-hook)
(defvar typescript-mode-local-vars-hook)
(defvar typescript-tsx-mode-hook)
(defvar typescript-tsx-mode-local-vars-hook)

(defmacro typescript-test--with-layer (&rest body)
  "Initialize the modes of the layer with the current variables, run BODY."
  (declare (indent 0) (debug t))
  `(let (typescript-mode-hook typescript-mode-local-vars-hook
         typescript-tsx-mode-hook typescript-tsx-mode-local-vars-hook
         typescript-test--keys
         (auto-mode-alist auto-mode-alist)
         (safe-local-variable-values nil))
     (typescript/post-init-web-mode)
     (typescript/init-typescript-mode)
     ,@body))

(defmacro typescript-test--with-file (name content &rest body)
  "Visit a file NAME with CONTENT, as the user does, and run BODY there."
  (declare (indent 2) (debug t))
  (let ((dir (gensym "dir")) (buffer (gensym "buffer")))
    `(let* ((,dir (make-temp-file "typescript-utest-" t))
            (,buffer nil))
       (unwind-protect
           (let ((enable-local-variables :safe)
                 (make-backup-files nil)
                 (inhibit-message t))
             (write-region ,content nil (expand-file-name ,name ,dir) nil 'silent)
             (setq ,buffer (find-file-noselect (expand-file-name ,name ,dir)))
             (with-current-buffer ,buffer ,@body))
         (when ,buffer
           (with-current-buffer ,buffer (set-buffer-modified-p nil))
           (kill-buffer ,buffer))
         (delete-directory ,dir t)))))

(ert-deftest typescript-default-backend-follows-the-used-layers ()
  (dolist (case '(((tide lsp) . lsp) ((tide) . tide) ((tern))))
    (let ((typescript-test--layers (car case))
          (value (default-value 'typescript-backend)))
      (unwind-protect
          (progn
            (makunbound 'typescript-backend)
            (load (concat typescript-test--root
                          "layers/+lang/typescript/config.el") nil t)
            (should (eq typescript-backend (cdr case))))
        (setq-default typescript-backend value)))))

(ert-deftest typescript-buffers-start-the-selected-backend ()
  (let (calls)
    (cl-letf (((symbol-function 'spacemacs//tide-setup)
               (lambda () (push (list 'tide major-mode) calls)))
              ((symbol-function 'spacemacs//javascript-select-lsp-server) #'ignore)
              ((symbol-function 'lsp-deferred)
               (lambda ()
                 (push (list 'lsp major-mode
                             (bound-and-true-p lsp-diagnostics-provider))
                       calls))))
      (dolist (case '(("a.ts" typescript-mode) ("a.tsx" typescript-tsx-mode)))
        (pcase-let ((`(,file ,mode) case))
          (pcase-dolist (`(,backend ,linter ,expected)
                         `((tide t (tide ,mode))
                           (lsp t (lsp ,mode nil))
                           (lsp nil (lsp ,mode :none))))
            (let ((typescript-backend backend)
                  (typescript-lsp-linter linter))
              (setq calls nil)
              (typescript-test--with-layer
                (typescript-test--with-file file "let a = 1;\n"
                  (should (eq major-mode mode))))
              (should (equal calls (list expected))))))
        ;; Without a backend nothing is started, and no layer is asked for.
        (let ((typescript-backend nil)
              (typescript-test--layers nil))
          (setq calls nil)
          (cl-letf (((symbol-function 'message)
                     (lambda (&rest args) (push args calls))))
            (typescript-test--with-layer
              (typescript/post-init-eldoc)
              (typescript-test--with-file (car case) "let a = 1;\n" nil)))
          (should-not calls))
        ;; A file or directory can choose another backend.
        (let ((typescript-backend 'lsp))
          (setq calls nil)
          (typescript-test--with-layer
            (typescript-test--with-file (car case)
                "// -*- typescript-backend: tide; -*-\n"
              (should (eq typescript-backend 'tide))))
          (should (equal (mapcar #'car calls) '(tide))))))))

(ert-deftest typescript-tide-backend-without-the-tide-layer-only-warns ()
  (require 'flycheck)
  (let ((typescript-test--layers nil)
        (typescript-backend 'tide)
        (typescript-linter 'eslint)
        (modes (copy-sequence (flycheck-checker-get 'javascript-eslint 'modes))))
    (unwind-protect
        (typescript-test--with-layer
          (typescript/post-init-company)
          (typescript/post-init-eldoc)
          (typescript/post-init-flycheck)
          (dolist (file '("a.ts" "a.tsx"))
            (typescript-test--with-file file ""
              ;; Emacs only shows an error of this hook when it opens the file.
              (spacemacs//run-local-vars-mode-hook)
              (should (flycheck-checker-supports-major-mode-p
                       'javascript-eslint major-mode)))))
      (put 'javascript-eslint 'flycheck-modes modes))))

(ert-deftest typescript-lsp-backend-without-the-lsp-layer-only-warns ()
  (let ((typescript-test--layers nil)
        (typescript-backend 'lsp)
        started)
    (cl-letf (((symbol-function 'spacemacs//javascript-select-lsp-server) #'ignore)
              ((symbol-function 'lsp-deferred) (lambda () (setq started t))))
      (typescript-test--with-layer
        (typescript-test--with-file "a.ts" ""
          (should (eq major-mode 'typescript-mode)))))
    (should-not started)))

(ert-deftest typescript-format-on-save-uses-the-selected-formatter ()
  (let (calls)
    (cl-letf (((symbol-function 'prettier-js)
               (lambda () (interactive) (push 'prettier calls)))
              ((symbol-function 'tide-format)
               (lambda () (interactive) (push 'tide calls)))
              ((symbol-function 'spacemacs/typescript-tsfmt-format-buffer)
               (lambda () (interactive) (push 'tsfmt calls))))
      (dolist (file '("a.ts" "a.tsx"))
        (pcase-dolist (`(,on-save ,tool ,expected)
                       '((t prettier (prettier)) (t tide (tide))
                         (t typescript-formatter (tsfmt)) (nil prettier nil)))
          (let ((typescript-fmt-on-save on-save)
                (typescript-fmt-tool tool)
                (typescript-backend 'none))
            (setq calls nil)
            (typescript-test--with-layer
              (typescript-test--with-file file ""
                (insert "let a = 1;\n")
                (save-buffer)))
            (should (equal calls expected)))))))
  (let ((typescript-fmt-tool 'eslint))
    (should-error (spacemacs/typescript-format) :type 'user-error)))

(defun typescript-test--tsfmt (name status output)
  "Format a buffer visiting NAME with a tsfmt returning STATUS and OUTPUT.
Return the program, the name and the contents of the file it was given."
  (let (seen)
    (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "/bin/tsfmt"))
              ((symbol-function 'call-process)
               (lambda (program _in buffer _display &rest args)
                 (should (equal (butlast args)
                                (list "--baseDir"
                                      (expand-file-name default-directory) "--")))
                 (let ((file (car (last args))))
                   (setq seen (list program file
                                    (with-temp-buffer
                                      (insert-file-contents file)
                                      (buffer-string)))))
                 (with-current-buffer buffer (insert output))
                 status))
              ((symbol-function 'display-buffer) #'ignore))
      (setq buffer-file-name (and name (expand-file-name name)))
      (unwind-protect
          (let ((inhibit-message t))
            (spacemacs/typescript-tsfmt-format-buffer))
        (setq buffer-file-name nil)))
    seen))

(ert-deftest typescript-tsfmt-replaces-the-buffer-and-keeps-point ()
  (dolist (case '(("a.tsx" ".tsx") (nil ".ts")))
    (with-temp-buffer
      (insert "let a=1\nlet é=2\n")
      (goto-char 5)
      (pcase-let ((`(,program ,file ,text)
                   (typescript-test--tsfmt (car case) 0
                                           "let a = 1;\nlet é = 2;\n")))
        (should (equal program "tsfmt"))
        (should (equal text "let a=1\nlet é=2\n"))
        ;; The extension tells tsfmt the syntax.
        (should (string-suffix-p (cadr case) file))
        (should-not (file-exists-p file)))
      (should (equal (buffer-string) "let a = 1;\nlet é = 2;\n"))
      (should (= (point) 5)))))

(ert-deftest typescript-tsfmt-failure-keeps-the-buffer ()
  (with-temp-buffer
    (insert "let a=")
    (let ((seen (typescript-test--tsfmt "a.ts" 1 "syntax error")))
      (should (equal (buffer-string) "let a="))
      (should-not (file-exists-p (cadr seen)))))
  (cl-letf (((symbol-function 'executable-find) #'ignore))
    (should-error (spacemacs/typescript-tsfmt-format-buffer))))

(ert-deftest typescript-format-key-leaves-the-lsp-format-prefix-free ()
  (pcase-dolist (`(,backend ,key ,unbound) '((lsp "==" "=") (tide "=" "==")
                                             (nil "=" "==")))
    (let ((typescript-backend backend)
          ;; `use-package' runs `:config' when the mode is loaded.
          (typescript-test--layers '(lsp)))
      (require 'typescript-mode)
      (typescript-test--with-layer
        (dolist (mode '(typescript-mode typescript-tsx-mode))
          (cl-flet ((command (key)
                      (nth 2 (cl-find-if
                              (lambda (it) (equal (list mode key) (seq-take it 2)))
                              typescript-test--keys))))
            (should (eq (command key) 'spacemacs/typescript-format))
            (should-not (command unbound))))))))

(ert-deftest typescript-buffers-set-up-eslint ()
  (require 'flycheck)
  ;; The checkers of `tide', which is not loaded here.
  (dolist (checker '(typescript-tide tsx-tide))
    (unless (flycheck-valid-checker-p checker)
      (flycheck-define-generic-checker checker "Stand-in."
        :start #'ignore :modes '(typescript-mode))))
  (let ((modes (copy-sequence (flycheck-checker-get 'javascript-eslint 'modes)))
        (typescript-linter 'eslint))
    (should-not (memq 'typescript-tsx-mode modes))
    (cl-letf (((symbol-function 'spacemacs//tide-setup) #'ignore)
              ((symbol-function 'spacemacs//javascript-select-lsp-server) #'ignore)
              ((symbol-function 'lsp-deferred) #'ignore)
              ((symbol-function 'executable-find)
               (lambda (name &rest _)
                 (and (equal name "eslint_d") "/bin/eslint_d"))))
      (dolist (backend '(lsp tide nil))
        (dolist (file '("a.ts" "a.tsx"))
          (let ((typescript-backend backend))
            (unwind-protect
                (typescript-test--with-layer
                  (typescript/post-init-flycheck)
                  (typescript-test--with-file file ""
                    (should (flycheck-checker-supports-major-mode-p
                             'javascript-eslint major-mode))
                    ;; The daemon is preferred when it is installed.
                    (should (equal flycheck-javascript-eslint-executable
                                   "/bin/eslint_d"))
                    (when (eq backend 'tide)
                      (should (memq 'typescript-tslint
                                    flycheck-disabled-checkers))))
                  (when (eq backend 'tide)
                    (dolist (checker '(typescript-tide tsx-tide))
                      (should (cl-find 'javascript-eslint
                                       (flycheck-checker-get checker 'next-checkers)
                                       :key (lambda (it)
                                              (if (consp it) (cdr it) it)))))))
              (put 'javascript-eslint 'flycheck-modes modes)
              (dolist (checker '(typescript-tide tsx-tide))
                (put checker 'flycheck-next-checkers nil)))))))))

(ert-deftest typescript-completion-of-tide-is-only-used-with-tide ()
  (let (calls)
    (cl-letf (((symbol-function 'spacemacs//tide-setup) #'ignore)
              ((symbol-function 'spacemacs//javascript-select-lsp-server) #'ignore)
              ((symbol-function 'lsp-deferred) #'ignore)
              ((symbol-function 'spacemacs//tide-setup-company)
               (lambda (&rest modes) (push (memq major-mode modes) calls))))
      (dolist (file '("a.ts" "a.tsx"))
        (pcase-dolist (`(,backend . ,expected) '((tide . 1) (lsp . 0) (nil . 0)))
          (let ((typescript-backend backend))
            (setq calls nil)
            (typescript-test--with-layer
              (typescript/post-init-company)
              (typescript-test--with-file file "" nil))
            (should (= (length calls) expected))
            (should-not (memq nil calls))))))))

(ert-deftest typescript-tsx-snippets-and-emmet-suit-jsx ()
  (require 'emmet-mode)
  (require 'yasnippet)
  (let ((typescript-backend 'none)
        ;; As the html layer does, before the hooks of the tsx mode run.
        (web-mode-hook (list #'emmet-mode)))
    (typescript-test--with-layer
      (typescript/post-init-emmet-mode)
      (typescript/post-init-yasnippet)
      (typescript-test--with-file "a.tsx" ""
        (insert "p.intro")
        (emmet-expand-line nil)
        (should (string-match-p "<p className=\"intro\">" (buffer-string)))
        (should (memq 'js-mode yas--extra-modes)))
      (typescript-test--with-file "a.ts" ""
        (should (memq 'js-mode yas--extra-modes))))))

(ert-deftest typescript-playground-gets-the-region-or-the-buffer ()
  (let (urls)
    (cl-letf (((symbol-function 'browse-url)
               (lambda (url &rest _) (push url urls))))
      (with-temp-buffer
        (transient-mark-mode 1)
        (insert "let a = \"é&#\";\nlet b;\n")
        (call-interactively #'spacemacs/typescript-open-region-in-playground)
        (goto-char (point-min))
        (push-mark (line-end-position) t t)
        (call-interactively #'spacemacs/typescript-open-region-in-playground)))
    (let ((prefix "http://www.typescriptlang.org/Playground#src="))
      (should (equal (nreverse urls)
                     (list (concat prefix "let%20a%20%3D%20%22%C3%A9%26%23%22%3B%0Alet%20b%3B%0A")
                           (concat prefix "let%20a%20%3D%20%22%C3%A9%26%23%22%3B")))))))

;;; typescript-utest.el ends here
