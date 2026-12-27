;;; c-c++-utest.el --- Unit tests for the C/C++ layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch', with `clang-format' and `use-package' on the
;; `load-path'.  The fake clang-format needs `/bin/sh'.
(require 'cl-lib)
(require 'ert)
(require 'use-package)
(require 'cc-mode)

(defconst c-c++-test--layer-dir
  (expand-file-name "../../../../layers/+lang/c-c++/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defvar c-c++-test--keys nil)
(defvar ccls-sem-highlight-method)
(defvar c-c++-backend)
(defvar c-c++-dap-adapters)
(defvar dap-lldb-debugged-program-function)
(defvar lsp-disabled-clients)
(setq c-c++-backend 'lsp-clangd)

(defun configuration-layer/layer-used-p (_layer) nil)
(defun lsp-deferred () nil)
(defun projectile-project-root () nil)
(defun spacemacs/set-leader-keys-for-major-mode (mode key command &rest bindings)
  (while key
    (push (list mode key command) c-c++-test--keys)
    (setq key (pop bindings)
          command (pop bindings))))
(defmacro spacemacs|define-jump-handlers (&rest _) nil)
(defvar c-c++-test--company nil)
(defmacro spacemacs|add-company-backends (&rest props)
  `(push ',props c-c++-test--company))

(load (expand-file-name "config.el" c-c++-test--layer-dir) nil t)
(load (expand-file-name "funcs.el" c-c++-test--layer-dir) nil t)

(ert-deftest c-c++-dap-adapters-wait-for-dap-mode ()
  "Opening a C/C++ file loads no adapter; loading `dap-mode' loads them."
  (let* ((dir (make-temp-file "c-c++-utest-" t))
         (load-path (cons dir load-path)))
    (unwind-protect
        (progn
          (dolist (feature '("dap-mode" "c-c++-test-adapter"))
            (with-temp-file (expand-file-name (concat feature ".el") dir)
              (insert (format ";;; -*- lexical-binding: t; -*-\n(provide '%s)\n"
                              feature))))
          ;; The value of the buffer counts, not the one at the time of loading.
          (dolist (backend '(lsp-clangd lsp-ccls))
            (with-temp-buffer
              (setq-local c-c++-backend backend
                          c-c++-dap-adapters '(c-c++-test-adapter))
              (spacemacs//c-c++-setup-dap)))
          (should-not (featurep 'c-c++-test-adapter))
          (require 'dap-mode)
          (should (featurep 'c-c++-test-adapter)))
      (delete-directory dir t))))

(ert-deftest c-c++-dap-setup-commands-exist-from-the-start ()
  "The commands that install the adapters don't wait for `dap-mode'."
  (defvar spacemacs--dap-supported-modes)
  (let (spacemacs--dap-supported-modes
        c-mode-local-vars-hook
        c++-mode-local-vars-hook)
    (load (expand-file-name "packages.el" c-c++-test--layer-dir) nil t)
    (c-c++/pre-init-dap-mode)
    (dolist (command '(dap-codelldb-setup dap-cpptools-setup dap-gdb-lldb-setup))
      (should (commandp command)))))

(ert-deftest c-c++-lldb-asks-for-the-program ()
  "`dap-lldb' must not debug the source file, and calls commands interactively."
  (should (commandp dap-lldb-debugged-program-function))
  (let (asked)
    (cl-letf (((symbol-function 'read-file-name)
               (lambda (_prompt &optional dir &rest _)
                 (push dir asked)
                 "~/build/app")))
      (let ((default-directory "/src/"))
        (should (equal (call-interactively dap-lldb-debugged-program-function)
                       (expand-file-name "~/build/app")))
        (cl-letf (((symbol-function 'projectile-project-root)
                   (lambda (&rest _) "/project/")))
          (call-interactively dap-lldb-debugged-program-function)))
      (should (equal asked '("/project/" "/src/"))))))

(ert-deftest c-c++-lldb-program-function-can-be-customized ()
  "A value set before the layer is loaded, as a layer variable, is kept."
  (let ((dap-lldb-debugged-program-function 'ignore))
    (load (expand-file-name "config.el" c-c++-test--layer-dir) nil t)
    (should (eq dap-lldb-debugged-program-function 'ignore))))

(ert-deftest c-c++-clangd-switches-between-source-and-header ()
  "SPC m g o runs the command of `lsp-mode' in both modes."
  (let (c-c++-test--keys)
    (with-temp-buffer
      (spacemacs//c-c++-setup-backend)
      (should (equal lsp-disabled-clients '(ccls))))
    (dolist (mode '(c-mode c++-mode))
      (should (member (list mode "go" 'lsp-clangd-find-other-file)
                      c-c++-test--keys)))))

;;; Backends

(defun spacemacs/declare-prefix-for-mode (&rest _))

(dolist (directory '("core" "core/libs"))
  (add-to-list 'load-path (expand-file-name
                           (concat "../../../" directory)
                           c-c++-test--layer-dir)))
(require 'core-hooks)

(defvar spacemacs-jump-handlers-c-mode nil)
(defvar spacemacs-jump-handlers-c++-mode nil)
(defvar lsp-navigation 'both)
(load (expand-file-name "../../+tools/lsp/funcs.el" c-c++-test--layer-dir) nil t)
(load (expand-file-name "packages.el" c-c++-test--layer-dir) nil t)

(ert-deftest c-c++-backend-of-the-buffer-is-started ()
  "A backend set for a directory or file wins over the global one."
  (let (c-mode-local-vars-hook c++-mode-local-vars-hook auto-mode-alist
        c-c++-test--keys started)
    (c-c++/init-cc-mode)
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (push 'lsp started)))
              ((symbol-function 'eglot-ensure) (lambda () (push 'eglot started)))
              ((symbol-function 'ycmd-mode) (lambda () (push 'ycmd started))))
      (dolist (hook '(c-mode-local-vars-hook c++-mode-local-vars-hook))
        (dolist (backend '(lsp-clangd eglot ycmd nil))
          (setq started nil)
          (with-temp-buffer
            (setq-local c-c++-backend backend)
            (run-hooks hook))
          (should (equal started (pcase backend
                                   ('lsp-clangd '(lsp))
                                   ('nil nil)
                                   (_ (list backend))))))))
    ;; No question about the value in .dir-locals.el.
    (should (safe-local-variable-p 'c-c++-backend 'eglot))))

(ert-deftest c-c++-default-backend-follows-the-layers ()
  (let ((old c-c++-backend))
    (unwind-protect
        (pcase-dolist (`(,layers . ,backend) '(((lsp) . lsp-clangd)
                                               ((eglot) . eglot)
                                               ((lsp eglot) . lsp-clangd)
                                               (nil . nil)))
          (makunbound 'c-c++-backend)
          (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                     (lambda (layer) (memq layer layers))))
            (load (expand-file-name "config.el" c-c++-test--layer-dir) nil t))
          (should (eq c-c++-backend backend)))
      (setq c-c++-backend old))))

(ert-deftest c-c++-company-is-set-up-for-eglot-only ()
  "lsp-mode adds its backend itself."
  (let (c-mode-local-vars-hook c++-mode-local-vars-hook)
    (c-c++/post-init-company)
    (dolist (hook '(c-mode-local-vars-hook c++-mode-local-vars-hook))
      (dolist (backend '(eglot lsp-clangd))
        (setq c-c++-test--company nil)
        (with-temp-buffer
          (setq-local c-c++-backend backend)
          (run-hooks hook))
        (should (equal c-c++-test--company
                       (and (eq backend 'eglot)
                            '((:backends company-capf
                               :modes c-mode-common)))))))))

(ert-deftest c-c++-style-hooks-follow-their-variables ()
  (let ((c-mode-common-hook nil)
        (auto-mode-alist nil)
        c-mode-local-vars-hook c++-mode-local-vars-hook)
    (c-c++/init-cc-mode)
    (c-c++/init-google-c-style)
    (should-not c-mode-common-hook)
    (let ((c-c++-enable-google-style t)) (c-c++/init-google-c-style))
    (should (equal c-mode-common-hook '(google-set-c-style)))
    (setq c-mode-common-hook nil)
    (let ((c-c++-enable-auto-newline t)) (c-c++/init-cc-mode))
    (with-temp-buffer
      (c-mode)
      (should c-auto-newline))))

(ert-deftest c-c++-headers-open-in-the-chosen-mode ()
  (let* ((dir (make-temp-file "c-c++-utest-" t))
         (file (expand-file-name "a.h" dir)))
    (unwind-protect
        (progn
          (write-region "int f(void);\n" nil file nil 'quiet)
          (dolist (mode '(c-mode c++-mode))
            (let ((auto-mode-alist (copy-sequence auto-mode-alist))
                  (c-c++-default-mode-for-headers mode)
                  c-mode-local-vars-hook c++-mode-local-vars-hook)
              (c-c++/init-cc-mode)
              (with-temp-buffer
                (setq buffer-file-name file)
                (set-auto-mode)
                (should (eq major-mode mode))
                (setq buffer-file-name nil)))))
      (delete-directory dir t))))

(ert-deftest c-c++-ccls-requests-and-settings ()
  (provide 'ccls)
  (let ((c-c++-lsp-enable-semantic-highlight 'rainbow)
        (c-c++-lsp-semantic-highlight-method 'overlay)
        (ccls-sem-highlight-method nil)
        c-c++-test--keys calls rainbow)
    (cl-letf (((symbol-function 'ccls-use-default-rainbow-sem-highlight)
               (lambda () (setq rainbow t)))
              ((symbol-function 'evil-set-initial-state) #'ignore)
              ((symbol-function 'lsp-find-locations)
               (lambda (&rest args) (push args calls))))
      (with-temp-buffer
        (setq-local c-c++-backend 'lsp-ccls)
        (spacemacs//c-c++-setup-backend)
        (should (equal lsp-disabled-clients '(clangd))))
      (should (eq ccls-sem-highlight-method 'overlay))
      (should rainbow)
      (dolist (expected '(("g&" "textDocument/references" (:role 128))
                          ("gR" "textDocument/references" (:role 8))
                          ("gW" "textDocument/references" (:role 16))
                          ("gc" "$ccls/call")
                          ("gC" "$ccls/call" (:callee t))
                          ("gv" "$ccls/vars")
                          ("ghb" "$ccls/inheritance")
                          ("ghd" "$ccls/inheritance" (:derived t))
                          ("gmt" "$ccls/member" (:kind 2))
                          ("gmf" "$ccls/member" (:kind 3))
                          ("gmv" "$ccls/member" (:kind 0))))
        (setq calls nil)
        (call-interactively
         (nth 2 (seq-find (lambda (binding)
                            (equal (seq-take binding 2)
                                   (list 'c++-mode (car expected))))
                          c-c++-test--keys)))
        (should (equal calls (list (cdr expected)))))))
  (setq features (delq 'ccls features)))

;;; Formatting

(defmacro c-c++-test--with-clang-format (&rest body)
  "Evaluate BODY in a C buffer visiting a file, with a fake clang-format.
BODY can call `ranges' for the parts that were formatted, as (OFFSET LENGTH)."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "c-c++-utest-" t))
          (log (expand-file-name "log" dir))
          (program (expand-file-name "clang-format" dir))
          (buffer nil))
     (require 'clang-format)
     (unwind-protect
         (cl-flet ((ranges ()
                     (with-temp-buffer
                       (when (file-exists-p log) (insert-file-contents log))
                       (goto-char (point-min))
                       (let (result)
                         (while (re-search-forward
                                 "--offset \\([0-9]+\\) --length \\([0-9]+\\)"
                                 nil t)
                           (push (list (string-to-number (match-string 1))
                                       (string-to-number (match-string 2)))
                                 result))
                         (nreverse result)))))
           (write-region
            (concat "#!/bin/sh\necho \"$*\" >> '" log "'\ncat > /dev/null\n"
                    "printf \"<?xml version='1.0'?>\\n<replacements "
                    "xml:space='preserve' incomplete_format='false'>\\n"
                    "</replacements>\\n\"\n")
            nil program nil 'quiet)
           (set-file-modes program #o755)
           (let ((clang-format-executable program))
             (setq buffer (find-file-noselect (expand-file-name "a.c" dir)))
             (with-current-buffer buffer
               (c-mode)
               (insert "int a;\nint f(void)\n{\nreturn 0;\n}\n")
               ,@body)))
       (when buffer
         (with-current-buffer buffer (set-buffer-modified-p nil))
         (kill-buffer buffer))
       (delete-directory dir t))))

(defun c-c++-test--press (key)
  "Run the command which the clang-format setup binds to KEY for C."
  (let (c-mode-hook c++-mode-hook c-c++-test--keys)
    (c-c++/init-clang-format)
    (call-interactively
     (nth 2 (seq-find (lambda (binding)
                        (equal (seq-take binding 2) (list 'c-mode key)))
                      c-c++-test--keys)))))

(ert-deftest c-c++-clang-format-takes-region-function-or-buffer ()
  (c-c++-test--with-clang-format
    (let ((transient-mark-mode t))
      (goto-char (point-min))
      (c-c++-test--press "==")
      (set-mark (point-min))
      (goto-char 8)
      (activate-mark)
      (c-c++-test--press "==")
      (deactivate-mark)
      (search-forward "return")
      (let ((point (point)))
        (c-c++-test--press "=f")
        (should (= (point) point))
        (should-not (region-active-p)))
      (should (equal (ranges)
                     (list (list 0 (1- (point-max)))
                           '(0 7)
                           ;; From the start of the function to its end.
                           (list 7 (- (point-max) 8))))))))

(ert-deftest c-c++-clang-format-on-save-follows-the-variable ()
  (let ((c-c++-enable-clang-format-on-save t)
        c-mode-hook c++-mode-hook c-c++-test--keys)
    (c-c++/init-clang-format)
    (c-c++-test--with-clang-format
      (let ((make-backup-files nil))
        (save-buffer)
        (should (= (length (ranges)) 1))
        ;; Turned off for this file.
        (setq-local c-c++-enable-clang-format-on-save nil)
        (insert "int b;\n")
        (save-buffer)
        (should (= (length (ranges)) 1)))))
  (let ((c-c++-enable-clang-format-on-save nil)
        c-mode-hook c++-mode-hook c-c++-test--keys)
    (c-c++/init-clang-format)
    (should-not c-mode-hook)
    (should-not c++-mode-hook)))

(ert-deftest c-c++-formatter-indents-or-leaves-it-to-cc-mode ()
  (let (calls)
    (with-temp-buffer
      (c-mode)
      (insert "int f(void)\n{\nreturn 0;\n}\n")
      (let (c-mode-common-hook auto-mode-alist
            c-mode-local-vars-hook c++-mode-local-vars-hook)
        (c-c++/init-cc-mode)
        (should-not c-mode-common-hook)
        (let ((c-c++-formatter-indent-line t)) (c-c++/init-cc-mode))
        (run-hooks 'c-mode-common-hook))
      (goto-char (point-min))
      (forward-line 2)
      (cl-letf (((symbol-function 'executable-find) #'ignore))
        (indent-according-to-mode))
      (beginning-of-line)
      (should (looking-at-p (format "^ \\{%d\\}return" c-basic-offset)))
      (back-to-indentation)
      (delete-horizontal-space)
      ;; clang-format is used if it is installed.
      (cl-letf (((symbol-function 'executable-find) #'identity)
                ((symbol-function 'clang-format-region)
                 (lambda (&rest _) (interactive) (push 'clang calls))))
        (indent-according-to-mode))
      (should (equal calls '(clang)))
      (setq calls nil)
      ;; With LSP the server formats, and cc-mode stays out of it.
      (setq-local lsp-mode t)
      (cl-letf (((symbol-function 'lsp-format-region)
                 (lambda () (interactive) (push 'lsp calls))))
        (indent-according-to-mode))
      (should (equal calls '(lsp)))
      (should (looking-at-p "return")))))

(ert-deftest c-c++-includes-are-organized-on-save-when-enabled ()
  (let* ((dir (make-temp-file "c-c++-utest-" t))
         (buffer (find-file-noselect (expand-file-name "a.cc" dir)))
         (calls 0))
    (unwind-protect
        (cl-letf (((symbol-function 'cpp-auto-include)
                   (lambda () (interactive) (cl-incf calls))))
          (with-current-buffer buffer
            (let ((make-backup-files nil)
                  (c-c++-enable-organize-includes-on-save t))
              (let (c++-mode-hook)
                (c-c++/init-cpp-auto-include)
                (run-hooks 'c++-mode-hook))
              (insert "int a;\n")
              (save-buffer)
              (should (= calls 1))
              (setq-local c-c++-enable-organize-includes-on-save nil)
              (insert "int b;\n")
              (save-buffer)
              (should (= calls 1)))))
      (kill-buffer buffer)
      (delete-directory dir t))))

;;; c-c++-utest.el ends here
