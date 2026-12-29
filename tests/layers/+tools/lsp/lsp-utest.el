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
                (defvar lsp-test-used nil)
                (defun configuration-layer/package-used-p (package)
                  (memq package lsp-test-used))
                (defalias 'configuration-layer/package-usedp
                  'configuration-layer/package-used-p)
                (defun spacemacs/set-leader-keys (&rest _))
                (defvar lsp-test-major-keys nil)
                (defun spacemacs/set-leader-keys-for-major-mode (mode &rest keys)
                  (while keys
                    (push (list mode (pop keys) (pop keys)) lsp-test-major-keys)))
                (defun spacemacs/set-leader-keys-for-minor-mode (mode &rest keys)
                  (when (eq mode 'lsp-mode)
                    (setq lsp-test-keys (append keys lsp-test-keys))))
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

;; The levels are never written out here: lsp-mode takes a level with an interned
;; name for one that it has defined.
(ert-deftest lsp-sideline-shows-tagged-diagnostics-in-the-color-of-the-severity ()
  (skip-unless (and (locate-library "lsp-ui") (locate-library "flycheck")))
  (lsp-test--run-isolated
   '(progn
      (defun spacemacs/lsp-define-key (&rest _))
      (lsp/init-lsp-ui)
      (require 'flycheck)
      (require 'lsp-diagnostics)
      (require 'lsp-ui)
      (cl-loop
       for (severity tags face) in '((1 [1] error) (2 [1] warning) (2 [2] warning)
                                     (3 [1] success) (4 [1] success) (2 nil warning))
       do (with-temp-buffer
            (insert "import os\n")
            (setq-local flycheck-mode t
                        lsp-ui-sideline-mode t
                        lsp-ui-sideline-show-diagnostics t)
            (let* ((level (lsp-diagnostics--flycheck-calculate-level severity tags))
                   (err (flycheck-error-new-at 1 1 level "unused" :end-column 10)))
              (cl-letf (((symbol-function 'flycheck-overlay-errors-in)
                         (lambda (&rest _) (list err)))
                        ((symbol-function 'lsp-ui-sideline--find-line)
                         (lambda (&rest _) (list (point-min) 0))))
                (lsp-ui-sideline--diagnostics (current-buffer) 1 10))
              (let* ((text (overlay-get (car lsp-ui-sideline--ovs) 'after-string))
                     (faces (get-text-property (1- (length text)) 'face text))
                     (used (cl-set-difference (ensure-list faces)
                                              '(lsp-ui-sideline-global))))
                (should (= 1 (length used)))
                (should (facep (car used)))
                (dolist (attribute '(:foreground :underline :weight))
                  (should (equal (face-attribute (car used) attribute nil t)
                                 (face-attribute face attribute nil t)))))))))))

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

(ert-deftest lsp-navigation-keys-follow-the-chosen-style ()
  (lsp-test--run-isolated
   '(cl-flet ((bound (style used)
                (setq lsp-navigation style
                      lsp-test-used used
                      lsp-test-keys nil)
                (spacemacs/lsp-bind-keys)
                (mapcar #'lsp-test-key '("gd" "Gd" "gs" "gS" "gh" "ghh")))
              (references ()
                (mapcar #'lsp-test-key '("gr" "Gr"))))
      ;; Nothing is bound before lsp-mode is loaded.
      (should-not lsp-test-keys)
      (require 'lsp-mode)
      (should (eq (lsp-test-key "gd") 'xref-find-definitions))
      (should (eq (lsp-test-key "Gd") 'lsp-ui-peek-find-definitions))
      (should (equal (references) '(xref-find-references
                                    lsp-ui-peek-find-references)))
      ;; Keys which do the same in every style.
      (dolist (expected '(("aa" . lsp-execute-code-action)
                          ("=b" . lsp-format-buffer)
                          ("rr" . lsp-rename)
                          ("br" . lsp-workspace-restart)
                          ("bs" . lsp-workspace-shutdown)
                          ("hh" . lsp-describe-thing-at-point)))
        (should (eq (lsp-test-key (car expected)) (cdr expected)))
        (should (commandp (cdr expected))))
      (should (equal (bound 'simple nil)
                     '(xref-find-definitions nil lsp-ui-find-workspace-symbol
                       nil nil nil)))
      (should (equal (bound 'peek nil)
                     '(lsp-ui-peek-find-definitions nil
                       lsp-ui-peek-find-workspace-symbol lsp-treemacs-symbols
                       nil nil)))
      (should (equal (bound 'both '(lsp-treemacs))
                     '(xref-find-definitions lsp-ui-peek-find-definitions
                       lsp-ui-find-workspace-symbol nil
                       "hierarchy" lsp-treemacs-call-hierarchy)))
      ;; The symbol search follows the completion framework.
      (should (equal (cl-subseq (bound 'simple '(helm)) 2 4)
                     '(helm-lsp-workspace-symbol
                       helm-lsp-global-workspace-symbol)))
      (should (equal (cl-subseq (bound 'simple '(ivy)) 2 4)
                     '(lsp-ivy-workspace-symbol
                       lsp-ivy-global-workspace-symbol)))
      (should (eq (nth 2 (bound 'simple '(consult-lsp)))
                  'consult-lsp-symbols)))))

(ert-deftest lsp-extension-commands-send-their-request ()
  "Language layers bind server specific requests with these functions."
  (lsp-test--run-isolated
   '(let (calls)
      (require 'lsp-mode)
      (cl-letf (((symbol-function 'lsp-find-locations)
                 (lambda (&rest args) (push (cons 'find args) calls)))
                ((symbol-function 'lsp-ui-peek-find-custom)
                 (lambda (&rest args) (push (cons 'peek args) calls))))
        (spacemacs/lsp-define-extensions "lang" "server" 'plain "$server/plain")
        (spacemacs/lsp-define-extensions
         "lang" "server" 'extra "$server/extra" '(:kind 2))
        (cl-flet ((press (style)
                    (setq lsp-navigation style
                          lsp-test-major-keys nil
                          calls nil)
                    (spacemacs/lsp-bind-extensions-for-mode
                     'lang-mode "lang" "server" "p" 'plain "e" 'extra)
                    (mapcar (lambda (binding)
                              (should (eq (car binding) 'lang-mode))
                              (call-interactively (nth 2 binding))
                              (cons (nth 1 binding) (pop calls)))
                            (reverse lsp-test-major-keys))))
          (should (equal (press 'both)
                         '(("gp" find "$server/plain")
                           ("Gp" peek "$server/plain")
                           ("ge" find "$server/extra" (:kind 2))
                           ("Ge" peek "$server/extra" (:kind 2)))))
          (should (equal (press 'simple)
                         '(("gp" find "$server/plain")
                           ("ge" find "$server/extra" (:kind 2)))))
          (should (equal (press 'peek)
                         '(("gp" peek "$server/plain")
                           ("ge" peek "$server/extra" (:kind 2))))))))))

(ert-deftest lsp-upstream-bindings-replace-the-layer-keys ()
  (lsp-test--run-isolated
   '(progn
      (defvar dotspacemacs-leader-key "SPC")
      (defvar dotspacemacs-emacs-leader-key "M-m")
      (defvar dotspacemacs-major-mode-leader-key ",")
      (defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
      (require 'which-key)
      (require 'bind-map)
      (setq lsp-use-upstream-bindings t
            lsp-test-used '(helm))
      (require 'lsp-mode)
      (should-not lsp-test-keys)
      (with-temp-buffer
        (setq-local lsp-mode t)
        (should (eq (key-binding (kbd "M-m m w s")) 'lsp))
        (should (eq (key-binding (kbd "C-M-m g s"))
                    'helm-lsp-workspace-symbol))))))

(ert-deftest lsp-open-adds-the-peek-jump-handler ()
  (lsp-test--run-isolated
   '(progn
      (require 'lsp-mode)
      (with-temp-buffer
        (setq-local spacemacs-jump-handlers '(dumb-jump-go))
        (run-hooks 'lsp-after-open-hook)
        (run-hooks 'lsp-after-open-hook)
        ;; It comes first, and only once.
        (should (equal spacemacs-jump-handlers
                       '((lsp-ui-peek-find-definitions :async t)
                         dumb-jump-go)))))))

(ert-deftest lsp-ui-keys-are-set-when-it-loads ()
  (dolist (remap '(nil t))
    (lsp-test--run-isolated
     `(progn
        (setq lsp-remap-xref-keybindings ,remap)
        (lsp/init-lsp-ui)
        (should-not (featurep 'lsp-ui))
        (require 'lsp-ui)
        (should (equal (mapcar (lambda (key)
                                 (lookup-key lsp-ui-peek-mode-map key))
                               '("h" "j" "k" "l"))
                       '(lsp-ui-peek--select-prev-file
                         lsp-ui-peek--select-next
                         lsp-ui-peek--select-prev
                         lsp-ui-peek--select-next-file)))
        ;; `lookup-key' returns a number where nothing is remapped.
        (cl-flet ((remapped (command)
                    (let ((found (lookup-key lsp-ui-mode-map
                                             (vector 'remap command))))
                      (and (symbolp found) found))))
          (should (eq (remapped 'xref-find-definitions)
                      ,(and remap ''lsp-ui-peek-find-definitions)))
          (should (eq (remapped 'xref-find-references)
                      ,(and remap ''lsp-ui-peek-find-references))))))))

(ert-deftest lsp-ui-toggles-switch-back-and-forth ()
  (lsp-test--run-isolated
   '(dolist (toggle '((spacemacs/lsp-ui-doc-func . lsp-ui-doc-include-signature)
                      (spacemacs/lsp-ui-sideline-symb . lsp-ui-sideline-show-symbol)
                      (spacemacs/lsp-ui-sideline-ignore-duplicate
                       . lsp-ui-sideline-ignore-duplicate)))
      (dolist (before '(nil t))
        (set (cdr toggle) before)
        (call-interactively (car toggle))
        (should (eq (symbol-value (cdr toggle)) (not before)))))))

(ert-deftest lsp-settings-for-indentation-folding-and-files ()
  (lsp-test--run-isolated
   '(progn
      (lsp/init-lsp-origami)
      (require 'lsp-mode)
      (let (folding)
        (cl-letf (((symbol-function 'lsp-origami-try-enable)
                   (lambda () (setq folding t))))
          (with-temp-buffer (run-hooks 'lsp-after-open-hook)))
        (should folding))
      ;; Without an entry the server gets the default for web-mode.
      (setq-local web-mode-markup-indent-offset 7)
      (should (equal (symbol-value (alist-get 'web-mode
                                              lsp--formatting-indent-alist))
                     7))
      ;; Nothing is written next to the dotfiles of the user.
      (dolist (file (list lsp-server-install-dir lsp-session-file
                          lsp-eslint-library-choices-file
                          lsp-yaml-schema-store-local-db))
        (should (string-prefix-p spacemacs-cache-directory file))))))

(ert-deftest lsp-client-ids-of-the-buffer ()
  "Language layers ask for them before they send a server specific request."
  (lsp-test--run-isolated
   '(progn
      (require 'lsp-mode)
      (cl-letf (((symbol-function 'lsp-workspaces)
                 (lambda ()
                   (mapcar (lambda (id)
                             (make-lsp--workspace
                              :client (make-lsp--client :server-id id)))
                           '(one two)))))
        (should (equal (spacemacs//lsp-client-server-id) '(one two)))))))
