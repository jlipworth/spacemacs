;;; lsp-utest.el --- Unit tests for the LSP layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with `lsp-mode', `company' and `use-package'
;; on `load-path'.  Each test starts a fresh Emacs, because the layer
;; configures lsp-mode when that is loaded.
(require 'ert)

(defconst lsp-test--layer-dir
  (expand-file-name "../../../../layers/+tools/lsp/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun lsp-test--run-isolated (form)
  "Run FORM in a fresh Emacs with the layer initialized."
  (let ((script (make-temp-file "lsp-utest-" nil ".el"))
        (state (file-name-as-directory (make-temp-file "lsp-utest-state-" t))))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,state
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                (defvar spacemacs-cache-directory ,state)
                (defvar spacemacs-start-directory ,state)
                (defvar spacemacs-jump-handlers nil)
                (defvar auto-completion-enable-snippets-in-popup t)
                (defvar lsp-test-keys nil)
                (defun configuration-layer/package-used-p (&rest _) nil)
                (defalias 'configuration-layer/package-usedp
                  'configuration-layer/package-used-p)
                (defun spacemacs/set-leader-keys-for-minor-mode (_mode &rest keys)
                  (setq lsp-test-keys (append keys lsp-test-keys)))
                (defun lsp-test-key (key)
                  (cl-loop for (k command) on lsp-test-keys by #'cddr
                           when (equal k key) return command))
                (load ,(expand-file-name "config.el" lsp-test--layer-dir) nil t)
                (load ,(expand-file-name "funcs.el" lsp-test--layer-dir) nil t)
                (load ,(expand-file-name "packages.el" lsp-test--layer-dir) nil t)
                (load "lsp-mode-autoloads" nil t)
                (load "company-autoloads" nil t)
                (setq lsp-diagnostics-provider :none)
                (lsp/init-lsp-mode)
                ,form)
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))

(ert-deftest lsp-snippets-follow-server-completions ()
  (lsp-test--run-isolated
   '(let ((group '(company-capf :with company-yasnippet :separate)))
      (require 'company)
      (require 'lsp-mode)
      (cl-flet ((backends-after (backends)
                  (with-temp-buffer
                    (setq-local company-backends (copy-sequence backends))
                    ;; Every registered capability enables the mode again.
                    (lsp-completion-mode 1)
                    (lsp-completion-mode 1)
                    company-backends)))
        ;; lsp-mode adds the entry.
        (should (equal (backends-after '(company-files))
                       (list group 'company-files)))
        ;; The entry exists and keeps its position.
        (should (equal (backends-after '(company-bbdb company-capf company-files))
                       (list 'company-bbdb group 'company-files)))
        ;; A grouped entry of a language layer does not come first.
        (should (equal (car (backends-after '((company-capf :with company-yasnippet))))
                       group))
        (setq auto-completion-enable-snippets-in-popup nil)
        (should (equal (backends-after '(company-files))
                       '(company-capf company-files)))))))

(ert-deftest lsp-manual-backends-are-decided-per-buffer ()
  (lsp-test--run-isolated
   '(progn
      (setq lsp-manage-backends-manually '(emacs-lisp-mode))
      (require 'company)
      ;; Loaded in a buffer that is not in the list.
      (require 'lsp-mode)
      (require 'lsp-completion)
      (cl-letf (((symbol-function 'lsp-feature?)
                 (lambda (method &rest _) (equal method "textDocument/completion"))))
        (cl-flet ((backends-in (mode)
                    (with-temp-buffer
                      (funcall mode)
                      (setq-local company-backends '(company-files))
                      (run-hooks 'lsp-configure-hook)
                      company-backends)))
          (should (equal (backends-in #'emacs-lisp-mode) '(company-files)))
          (should (memq 'company-files (backends-in #'text-mode)))
          (should (cdr (backends-in #'text-mode)))
          (setq lsp-manage-backends-manually :all)
          (should (equal (backends-in #'text-mode) '(company-files))))))))

(ert-deftest lsp-manual-backends-keep-their-capf-entry ()
  (lsp-test--run-isolated
   '(progn
      (setq lsp-manage-backends-manually :all)
      (require 'company)
      (require 'lsp-mode)
      (with-temp-buffer
        (setq-local company-backends '(company-capf company-files))
        (spacemacs//lsp-setup-manual-backends)
        (lsp-completion-mode 1)
        (should (equal company-backends '(company-capf company-files)))))))

(ert-deftest lsp-code-action-keys-request-their-kind ()
  (lsp-test--run-isolated
   '(let (kinds)
      (require 'lsp-mode)
      (cl-letf (((symbol-function 'lsp-execute-code-action-by-kind)
                 (lambda (kind) (push kind kinds))))
        (dolist (key '("af" "ar" "as"))
          (call-interactively (lsp-test-key key))))
      (should (equal (nreverse kinds) '("quickfix" "refactor" "source"))))))

;; lsp-dart and lsp-java do not come with lsp-mode.
(ert-deftest lsp-client-packages-are-found-as-by-require ()
  (lsp-test--run-isolated
   '(let* ((early (file-name-as-directory (make-temp-file "lsp-client-" t)))
           (late (file-name-as-directory (make-temp-file "lsp-client-" t)))
           (load-path (append (list early) load-path (list "/nonexistent" late)))
           searched)
      (require 'lsp-mode)
      (cl-flet ((client (directory name)
                  (with-temp-file (expand-file-name (concat name ".el") directory)
                    (insert (format "(defvar test-%s %S) (provide '%s)"
                                    name directory name)))))
        ;; Replaces the client of lsp-mode.
        (client early "lsp-bash")
        ;; Does not replace it.
        (client late "lsp-awk")
        (client late "lsp-dart")
        (client late "my-lsp-client"))
      (setq lsp-client-packages
            '(lsp-bash lsp-awk lsp-dart lsp-java my-lsp-client))
      (cl-letf* ((original (symbol-function 'require))
                 ((symbol-function 'require)
                  (lambda (feature &optional file noerror)
                    (when (and (memq feature lsp-client-packages) (not file))
                      (push feature searched))
                    (funcall original feature file noerror))))
        (lsp--require-packages)
        (should (equal test-lsp-bash early))
        (should (featurep 'lsp-awk))
        (should-not (boundp 'test-lsp-awk))
        (should (featurep 'lsp-dart))
        (should (featurep 'my-lsp-client))
        (should-not (featurep 'lsp-java))
        ;; Only the missing one needs the search.
        (should (equal searched '(lsp-java))))
      (delete-directory early t)
      (delete-directory late t))))

(ert-deftest lsp-client-packages-may-change-the-load-path ()
  (lsp-test--run-isolated
   '(let* ((first (file-name-as-directory (make-temp-file "lsp-client-" t)))
           (second (file-name-as-directory (make-temp-file "lsp-client-" t)))
           (load-path (cons first load-path)))
      (require 'lsp-mode)
      (make-directory (expand-file-name "clients" first))
      (with-temp-file (expand-file-name "clients/my-language.el" first)
        (insert "(provide 'clients/my-language)"))
      (with-temp-file (expand-file-name "my-client.el" first)
        (insert (format "(push %S load-path) (provide 'my-client)" second)))
      (with-temp-file (expand-file-name "my-late-client.el" second)
        (insert "(provide 'my-late-client)"))
      ;; Now comes before the client of lsp-mode.
      (with-temp-file (expand-file-name "lsp-bash.el" second)
        (insert "(defvar test-lsp-bash t) (provide 'lsp-bash)"))
      (setq lsp-client-packages
            '(clients/my-language my-client my-late-client lsp-bash))
      (lsp--require-packages)
      (dolist (package lsp-client-packages)
        (should (featurep package)))
      (should (boundp 'test-lsp-bash))
      (delete-directory first t)
      (delete-directory second t))))
