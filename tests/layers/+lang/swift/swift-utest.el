;;; swift-utest.el --- Unit tests for the Swift layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with swift-mode on `load-path':
;;   emacs -Q --batch -L <swift-mode> -l swift-utest.el -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)
(require 'use-package)
(require 'swift-mode-autoloads)

(defconst swift-test--root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defvar swift-test--leader-keys nil)

(add-to-list 'load-path (expand-file-name "core" swift-test--root))
(add-to-list 'load-path (expand-file-name "core/libs" swift-test--root))
(require 'validate)
(require 'core-customization)

(defun configuration-layer/layer-used-p (_layer) t)
(defun spacemacs/declare-prefix-for-mode (&rest _))
(defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
  (while bindings
    (push (list mode (pop bindings) (pop bindings)) swift-test--leader-keys)))

(defvar swift-test--company nil)
(defmacro spacemacs|add-company-backends (&rest props)
  `(push ',props swift-test--company))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+lang/swift/" file) swift-test--root)
        nil t))

(ert-deftest swift-repl-switches-back-to-the-source-buffer ()
  (swift/init-swift-mode)
  (let ((source (generate-new-buffer "source.swift"))
        ;; `run-swift' waits for the first output.
        (command '("sh" "-c" "echo ready; exec cat"))
        repl)
    (unwind-protect
        (save-window-excursion
          (switch-to-buffer source)
          ;; `run-swift' does not load swift-mode.el itself.
          (run-swift command)
          (setq repl (current-buffer))
          (should (derived-mode-p 'swift-repl-mode))
          (should (member '(swift-repl-mode "ss" spacemacs/swift-repl-mode-switch-back)
                          swift-test--leader-keys))
          (should (eq (key-binding (kbd "C-c C-z"))
                      'spacemacs/swift-repl-mode-switch-back))
          ;; Running it again from the REPL keeps the source buffer.
          (run-swift command)
          (call-interactively (key-binding (kbd "C-c C-z")))
          (should (eq (window-buffer) source))
          (kill-buffer source)
          (with-current-buffer repl
            (spacemacs/swift-repl-mode-switch-back)))
      (when (buffer-live-p repl)
        (let ((process (get-buffer-process repl)))
          (when process
            (set-process-query-on-exit-flag process nil)))
        (kill-buffer repl))
      (when (buffer-live-p source)
        (kill-buffer source)))))

(ert-deftest swift-company-is-set-up-for-the-first-buffer ()
  (let (setup)
    (cl-letf (((symbol-function 'spacemacs//swift-setup-company)
               (lambda () (setq setup t))))
      ;; Hooks for local variables run after `swift-mode-hook', too late for
      ;; the functions that the setup adds to it.
      (swift/post-init-company)
      (should setup))))

(ert-deftest swift-lsp-executable-path-does-not-need-an-existing-file ()
  (dolist (value (list (default-value 'swift-lsp-executable-path)
                       "sourcekit-lsp" "/no/such/sourcekit-lsp"
                       ;; Exists on macOS, but is not writable.
                       "/usr/bin/sourcekit-lsp"))
    ;; Signals an error for an invalid value.
    (validate-value value (custom-variable-type 'swift-lsp-executable-path)))
  (should-not (file-name-absolute-p
               (default-value 'swift-lsp-executable-path))))

(ert-deftest swift-files-open-in-swift-mode-and-start-the-backend ()
  (let ((auto-mode-alist (copy-sequence auto-mode-alist))
        swift-mode-local-vars-hook
        (started 0))
    (swift/init-swift-mode)
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (cl-incf started))))
      (dolist (expected '((no-company . 0) (lsp . 1)))
        (with-temp-buffer
          (setq buffer-file-name "/no/such/a.swift")
          (set-auto-mode)
          (should (eq major-mode 'swift-mode))
          (setq-local swift-backend (car expected))
          (run-hooks 'swift-mode-local-vars-hook)
          (setq buffer-file-name nil))
        (should (= started (cdr expected)))))))

(ert-deftest swift-lsp-server-is-the-configured-one ()
  (let ((swift-lsp-executable-path "/opt/swift/sourcekit-lsp"))
    (swift/init-lsp-sourcekit)
    (should-not (featurep 'lsp-sourcekit))
    (require 'lsp-mode)
    (require 'lsp-sourcekit)
    (should (equal lsp-sourcekit-executable "/opt/swift/sourcekit-lsp"))))

(ert-deftest swift-backend-decides-about-packages-and-completion ()
  (dolist (backend '(lsp no-company))
    (let ((swift-backend backend)
          (swift-test--company nil))
      (should (eq (and (eval (plist-get (cdr (assq 'lsp-sourcekit swift-packages))
                                        :toggle)
                             t)
                       t)
                  (eq backend 'lsp)))
      (swift/post-init-company)
      (should (equal swift-test--company
                     (and (eq backend 'lsp)
                          '((:backends company-capf :modes swift-mode))))))))

(ert-deftest swift-default-backend-follows-the-lsp-layer ()
  (let ((old swift-backend))
    (unwind-protect
        (dolist (expected '((always . lsp) (ignore . no-company)))
          (makunbound 'swift-backend)
          (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                     (car expected)))
            (load (expand-file-name "layers/+lang/swift/config.el"
                                    swift-test--root)
                  nil t))
          (should (eq swift-backend (cdr expected))))
      (setq swift-backend old))))

(ert-deftest swift-keys-send-code-to-the-repl ()
  (setq swift-test--leader-keys nil)
  (swift/init-swift-mode)
  (require 'swift-mode)
  (let (calls)
    (cl-letf (((symbol-function 'swift-mode:run-repl)
               (lambda (&rest _) (interactive) (push 'run calls)))
              ((symbol-function 'swift-mode:send-buffer)
               (lambda (&rest _) (interactive) (push 'buffer calls)))
              ((symbol-function 'swift-mode:send-region)
               (lambda (&rest _) (interactive) (push 'region calls))))
      (dolist (key '("ss" "sb" "sr"))
        (call-interactively
         (nth 2 (seq-find (lambda (binding)
                            (equal (seq-take binding 2) (list 'swift-mode key)))
                          swift-test--leader-keys)))))
    (should (equal (reverse calls) '(run buffer region)))))

(ert-deftest swift-is-checked-by-flycheck ()
  (let (checked)
    (cl-letf (((symbol-function 'spacemacs/enable-flycheck)
               (lambda (mode) (push mode checked))))
      (swift/post-init-flycheck))
    (should (equal checked '(swift-mode)))))
