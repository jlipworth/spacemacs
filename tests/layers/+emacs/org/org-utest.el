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
        (cl-letf (((symbol-function 'dnd-handle-multiple-urls)
                   (lambda (_win urls action)
                     (setq fallback-called (list action (car urls)))
                     action)))
          (with-temp-buffer
            (text-mode)
            (should (eq 'copy (spacemacs//org-download-dnd "https://example.com/a.png" 'copy)))
            (should (equal '(copy "https://example.com/a.png") fallback-called))
            (should-not (featurep 'org-download))
            (should-not (spacemacs//org-download-dnd-base64 "data:image/png;base64,AA==" 'copy))
            (should-not (featurep 'org-download)))))
      ;; In Org 9.7+, buffer-local `dnd-protocol-alist' still routes file:// to lazy dispatcher.
      (let ((dnd-called nil))
        (cl-letf (((symbol-function 'org-download-dnd)
                   (lambda (uri action) (setq dnd-called (list uri action)) 'copy)))
          (with-temp-buffer
            (org-mode)
            (should-not (featurep 'org-download))
            (should (eq 'spacemacs//org-download-dnd (cdar dnd-protocol-alist)))
            (should (eq 'copy (spacemacs//org-download-dnd "file:///tmp/a.png" 'copy)))
            (should (equal '("file:///tmp/a.png" copy) dnd-called))))))))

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
      ;; `SPC m e c' must work before anything else has loaded `ox'.
      (should (commandp 'org-confluence-export-as-confluence))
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
      (spacemacs//org-babel-execute-src-block-advice nil '("python" "1+1" nil))
      (should (featurep 'ob-python))
      (should-not (featurep 'ob-sql))
      ;; Disabled language (C . nil) must NOT load `ob-C' OR trigger fallback on `ob-sql'.
      (spacemacs//org-babel-load-language "C")
      (should-not (featurep 'ob-C))
      (should-not (featurep 'ob-sql))
      ;; `org-babel-get-src-block-info' advice loads `ob-sql' on demand before reading headers.
      (with-temp-buffer
        (insert "#+begin_src sql\nSELECT 1;\n#+end_src\n")
        (org-mode)
        (goto-char (point-min))
        (should (equal "sql" (car (org-babel-get-src-block-info 'no-eval))))
        (should (featurep 'ob-sql))))))

;; `mermaid-mode' defines its own `org-babel-execute:mermaid'.
(ert-deftest org-ob-mermaid-wins-over-mermaid-mode-executor ()
  (dolist (load-first '(mermaid-mode ob-mermaid))
    (org-test--run-isolated
     `(progn
        (defmacro spacemacs|use-package-add-hook (&rest _) nil)
        (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
        (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
        (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
        (org/init-ob-mermaid)
        (require 'org)
        (setq org-babel-load-languages '((mermaid . t)))
        (should-not (featurep 'ob-mermaid))
        (require ',load-first)
        (require 'mermaid-mode)
        (spacemacs//org-babel-load-language "mermaid")
        ;; `:scale' is only supported by `ob-mermaid'.
        (let ((ob-mermaid-cli-path "mmdc") command)
          (cl-letf (((symbol-function 'org-babel-eval)
                     (lambda (cmd _body) (setq command cmd))))
            (org-babel-execute:mermaid "graph LR" '((:file . "a.png") (:scale . 3))))
          (should (string-match-p " -s 3" command)))))))

(ert-deftest spacemacs-org-no-double-post-config-and-lazy-toc-org ()
  (org-test--run-isolated
   `(progn
      (setq use-package-inject-hooks t)
      (let ((post-config-runs 0))
        (defun evil-define-key (&rest _))
        (defun dotspacemacs//prettify-spacemacs-docs ())
        (add-hook 'use-package--org--post-config-hook
                  (lambda () (setq post-config-runs (1+ post-config-runs))))
        (load ,(expand-file-name "funcs.el" org-test--spacemacs-org-dir) nil t)
        (load ,(expand-file-name "packages.el" org-test--spacemacs-org-dir) nil t)
        (spacemacs-org/init-default-org-config)
        (spacemacs-org/init-toc-org)
        (spacemacs-org/init-space-doc)
        ;; `space-doc-mode' is autoloaded by `spacemacs-org'.
        (should (autoloadp (symbol-function 'space-doc-mode)))
        ;; Prose containing `:toc:' (not on a heading) must NOT load `toc-org'.
        (with-temp-buffer
          (insert "* Heading\nMentioning :toc: in prose does not enable toc-org.\n")
          (org-mode)
          (should-not (featurep 'toc-org))
          (should (memq 'spacemacs//toc-org-maybe-enable-on-save before-save-hook))
          ;; Adding a real :TOC: heading and running `before-save-hook' lazily loads `toc-org'.
          (goto-char (point-min))
          (insert "* Contents :TOC:\n\n")
          (run-hooks 'before-save-hook)
          (should (featurep 'toc-org))
          (should-not (memq 'spacemacs//toc-org-maybe-enable-on-save before-save-hook)))
        ;; `spacemacs-org/init-default-org-config' must not fire `use-package--org--post-config-hook'.
        (should (= post-config-runs 0))))))

(ert-deftest space-doc-mode-no-global-leaks-or-crashes ()
  (org-test--run-isolated
   `(progn
      (add-to-list 'load-path
                   ,(expand-file-name "local/space-doc" org-test--spacemacs-org-dir))
      (require 'org)
      (require 'space-doc)
      (let* ((orig-https-follow (org-link-get-parameter "https" :follow))
             (orig-emph (copy-tree org-emphasis-regexp-components))
             (spacemacs-space-doc-modificators
              '(alternative-emphasis
                alternative-tags-look
                link-protocol
                org-block-line-face-remap
                org-kbd-face-remap
                resize-inline-images))
             (buf1 (generate-new-buffer " *sd-1*"))
             (buf2 (generate-new-buffer " *sd-2*")))
        (unwind-protect
            (progn
              ;; Works without `org-kbd' face defined and with nil `buffer-file-name'.
              (with-current-buffer buf1
                (insert "#+TITLE: Test\n* Heading\nMid-line #+TITLE: stays visible.\n~SPC f f~ and *bold*\n[[https://example.com][ex]]\n")
                (org-mode)
                (space-doc-mode 1)
                (should space-doc-mode)
                ;; Cache has kbd-marker "~" (not nil) because cache updates after org-emphasis-alist.
                (should (equal "~" (spacemacs--space-doc-cache-struct-kbd-marker
                                    spacemacs--space-doc-cache)))
                ;; HTTPS protocol override is buffer-local, not global!
                (should (eq #'spacemacs//space-doc-open
                            (org-link-get-parameter "https" :follow)))
                ;; Global org-emphasis-regexp-components untouched.
                (should (equal orig-emph org-emphasis-regexp-components))
                ;; Fontify wrapper preserves jit-lock return value and does not hide mid-line #+TITLE:.
                (font-lock-set-defaults)
                (let ((res (funcall font-lock-fontify-region-function
                                    (point-min) (point-max))))
                  (should (eq 'jit-lock-bounds (car-safe res)))
                  (goto-char (point-min))
                  (should (eq 'spacemacs--space-doc-invisible-marker
                              (get-text-property (point) 'invisible)))
                  (search-forward "Mid-line ")
                  (should-not (get-text-property (point) 'invisible)))
                ;; Advice is attached via :filter-return while active.
                (should (advice-member-p #'spacemacs//space-doc-org-do-emphasis-faces-advice
                                         'org-do-emphasis-faces)))
              ;; Other org buffers keep original HTTPS handler!
              (with-current-buffer buf2
                (org-mode)
                (should (equal orig-https-follow
                               (org-link-get-parameter "https" :follow))))
              ;; Disabling `space-doc-mode' in the only buffer removes global advice & clears cache.
              (with-current-buffer buf1
                (space-doc-mode -1)
                (should-not space-doc-mode)
                (should-not spacemacs--space-doc-cache)
                (should-not (advice-member-p #'spacemacs//space-doc-org-do-emphasis-faces-advice
                                             'org-do-emphasis-faces))
                (should (equal orig-https-follow
                               (org-link-get-parameter "https" :follow)))))
          (kill-buffer buf1)
          (kill-buffer buf2))))))

(ert-deftest org-hook-hygiene-valign-appear-modern-roam-helm ()
  (org-test--run-isolated
   `(progn
      (defvar dotspacemacs-editing-style 'vim)
      (defvar org-enable-roam-protocol t)
      (defvar org-enable-modern-support t)
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      ;; `org-enable-roam-protocol' implies `org-enable-roam-support'.
      (should org-enable-roam-support)
      ;; `org/post-init-org-superstar' removes `org-superstar-mode' when `org-modern' is enabled.
      (add-hook 'org-mode-hook 'org-superstar-mode)
      (org/post-init-org-superstar)
      (should-not (memq 'org-superstar-mode org-mode-hook))
      ;; `org/post-init-helm' does not pre-bind `helm-imenu-extra-modes'.
      (org/post-init-helm)
      (should-not (boundp 'helm-imenu-extra-modes))
      ;; `spacemacs//valign-maybe-remove-advice' keeps advices while another buffer uses `valign-mode'.
      (let ((removed 0)
            (b1 (generate-new-buffer " *v1*"))
            (b2 (generate-new-buffer " *v2*")))
        (unwind-protect
            (cl-letf (((symbol-function 'valign-remove-advice)
                       (lambda () (setq removed (1+ removed)))))
              (with-current-buffer b1 (setq-local valign-mode t))
              (with-current-buffer b2 (setq-local valign-mode t))
              ;; Disabling b1 while b2 still has valign-mode must NOT strip global advices.
              (with-current-buffer b1
                (setq-local valign-mode nil)
                (spacemacs//valign-maybe-remove-advice))
              (should (= removed 0))
              ;; Disabling the last buffer removes global advices once.
              (with-current-buffer b2
                (setq-local valign-mode nil)
                (spacemacs//valign-maybe-remove-advice))
              (should (= removed 1)))
          (kill-buffer b1)
          (kill-buffer b2)))
      ;; `spacemacs//org-appear-setup-evil' adds on enable and removes + stops on disable.
      (let ((stopped 0))
        (cl-letf (((symbol-function 'org-appear-manual-stop)
                   (lambda () (setq stopped (1+ stopped)))))
          (with-temp-buffer
            (setq-local org-appear-mode t)
            (spacemacs//org-appear-setup-evil)
            (should (memq #'org-appear-manual-start evil-insert-state-entry-hook))
            (should (memq #'org-appear-manual-stop evil-insert-state-exit-hook))
            (setq-local org-appear-mode nil)
            (spacemacs//org-appear-setup-evil)
            (should-not (memq #'org-appear-manual-start evil-insert-state-entry-hook))
            (should-not (memq #'org-appear-manual-stop evil-insert-state-exit-hook))
            (should (= stopped 1))))))))

;; Together, `org-modern-table' and valign misalign separator rows.
(ert-deftest org-modern-leaves-tables-to-valign ()
  (dolist (case '((:valign t :expected nil)
                  (:valign nil :expected t)
                  ;; A value of the user wins.
                  (:valign t :user t :expected t)))
    (org-test--run-isolated
     `(progn
        (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
        (defvar org-enable-valign ,(plist-get case :valign))
        ,@(when (plist-get case :user) '((defvar org-modern-table t)))
        (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
        (org/init-org-modern)
        (require 'org)
        (should (featurep 'org-modern))
        (should (eq org-modern-table ,(plist-get case :expected)))))))

(ert-deftest org-dedup-keybindings-and-lexical-binding ()
  (org-test--run-isolated
   `(let ((global-keys nil)
          (mode-keys nil)
          (global-prefixes nil)
          (mode-prefixes nil))
      (defun spacemacs/declare-prefix (key name &rest _)
        (push (cons key name) global-prefixes))
      (defun spacemacs/declare-prefix-for-mode (_mode key name &rest _)
        (push (cons key name) mode-prefixes))
      (defun spacemacs/set-leader-keys (key fn &rest _)
        (push (cons key fn) global-keys))
      (defun spacemacs/set-leader-keys-for-major-mode (_mode key fn &rest _)
        (push (cons key fn) mode-keys))
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      (org/init-org-jira)
      (org/init-org-roam)
      (should (equal (cdr (assoc "aoJpg" global-keys)) 'org-jira-get-projects))
      (should (equal (cdr (assoc "mjpg" mode-keys)) 'org-jira-get-projects))
      (should (equal (cdr (assoc "aorf" global-keys)) 'org-roam-node-find))
      (should (equal (cdr (assoc "rf" mode-keys)) 'org-roam-node-find))
      (should (equal (cdr (assoc "aoJi" global-prefixes)) "issues"))
      (should (equal (cdr (assoc "mmji" mode-prefixes)) "issues"))
      (should (equal (cdr (assoc "aort" global-prefixes)) "org-roam-tags"))
      (should (equal (cdr (assoc "mrt" mode-prefixes)) "org-roam-tags")))))

(ert-deftest org-lazy-link-modules-and-oc-basic ()
  (org-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (require 'org)
      (spacemacs//org-setup-lazy-link-modules)
      (advice-add 'org-set-font-lock-defaults :around
                  #'spacemacs//org-defer-cite-processor-during-font-lock)
      (advice-add 'org-cite-activate :around
                  #'spacemacs//org-cite-activate-lazy)
      ;; Opening a normal Org buffer without citations loads zero heavy ol-* or oc-basic.
      (with-temp-buffer
        (insert "* Heading\nPlain text without citations.\n")
        (org-mode)
        (font-lock-ensure)
        (should-not (featurep 'ol-gnus))
        (should-not (featurep 'ol-eww))
        (should-not (featurep 'ol-docview))
        (should-not (featurep 'ol-bibtex))
        (should-not (featurep 'oc-basic))
        ;; All lazy link types are still registered in `org-link-parameters'.
        (should (assoc "gnus" org-link-parameters))
        (should (assoc "doi" org-link-parameters))
        (should (assoc "info" org-link-parameters))
        ;; Running :store in `org-mode' does not load `ol-gnus'.
        (should-not (funcall (org-link-get-parameter "gnus" :store)))
        (should-not (featurep 'ol-gnus))
        ;; Exporting a `doi:' link lazily loads ONLY `ol-doi'.
        (let ((exported (funcall (org-link-get-parameter "doi" :export)
                                 "10.1000/182" "DOI" 'html nil)))
          (should (stringp exported))
          (should (featurep 'ol-doi))
          (should-not (featurep 'ol-gnus))))
      ;; Fontifying a buffer WITH a `[cite:@key]' lazily loads `oc-basic'.
      (with-temp-buffer
        (insert "* Refs\nSee [cite:@knuth1984].\n")
        (org-mode)
        (font-lock-ensure)
        (should (featurep 'oc-basic))))))

(ert-deftest org-fast-image-preview-skip-and-rich-yank-deferral ()
  (org-test--run-isolated
   `(progn
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--org-layer-dir) nil t)
      ;; `org-rich-yank' stays unloaded at init and records kill source cheaply.
      (org/init-org-rich-yank)
      (should-not (featurep 'org-rich-yank))
      (with-temp-buffer
        (emacs-lisp-mode)
        (insert "(+ 1 2)")
        (kill-new "(+ 1 2)")
        (should-not (featurep 'org-rich-yank))
        (should (eq (current-buffer) spacemacs--org-rich-yank-last-buffer))
        ;; Loading `org-rich-yank' transfers recorded metadata and does NOT load `org-download'
        ;; when clipboard has no image.
        (require 'org-rich-yank)
        (should (eq (current-buffer) org-rich-yank--buffer))
        (should (equal "emacs-lisp" org-rich-yank--lang))
        (cl-letf (((symbol-function 'gui-backend-get-selection) (lambda (&rest _) nil)))
          (should-not (org-rich-yank--treat-as-image))
          (should-not (featurep 'org-download))))
      ;; `spacemacs//org-link-preview-region-fast-skip' skips 0-image Org buffers
      ;; even when REFRESH is non-nil (as in startup `(org-link-preview '(16))')
      ;; as long as no preview overlays exist, and passes through for `.png'.
      (require 'org)
      (let ((calls 0))
        (with-temp-buffer
          (insert "* Links\n[[https://example.com][ex]]\n")
          (org-mode)
          (spacemacs//org-link-preview-region-fast-skip
           (lambda (&rest _) (setq calls (1+ calls))) nil t)
          (should (= calls 0))
          (insert "[[file:diagram.png]]\n")
          (spacemacs//org-link-preview-region-fast-skip
           (lambda (&rest _) (setq calls (1+ calls))) nil t)
          (should (= calls 1)))))))

(ert-deftest org-summary-todo-naive-auto ()
  (org-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (require 'org)
      (setq org-log-done 'time)
      (add-hook 'org-after-todo-statistics-hook
                #'spacemacs/org-summary-todo-naive-auto)
      (cl-flet ((after (text child state)
                  (with-temp-buffer
                    (insert text)
                    (org-mode)
                    (goto-char (point-min))
                    (search-forward child)
                    (org-todo state)
                    (goto-char (point-min))
                    (search-forward "* ")
                    (list (org-get-todo-state)
                          (and (org-entry-get nil "CLOSED") t)))))
        (should (equal '("DONE" t)
                       (after "* TODO P [/]\n** TODO a\n" "TODO a" "DONE")))
        (should (equal '("TODO" nil)
                       (after "* TODO P [/]\n** TODO a\n** TODO b\n"
                              "TODO a" "DONE")))
        ;; A repeating subentry goes through DONE back to TODO.
        (should (equal '("TODO" nil)
                       (after (concat "* TODO P [/]\n** TODO a\n"
                                      "SCHEDULED: <2026-01-01 Thu +1w>\n")
                              "TODO a" "DONE")))
        ;; Files with their own keywords.
        (should (equal '("FIN" t)
                       (after "#+TODO: NEXT WAIT | FIN\n* NEXT P [/]\n** NEXT a\n"
                              "NEXT a" "FIN")))
        (should (equal '("NEXT" nil)
                       (after "#+TODO: NEXT WAIT | FIN\n* FIN P [/]\n** FIN a\n"
                              "FIN a" "WAIT")))))))

(ert-deftest org-summary-todo-naive-auto-keeps-valid-closed ()
  (org-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" org-test--org-layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" org-test--org-layer-dir) nil t)
      (require 'org)
      (setq org-log-done 'time)
      (add-hook 'org-after-todo-statistics-hook
                #'spacemacs/org-summary-todo-naive-auto)
      (cl-flet ((after (parent blocker)
                  (with-temp-buffer
                    (insert "* " parent " P [/]\n"
                            "CLOSED: [2020-01-01 Wed 10:00]\n** DONE a\n")
                    (org-mode)
                    (goto-char (point-max))
                    (forward-line -1)
                    (let ((org-blocker-hook (list blocker)))
                      (org-todo "TODO"))
                    (goto-char (point-min))
                    (list (substring-no-properties (org-get-todo-state))
                          (org-entry-get nil "CLOSED")))))
        ;; Reopening the parent is blocked.
        (should (equal '("DONE" "[2020-01-01 Wed 10:00]")
                       (after "DONE"
                              (lambda (change)
                                (/= 1 (plist-get change :position))))))
        ;; The parent was not reopened, it was open before.
        (should (equal '("TODO" "[2020-01-01 Wed 10:00]")
                       (after "TODO" #'always)))
        (should (equal '("TODO" nil) (after "DONE" #'always)))))))

(ert-deftest spacemacs-org-src-blocks-skip-loading-hooks ()
  (org-test--run-isolated
   `(progn
      (defmacro evil-define-key (&rest _))
      (load ,(expand-file-name "funcs.el" org-test--spacemacs-org-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--spacemacs-org-dir) nil t)
      (spacemacs-org/init-default-org-config)
      (require 'org)
      (setq org-src-preserve-indentation t)
      (defvar calls nil)
      (defun company-mode () (push 'company calls))
      (defun lsp () (push 'lsp calls))
      (defun spacemacs//xx-setup-backend () (push 'backend calls))
      (define-derived-mode xx-mode prog-mode "XX"
        ;; Modes may look at the text.
        (push (buffer-string) calls)
        (add-hook 'xx-mode-hook (lambda () (push 'local calls)) nil t)
        (setq font-lock-defaults '((("foo" . 'bold)))))
      (defun broken-mode () (error "No such program"))
      (add-hook 'prog-mode-hook #'company-mode)
      (add-hook 'xx-mode-hook #'lsp)
      (add-hook 'xx-mode-hook #'spacemacs//xx-setup-backend)
      ;; Any other function may affect how the block looks.
      (add-hook 'xx-mode-hook
                (lambda ()
                  (push 'user calls)
                  (setq tab-width 4)
                  (font-lock-add-keywords nil '(("bar" . 'italic)))))
      (cl-flet ((face-of (text)
                  (search-forward text)
                  (ensure-list (get-text-property (1- (point)) 'face))))
        (with-temp-buffer
          (insert "#+begin_src xx\nfoo\n\tbar\n#+end_src\n"
                  "#+begin_src xx\nfoo\n#+end_src\n"
                  "#+begin_src broken\nfoo\n#+end_src\n"
                  "#+begin_src no-such-language\nfoo\n#+end_src\n")
          (org-mode)
          (font-lock-ensure)
          (goto-char (point-min))
          (should (memq 'bold (face-of "\nfoo")))
          (should (equal "    " (get-text-property (1+ (point)) 'display)))
          (should (memq 'italic (face-of "bar")))
          (should (memq 'bold (face-of "\nfoo")))))
      (should (equal (nreverse calls) '("foo\n\tbar\n " local user)))
      ;; Visiting a file of that language is not affected.
      (setq calls nil)
      (with-temp-buffer
        (xx-mode)
        (dolist (call '(company lsp backend user))
          (should (memq call calls)))))))

(ert-deftest spacemacs-org-src-blocks-start-aliased-modes-once ()
  "Org starts the mode itself if its name is an alias."
  (org-test--run-isolated
   `(progn
      (defmacro evil-define-key (&rest _))
      (load ,(expand-file-name "funcs.el" org-test--spacemacs-org-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--spacemacs-org-dir) nil t)
      (spacemacs-org/init-default-org-config)
      (require 'org)
      (defvar calls 0)
      (define-derived-mode xx-mode prog-mode "XX")
      (defalias 'yy-mode 'xx-mode)
      (add-hook 'xx-mode-hook (lambda () (setq calls (1+ calls))))
      (with-temp-buffer
        (insert "#+begin_src yy\nfoo\n#+end_src\n")
        (org-mode)
        (font-lock-ensure))
      (should (= 1 calls)))))

(ert-deftest spacemacs-org-src-blocks-run-failing-hooks-once ()
  (org-test--run-isolated
   `(progn
      (defmacro evil-define-key (&rest _))
      (load ,(expand-file-name "funcs.el" org-test--spacemacs-org-dir) nil t)
      (load ,(expand-file-name "packages.el" org-test--spacemacs-org-dir) nil t)
      (spacemacs-org/init-default-org-config)
      (require 'org)
      (defvar calls nil)
      (defun lsp-deferred () (push 'lsp calls))
      (define-derived-mode xx-mode prog-mode "XX"
        (push 'mode calls)
        (setq font-lock-defaults '((("foo" . 'bold)))))
      (add-hook 'xx-mode-hook
                (lambda ()
                  (push 'user calls)
                  (file-name-directory buffer-file-name)))
      (add-hook 'xx-mode-hook #'lsp-deferred)
      (with-temp-buffer
        (insert "#+begin_src xx\nfoo\n#+end_src\n"
                "#+begin_src xx\nfoo\n#+end_src\n")
        (org-mode)
        (font-lock-ensure)
        (should (equal '(mode user) (reverse calls)))
        (goto-char (point-min))
        (dotimes (_ 2)
          (search-forward "\nfoo")
          (should (memq 'bold (ensure-list
                               (get-text-property (1- (point)) 'face))))))
      (with-current-buffer "*Messages*"
        (should (string-search "Error in xx-mode" (buffer-string)))))))
