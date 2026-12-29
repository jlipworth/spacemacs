;;; funcs.el --- Javascript Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Muneeb Shaikh <muneeb@reversehack.in>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.



;; backend

(defun spacemacs//javascript-setup-backend ()
  "Conditionally setup javascript backend."
  (pcase javascript-backend
    ('tern (spacemacs//javascript-setup-tern))
    ('tide (spacemacs//javascript-setup-tide))
    ('lsp (spacemacs//javascript-setup-lsp))))

(defun spacemacs//javascript-setup-company ()
  "Conditionally setup company based on backend."
  (when (and (eq javascript-backend 'tide)
             (configuration-layer/layer-used-p 'tide))
    (spacemacs//tide-setup-company 'js2-mode)))

(defun spacemacs//javascript-setup-dap ()
  "Conditionally setup javascript DAP integration."
  ;; currently DAP is only available using LSP
  (when (eq javascript-backend 'lsp)
    (spacemacs//javascript-setup-lsp-dap)))

(defun spacemacs//javascript-setup-next-error-fn ()
  "If the `syntax-checking' layer is enabled, then disable `js2-mode''s
`next-error-function', and let `flycheck' handle any errors."
  (when (configuration-layer/layer-used-p 'syntax-checking)
    (setq-local next-error-function nil)))

;; lsp

(defun spacemacs//javascript-global-executable (program)
  "Return the file name of PROGRAM, or nil if it is not installed globally.
Ignore the programs of the project, also when `node-add-modules-path' is
non-nil, and links to them: opening a file must not run them."
  (let ((root (lsp--suggest-project-root)))
    (locate-file program
                 (cl-remove-if
                  (lambda (dir)
                    (or (not (file-name-absolute-p dir))
                        (string-match-p "/node_modules/"
                                        (file-name-as-directory (file-truename dir)))
                        (and root (file-in-directory-p dir root))))
                  (delq nil (copy-sequence (default-value 'exec-path))))
                 exec-suffixes
                 ;; `file-in-directory-p' follows links.
                 (lambda (file)
                   (and (file-executable-p file)
                        (not (and root (file-in-directory-p file root))))))))

(defun spacemacs//javascript-select-lsp-server ()
  "Use the language server of TypeScript 7 in this buffer if needed.
TypeScript 7 has its own server, but no `tsserver', which `ts-ls' needs.
`lsp-mode' selects `ts-ls' anyway and then fails."
  (require 'lsp-javascript)
  (unless (or (not (boundp 'lsp-clients-tsgo-path))
              lsp-clients-typescript-prefer-use-project-ts-server
              (lsp--client-disabled-p major-mode 'ts-ls)
              (ignore-errors (lsp-package-path 'typescript)))
    (when-let* ((server (or (spacemacs//javascript-global-executable
                             lsp-clients-tsgo-path)
                            (spacemacs//javascript-global-executable "tsc"))))
      (setq-local lsp-disabled-clients (cons 'ts-ls lsp-disabled-clients)
                  lsp-clients-tsgo-path server))))

(defun spacemacs//javascript-setup-lsp ()
  "Setup lsp backend."
  (if (configuration-layer/layer-used-p 'lsp)
      (progn
        (unless javascript-lsp-linter
          (setq-local lsp-diagnostics-provider :none))
        (spacemacs//javascript-select-lsp-server)
        (lsp-deferred))
    (message (concat "`lsp' layer is not installed, "
                     "please add `lsp' layer to your dotfile."))))

(defun spacemacs//javascript-setup-lsp-dap ()
  "Setup DAP integration."
  (with-eval-after-load 'dap-mode
    (require 'dap-firefox)
    (require 'dap-chrome)
    ;; Node.js, for JavaScript and TypeScript
    (require 'dap-js)
    (dap-register-debug-template "Node Run Current File"
                                 (list :type "pwa-node"
                                       :request "launch"
                                       :name "Node Run Current File"
                                       :cwd "${workspaceFolder}"
                                       :program "${file}"))))


;; tern
(defun spacemacs//javascript-setup-tern ()
  (if (configuration-layer/layer-used-p 'tern)
      ;; `tern-command' is unbound here unless the user set it
      (when (executable-find (or (car (bound-and-true-p tern-command)) "tern"))
        (spacemacs/tern-setup-tern))
    (message (concat "Tern was configured as the javascript backend but "
                     "the `tern' layer is not present in your `.spacemacs'!"))))


;; tide
(defun spacemacs//javascript-setup-tide ()
  "Setup tide backend, also for React and TypeScript."
  (if (configuration-layer/layer-used-p 'tide)
      (spacemacs//tide-setup)
    (message (concat "Tide was configured as the backend but "
                     "the `tide' layer is not present in your `.spacemacs'!"))))


;; js-doc

(defun spacemacs/js-doc-set-key-bindings (mode)
  "Setup the key bindings for `js2-doc' for the given MODE."
  (spacemacs/declare-prefix-for-mode mode "mrd" "documentation")
  (spacemacs/set-leader-keys-for-major-mode mode
    "rdb" 'js-doc-insert-file-doc
    "rdf" (if (configuration-layer/package-used-p 'yasnippet)
              'js-doc-insert-function-doc-snippet
            'js-doc-insert-function-doc)
    "rdt" 'js-doc-insert-tag
    "rdh" 'js-doc-describe-tag))


;; skewer

(defun spacemacs/skewer-start-repl ()
  "Attach a browser to Emacs and start a skewer REPL."
  (interactive)
  (run-skewer)
  (skewer-repl))

(defun spacemacs/skewer-load-buffer-and-focus ()
  "Execute whole buffer in browser and switch to REPL in insert state."
  (interactive)
  (skewer-load-buffer)
  (skewer-repl)
  (evil-insert-state))

(defun spacemacs/skewer-eval-defun-and-focus ()
  "Execute function at point in browser and switch to REPL in insert state."
  (interactive)
  (skewer-eval-defun)
  (skewer-repl)
  (evil-insert-state))

(defun spacemacs/skewer-eval-region (beg end)
  "Execute the region as JavaScript code in the attached browser."
  (interactive "r")
  (skewer-eval (buffer-substring beg end) #'skewer-post-minibuffer))

(defun spacemacs/skewer-eval-region-and-focus (beg end)
  "Execute the region in browser and swith to REPL in insert state."
  (interactive "r")
  (spacemacs/skewer-eval-region beg end)
  (skewer-repl)
  (evil-insert-state))


;; Others

(defun spacemacs//javascript-setup-checkers ()
  (when-let* ((found (executable-find "eslint_d")))
    (setq-local flycheck-javascript-eslint-executable found)))

(defun spacemacs/javascript-format ()
  "Call formatting tool specified in `javascript-fmt-tool'."
  (interactive)
  (pcase javascript-fmt-tool
    ('prettier (call-interactively 'prettier-js))
    ('web-beautify (call-interactively 'web-beautify-js))
    (_ (error (concat "%s isn't valid javascript-fmt-tool value."
                      " It should be 'web-beutify or 'prettier.")
              (symbol-name javascript-fmt-tool)))))

(defun spacemacs/javascript-fmt-before-save-hook ()
  (add-hook 'before-save-hook 'spacemacs/javascript-format t t))
