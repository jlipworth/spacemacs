;;; org-utest.el --- Unit tests for the Org and spacemacs-org layers -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with ELPA packages on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst org-test--repo-root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defconst org-test--org-layer-dir
  (expand-file-name "layers/+emacs/org/" org-test--repo-root))

(defconst org-test--spacemacs-org-dir
  (expand-file-name "layers/+spacemacs/spacemacs-org/" org-test--repo-root))

(defun org-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "org-utest-" nil ".el"))
        (state (make-temp-file "org-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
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

(ert-deftest org-download-deferred-until-dnd-or-command ()
  (org-test--run-isolated
   `(progn
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      (org/init-org-download)
      ;; `org-download-enable' must not be hooked on `org-mode-hook'.
      (should-not (and (boundp 'org-mode-hook)
                       (memq 'org-download-enable org-mode-hook)))
      (should-not (featurep 'org-download))
      ;; Lazy dnd dispatchers are registered.
      (should (rassq 'spacemacs//org-download-dnd dnd-protocol-alist))
      (should (rassq 'spacemacs//org-download-dnd-base64 dnd-protocol-alist))
      ;; Dragging onto a non-Org buffer falls back without loading `org-download'.
      (let ((fallback-called nil))
        (cl-letf (((symbol-function 'dnd-handle-one-url)
                   (lambda (_win action uri)
                     (setq fallback-called (list action uri))
                     action)))
          (with-temp-buffer
            (text-mode)
            (should (eq 'copy (spacemacs//org-download-dnd "https://example.com/a.png" 'copy)))
            (should (equal '(copy "https://example.com/a.png") fallback-called))
            (should-not (featurep 'org-download))
            (should-not (spacemacs//org-download-dnd-base64 "data:image/png;base64,AA==" 'copy))
            (should-not (featurep 'org-download)))))
      ;; Dragging onto an Org buffer delegates to `org-download-dnd'.
      (let ((dnd-called nil))
        (cl-letf (((symbol-function 'org-download-dnd)
                   (lambda (uri action) (setq dnd-called (list uri action)) 'copy)))
          (with-temp-buffer
            (org-mode)
            (should-not (featurep 'org-download))
            (should (eq 'copy (spacemacs//org-download-dnd "https://example.com/a.png" 'copy)))
            (should (equal '("https://example.com/a.png" copy) dnd-called))))))))

(ert-deftest org-habit-deferred-until-org-agenda-loads ()
  (org-test--run-isolated
   `(progn
      (defvar dotspacemacs-major-mode-leader-key ",")
      (defvar which-key-inhibit nil)
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defmacro spacemacs|define-transient-state (&rest _) nil)
      (defmacro evilified-state-evilify-map (&rest _) nil)
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      (org/init-org-agenda)
      (with-temp-buffer
        (org-mode)
        ;; Opening an org buffer must NOT eagerly load org-habit or org-agenda.
        (should-not (memq 'org-habit org-modules))
        (should-not (featurep 'org-habit))
        (should-not (featurep 'org-agenda)))
      ;; Requiring org-agenda loads org-habit via `:config'.
      (require 'org-agenda)
      (should (featurep 'org-habit))
      (should (memq 'org-habit org-modules)))))

(ert-deftest org-export-backends-and-valign-and-roam-ui-deferred ()
  (org-test--run-isolated
   `(progn
      (defun spacemacs/set-leader-keys (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defmacro spacemacs|diminish (&rest _) nil)
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "layers/+web-services/confluence/packages.el" org-test--repo-root) nil t)
      ;; Export backends use :after ox (not org :post-config).
      (should-not (fboundp 'org/pre-init-ox-epub))
      (should-not (fboundp 'org/pre-init-ox-twbs))
      (should-not (fboundp 'org/pre-init-org-re-reveal))
      (should-not (fboundp 'confluence/pre-init-ox-confluence))
      (org/init-ox-epub)
      (org/init-ox-twbs)
      (org/init-org-re-reveal)
      (confluence/init-ox-confluence)
      (org/init-valign)
      (org/init-org-roam-ui)
      ;; Requiring `org' alone does not trigger `ox', `valign', or `org-roam-ui'.
      (require 'org)
      (should-not (featurep 'ox))
      (should-not (featurep 'valign))
      (should-not (featurep 'org-roam-ui))
      ;; `org-roam-ui' defaults are set in `:init' (before user-config override).
      (should (eq t org-roam-ui-sync-theme))
      (should (eq t org-roam-ui-follow)))))

(ert-deftest org-babel-loads-only-requested-language-on-demand ()
  (org-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      (org/init-ob)
      (require 'org)
      (setq org-babel-load-languages
            '((emacs-lisp . t) (shell . t) (python . t) (sql . t) (C . nil)))
      ;; Alias "sh" loads only `ob-shell', leaving `ob-python' and `ob-sql' unloaded.
      (spacemacs//org-babel-execute-src-block-advice nil '("sh" "echo hi" nil))
      (should (featurep 'ob-shell))
      (should (fboundp 'org-babel-execute:sh))
      (should-not (featurep 'ob-python))
      (should-not (featurep 'ob-sql))
      (should-not (featurep 'ob-C))
      ;; Export advice loads `ob-python' on demand without loading `ob-sql'.
      (spacemacs//org-babel-exp-results-advice '("python" "1+1" nil))
      (should (featurep 'ob-python))
      (should-not (featurep 'ob-sql))
      ;; Disabled language (C . nil) is not loaded.
      (spacemacs//org-babel-load-language "C")
      (should-not (featurep 'ob-C)))))
