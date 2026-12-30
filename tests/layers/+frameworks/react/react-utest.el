;;; react-utest.el --- Unit tests for the react layer -*- lexical-binding: t; -*-

;; Run in a batch Emacs with `js2-mode', `rjsx-mode', `flycheck', `emmet-mode',
;; `yasnippet', `prettier-js', `web-beautify' and `use-package' on `load-path'.
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(defconst react-test--root
  (expand-file-name "../../../../" (file-name-directory
                                    (or load-file-name buffer-file-name))))

(defvar react-test--keys nil "List of (MODE KEY COMMAND).")
(defvar spacemacs--dap-supported-modes)
(defvar react-backend)
(defvar spacemacs-js2-mode-map (make-sparse-keymap))
(defvar spacemacs-rjsx-mode-map (make-sparse-keymap))

(defmacro spacemacs|define-jump-handlers (&rest _) nil)
(defun configuration-layer/layer-used-p (layer) (memq layer '(lsp tide)))
(defun spacemacs/declare-prefix-for-mode (&rest _) nil)
(defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
  (cl-loop for (key command) on bindings by #'cddr
           do (push (list mode key command) react-test--keys)))
(defun spacemacs/enable-flycheck (_mode) nil)

;; The real hooks: `spacemacs/add-to-hooks' and `...-local-vars-hook'.
(load (concat react-test--root "core/core-versions.el") nil t)
(defvar dotspacemacs-scroll-bar-while-scrolling nil)
(load (concat react-test--root "core/core-hooks.el") nil t)
(load (concat react-test--root
              "layers/+spacemacs/spacemacs-defaults/funcs.el") nil t)
(add-hook 'hack-local-variables-hook #'spacemacs//run-local-vars-mode-hook)

(dolist (file '("+lang/javascript/config.el" "+lang/javascript/funcs.el"
                "+lang/javascript/packages.el"
                "+frameworks/react/config.el" "+frameworks/react/funcs.el"
                "+frameworks/react/packages.el"
                "+tools/prettier/config.el" "+tools/prettier/packages.el"
                "+tools/web-beautify/config.el"
                "+tools/web-beautify/packages.el"))
  (load (concat react-test--root "layers/" file) nil t))

(dolist (package '("js2-mode" "rjsx-mode" "emmet-mode" "prettier-js"
                   "web-beautify"))
  (load (concat package "-autoloads") nil t))

(defvar js2-mode-hook)
(defvar js2-mode-local-vars-hook)
(defvar rjsx-mode-hook)
(defvar rjsx-mode-local-vars-hook)

(defmacro react-test--with-layers (&rest body)
  "Initialize the modes of both layers with the current variables, run BODY."
  (declare (indent 0) (debug t))
  `(let (js2-mode-hook js2-mode-local-vars-hook
         rjsx-mode-hook rjsx-mode-local-vars-hook
         react-test--keys
         (auto-mode-alist auto-mode-alist)
         (magic-mode-alist nil)
         (safe-local-variable-values nil))
     (javascript/init-js2-mode)
     (react/init-rjsx-mode)
     ,@body))

(defmacro react-test--with-file (name content &rest body)
  "Visit a file NAME with CONTENT, as the user does, and run BODY there."
  (declare (indent 2) (debug t))
  (let ((dir (gensym "dir")) (buffer (gensym "buffer")))
    `(let* ((,dir (make-temp-file "react-utest-" t))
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

(defun react-test--mode (name content)
  "Return the major mode of a file NAME with CONTENT."
  (react-test--with-file name content major-mode))

(ert-deftest react-files-are-recognized-by-their-imports ()
  (let ((javascript-backend 'none))
    (react-test--with-layers
      (dolist (content '("import React from 'react';\n"
                         "import React, { useState } from \"react\";\n"
                         "const React = require('react');\n"
                         "import React from 'preact/compat';\n"
                         "// A component\n'use strict';\nimport x from 'react';\n"
                         "// old: import x from 'react'\nimport y from 'react';\n"
                         "/* don't */ import x from 'react';\n"
                         "const x = <p>Don't</p>;\nimport y from 'react';\n"
                         "const r = /'/;\nimport y from 'react';\n"))
        (ert-info (content)
          (should (eq (react-test--mode "a.js" content) 'rjsx-mode))))
      (dolist (content '("const a = 1;\n"
                         "const s = \"import x from 'react'\";\n"
                         "// old: import x from 'react'\nconst a = 1;\n"
                         "/* moved from \"react\" */\nconst a = 1;\n"
                         "const r = / from 'react'/;\n"))
        (ert-info (content)
          (should (eq (react-test--mode "a.js" content) 'js2-mode))))
      ;; Only JavaScript files.
      (should-not (eq (react-test--mode "a.txt" "import React from 'react';\n")
                      'rjsx-mode))
      (should (eq (react-test--mode "a.jsx" "const a = <p/>;\n") 'rjsx-mode)))))

(ert-deftest react-buffers-start-the-javascript-backend ()
  (let (calls)
    (cl-letf (((symbol-function 'spacemacs//tide-setup)
               (lambda () (push '(tide) calls)))
              ((symbol-function 'spacemacs//javascript-setup-tern)
               (lambda () (push '(tern) calls)))
              ((symbol-function 'spacemacs//javascript-select-lsp-server)
               #'ignore)
              ((symbol-function 'lsp-deferred)
               (lambda ()
                 (push (list 'lsp (bound-and-true-p lsp-diagnostics-provider))
                       calls))))
      (pcase-dolist (`(,backend ,linter ,expected)
                     '((lsp t (lsp nil)) (lsp nil (lsp :none))
                       (tide t (tide)) (tern t (tern)) (nil t)))
        (let ((javascript-backend backend)
              (javascript-lsp-linter linter))
          (setq calls nil)
          (react-test--with-layers
            (react-test--with-file "a.jsx" ""
              (should (eq major-mode 'rjsx-mode))))
          (should (equal calls (and expected (list expected))))))
      ;; A file or directory can choose another backend.
      (let ((javascript-backend 'lsp))
        (setq calls nil)
        (react-test--with-layers
          (react-test--with-file "a.jsx" "// -*- javascript-backend: tern; -*-\n"
            (should (eq javascript-backend 'tern))))
        (should (equal calls '((tern)))))
      ;; `react-backend' wins if it is set.
      (let ((javascript-backend 'tern) (react-backend 'lsp))
        (setq calls nil)
        (react-test--with-layers
          (react-test--with-file "a.jsx" "" nil))
        (should (equal calls '((lsp nil))))))))

(ert-deftest react-debugging-follows-the-react-backend ()
  (let (calls)
    (cl-letf (((symbol-function 'spacemacs//react-setup-backend) #'ignore)
              ((symbol-function 'spacemacs//javascript-setup-lsp-dap)
               (lambda () (push 'dap calls))))
      (pcase-dolist (`(,javascript ,react ,expected)
                     '((lsp nil (dap)) (tern lsp (dap)) (lsp tern nil)))
        (let ((javascript-backend javascript) (react-backend react)
              (spacemacs--dap-supported-modes nil))
          (setq calls nil)
          (react-test--with-layers
            (react/pre-init-dap-mode)
            (react-test--with-file "a.jsx" "" nil))
          (should (equal calls expected))
          (should (equal spacemacs--dap-supported-modes
                         (and expected '(rjsx-mode)))))))))

(ert-deftest react-backend-without-its-layer-only-warns ()
  (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'ignore))
    (dolist (backend '(tide tern lsp))
      (let ((javascript-backend backend))
        (react-test--with-layers
          (react/post-init-company)
          (react-test--with-file "a.jsx" ""
            ;; Emacs only shows an error of this hook when it opens the file.
            (spacemacs//run-local-vars-mode-hook)))))))

(ert-deftest react-completion-of-tide-is-only-used-with-tide ()
  (let (calls)
    (cl-letf (((symbol-function 'spacemacs//tide-setup) #'ignore)
              ((symbol-function 'spacemacs//javascript-select-lsp-server) #'ignore)
              ((symbol-function 'lsp-deferred) #'ignore)
              ((symbol-function 'spacemacs//tide-setup-company)
               (lambda (&rest modes) (push modes calls))))
      (pcase-dolist (`(,backend . ,expected) '((tide (rjsx-mode)) (lsp)))
        (let ((javascript-backend backend))
          (setq calls nil)
          (react-test--with-layers
            (react/post-init-company)
            (react-test--with-file "a.jsx" "" nil))
          (should (equal calls expected)))))))

(ert-deftest react-format-on-save-uses-the-javascript-formatter ()
  (let (calls)
    (cl-letf (((symbol-function 'prettier-js)
               (lambda () (interactive) (push 'prettier calls)))
              ((symbol-function 'web-beautify-js)
               (lambda () (interactive) (push 'web-beautify calls))))
      (pcase-dolist (`(,on-save ,tool ,expected)
                     '((t prettier (prettier)) (t web-beautify (web-beautify))
                       (nil prettier nil)))
        (let ((javascript-fmt-on-save on-save)
              (javascript-fmt-tool tool)
              (javascript-backend 'none))
          (setq calls nil)
          (react-test--with-layers
            (react-test--with-file "a.jsx" ""
              (insert "const a = <p/>;\n")
              (save-buffer)))
          (should (equal calls expected)))))))

(ert-deftest react-format-key-runs-the-javascript-formatter ()
  (pcase-dolist (`(,tool . ,command) '((prettier . prettier-js)
                                       (web-beautify . web-beautify-js)))
    (let ((javascript-fmt-tool tool)
          (spacemacs--prettier-modes nil)
          (spacemacs--web-beautify-modes nil)
          react-test--keys)
      (react/pre-init-prettier-js)
      (react/pre-init-web-beautify)
      (prettier/init-prettier-js)
      (web-beautify/init-web-beautify)
      (should (equal react-test--keys `((rjsx-mode "==" ,command)))))))

(ert-deftest react-buffers-check-with-eslint ()
  (require 'flycheck)
  (cl-letf (((symbol-function 'executable-find)
             (lambda (name &rest _) (and (equal name "eslint_d") "/bin/eslint_d"))))
    (let ((javascript-backend 'none))
      (react-test--with-layers
        (react/post-init-flycheck)
        (react-test--with-file "a.jsx" ""
          (dolist (checker '(javascript-eslint javascript-standard))
            (should (flycheck-checker-supports-major-mode-p checker
                                                            major-mode)))
          (should (equal flycheck-javascript-eslint-executable
                         "/bin/eslint_d")))))))

(ert-deftest react-next-error-is-left-to-syntax-checking ()
  (dolist (checking '(t nil))
    (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
               (lambda (layer) (and checking (eq layer 'syntax-checking)))))
      (let ((javascript-backend 'none))
        (react-test--with-layers
          (react-test--with-file "a.jsx" ""
            (should (eq (null next-error-function) checking))))))))

(ert-deftest react-buffers-expand-jsx-and-share-the-javascript-keys ()
  (require 'yasnippet)
  (let ((javascript-backend 'none))
    (react-test--with-layers
      (react/post-init-emmet-mode)
      (react/post-init-yasnippet)
      (react-test--with-file "a.jsx" ""
        (should emmet-mode)
        (should (memq 'js-mode yas--extra-modes))
        (insert "p.intro")
        (emmet-expand-line nil)
        (should (string-match-p "<p className=\"intro\">" (buffer-string)))
        ;; "C-d" deletes or scrolls as in other buffers.
        (should-not (lookup-key rjsx-mode-map (kbd "C-d")))
        (define-key spacemacs-js2-mode-map "x" #'ignore)
        (unwind-protect
            (should (eq (lookup-key spacemacs-rjsx-mode-map "x") #'ignore))
          (define-key spacemacs-js2-mode-map "x" nil))))))

;;; react-utest.el ends here
