;;; markdown-utest.el --- Unit tests for the Markdown layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with ELPA packages on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst markdown-test--repo-root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defconst markdown-test--layer-dir
  (expand-file-name "layers/+lang/markdown/" markdown-test--repo-root))

(defun markdown-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "markdown-utest-" nil ".el"))
        (state (make-temp-file "markdown-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (defvar load-hints nil)
                (setq load-path (cons ,(expand-file-name "core" markdown-test--repo-root)
                                      ',load-path)
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      package-user-dir ,(expand-file-name "elpa" state)
                      package-gnupghome-dir ,(expand-file-name "gnupg" state)
                      native-comp-jit-compilation nil)
                (when (fboundp 'startup-redirect-eln-cache)
                  (startup-redirect-eln-cache ,(expand-file-name "eln-cache" state)))
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                (setq use-package-expand-minimally t)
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

(ert-deftest markdown-leader-bindings-deferred-until-markdown-mode-loads ()
  (markdown-test--run-isolated
   `(progn
      (require 'bind-map)
      (require 'which-key)
      (require 'evil)
      (defvar dotspacemacs-leader-key "SPC")
      (defvar dotspacemacs-emacs-leader-key "M-m")
      (defvar dotspacemacs-major-mode-leader-key ",")
      (defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) nil)
      (load ,(expand-file-name "core/core-keybindings.el" markdown-test--repo-root) nil t)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "layers/+lang/bibtex/packages.el"
                               markdown-test--repo-root)
            nil t)
      (markdown/init-markdown-mode)
      (markdown/init-gh-md)
      (markdown/init-markdown-toc)
      (markdown/init-vmd-mode)
      (bibtex/post-init-markdown-mode)
      ;; Nothing should eagerly create `spacemacs-markdown-mode-map' at startup.
      (should-not (boundp 'spacemacs-markdown-mode-map))
      (should-not (boundp 'spacemacs-gfm-mode-map))
      (should-not (featurep 'markdown-mode))
      (should-not (featurep 'gh-md))
      (should-not (featurep 'markdown-toc))
      ;; User binding registered before `markdown-mode' loads must survive,
      ;; including a non-prefix command on a shorter prefix ("c") and full
      ;; `markdown/init-markdown-mode' `:config'.
      (spacemacs/set-leader-keys-for-major-mode 'markdown-mode
        "c" 'my-custom-c-cmd
        "it" 'my-custom-toc
        "ic" 'my-custom-cite)
      (require 'markdown-mode)
      (should (eq (lookup-key spacemacs-markdown-mode-map (kbd "c"))
                  'my-custom-c-cmd))
      (should (eq (lookup-key spacemacs-markdown-mode-map (kbd "it"))
                  'my-custom-toc))
      (should (eq (lookup-key spacemacs-markdown-mode-map (kbd "ic"))
                  'my-custom-cite))
      (should (eq (lookup-key spacemacs-markdown-mode-map (kbd "p"))
                  'markdown-toc-follow-link-at-point))
      (should (eq (lookup-key spacemacs-markdown-mode-map (kbd "f"))
                  'markdown-follow-thing-at-point))
      (should-not (featurep 'gh-md))
      (should-not (featurep 'markdown-toc)))))

(ert-deftest markdown-company-init-avoids-eval-and-double-gfm-hook ()
  (markdown-test--run-isolated
   `(progn
      (defvar auto-completion-enable-snippets-in-popup nil)
      (defvar spacemacs-default-company-backends '(company-capf company-files))
      (defun spacemacs/mplist-get-values (plist prop)
        (let ((res nil) (cur (memq prop plist)))
          (when cur
            (setq cur (cdr cur))
            (while (and cur (not (keywordp (car cur))))
              (push (pop cur) res)))
          (nreverse res)))
      (defun spacemacs/mplist-get-value (plist prop)
        (car (spacemacs/mplist-get-values plist prop)))
      (defmacro spacemacs|add-toggle (&rest _) nil)
      (load ,(expand-file-name "layers/+completion/auto-completion/funcs.el"
                               markdown-test--repo-root)
            nil t)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (markdown/post-init-company)
      (markdown/post-init-company-emoji)
      (should (memq 'company-capf company-backends-markdown-mode-raw))
      (should (memq 'company-emoji company-backends-markdown-mode-raw))
      ;; `gfm-mode' inherits `markdown-mode-hook', so `company-mode' must run once.
      (let ((company-calls 0))
        (cl-letf (((symbol-function 'company-mode)
                   (lambda (&rest _) (cl-incf company-calls))))
          (require 'markdown-mode)
          (with-temp-buffer
            (gfm-mode)
            (should (= company-calls 1))))))))

(ert-deftest markdown-valign-guarded-on-gui-and-tables ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (markdown/post-init-valign)
      (require 'markdown-mode)
      (let ((valign-calls 0))
        (cl-letf (((symbol-function 'valign-mode)
                   (lambda (&optional arg)
                     (cl-incf valign-calls)
                     (setq-local valign-mode (if (and arg (< arg 0)) nil t)))))
          ;; Non-GUI: never activates even with a table.
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _) nil)))
            (with-temp-buffer
              (insert "| a | b |\n|---|---|\n| 1 | 2 |\n")
              (markdown-mode)
              (should (= valign-calls 0))
              (should-not (memq #'spacemacs//markdown-maybe-enable-valign after-save-hook))))
          ;; GUI without tables: defers activation until table appears & saved/aligned.
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _) t)))
            (with-temp-buffer
              (insert "# Plain heading\n\nJust prose.\n")
              (markdown-mode)
              (should (= valign-calls 0))
              (should (memq #'spacemacs//markdown-maybe-enable-valign after-save-hook))
              ;; Insert a table and run save hook -> enables once and removes hook.
              (goto-char (point-max))
              (insert "\n| a | b |\n|---|---|\n")
              (run-hooks 'after-save-hook)
              (should (= valign-calls 1))
              (should (bound-and-true-p valign-mode))
              (should-not (memq #'spacemacs//markdown-maybe-enable-valign after-save-hook))
              ;; Manual disable is respected on subsequent table commands.
              (valign-mode -1)
              (spacemacs//markdown-maybe-enable-valign)
              (should (= valign-calls 2))
              (should-not valign-mode)))
          ;; GUI with table present on open: activates immediately.
          (setq valign-calls 0)
          (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _) t)))
            (with-temp-buffer
              (insert "| a | b |\n|---|---|\n| 1 | 2 |\n")
              (markdown-mode)
              (should (= valign-calls 1))
              (should (bound-and-true-p valign-mode)))))))))

(ert-deftest markdown-native-code-fontify-suppresses-mode-hooks-and-keeps-faces ()
  (markdown-test--run-isolated
   `(progn
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defun spacemacs/inherit-leader-keys-from-parent-mode (&rest _))
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) nil)
      (defun evil-define-key (&rest _))
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (let ((sample "# T\n\n```python\ndef foo(x):\n    return x + 1\n```\n\n```elisp\n(defun bar () 42)\n```\n\n```sh\n#!/bin/bash\necho hi\n```\n")
            faces-plain faces-advised
            (hook-count 0))
        (require 'markdown-mode)
        (setq markdown-fontify-code-blocks-natively t)
        (with-temp-buffer
          (insert sample)
          (markdown-mode)
          (font-lock-ensure)
          (setq faces-plain
                (cl-loop for p from (point-min) to (1- (point-max))
                         collect (get-text-property p 'face))))
        (dolist (b (buffer-list))
          (when (string-prefix-p " *markdown-code-fontification:" (buffer-name b))
            (kill-buffer b)))
        (markdown/init-markdown-mode)
        (add-hook 'prog-mode-hook (lambda () (cl-incf hook-count)))
        (with-temp-buffer
          (insert sample)
          (markdown-mode)
          (font-lock-ensure)
          (setq faces-advised
                (cl-loop for p from (point-min) to (1- (point-max))
                         collect (get-text-property p 'face))))
        (should (= hook-count 0))
        (should (equal faces-plain faces-advised))
        ;; Normal buffers still run `prog-mode-hook'.
        (with-temp-buffer
          (emacs-lisp-mode)
          (should (= hook-count 1)))))))

(ert-deftest markdown-edit-indirect-guards-nil-major-mode-leader ()
  (markdown-test--run-isolated
   `(progn
      (require 'bind-map)
      (require 'which-key)
      (require 'evil)
      (defvar dotspacemacs-leader-key "SPC")
      (defvar dotspacemacs-emacs-leader-key "M-m")
      (defvar dotspacemacs-major-mode-leader-key nil)
      (defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
      (load ,(expand-file-name "core/core-keybindings.el" markdown-test--repo-root) nil t)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (markdown/init-edit-indirect)
      (should-not (featurep 'edit-indirect))
      (require 'edit-indirect)
      (should (eq (lookup-key spacemacs-edit-indirect--overlay-map (kbd "c"))
                  'edit-indirect-commit))
      (should (eq (lookup-key spacemacs-edit-indirect--overlay-map (kbd "a"))
                  'edit-indirect-abort))
      (should (eq (lookup-key spacemacs-edit-indirect--overlay-map (kbd "k"))
                  'edit-indirect-abort))))
  ;; Explicit abort keys must retain precedence when leader collides with "a" or "k".
  (markdown-test--run-isolated
   `(progn
      (require 'bind-map)
      (require 'which-key)
      (require 'evil)
      (defvar dotspacemacs-leader-key "SPC")
      (defvar dotspacemacs-emacs-leader-key "M-m")
      (defvar dotspacemacs-major-mode-leader-key "a")
      (defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
      (load ,(expand-file-name "core/core-keybindings.el" markdown-test--repo-root) nil t)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (markdown/init-edit-indirect)
      (require 'edit-indirect)
      (should (eq (lookup-key spacemacs-edit-indirect--overlay-map (kbd "a"))
                  'edit-indirect-abort))
      (should (eq (lookup-key spacemacs-edit-indirect--overlay-map (kbd "c"))
                  'edit-indirect-commit)))))

(ert-deftest markdown-fontify-code-blocks-natively-respects-user-config ()
  (markdown-test--run-isolated
   `(progn
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defun spacemacs/inherit-leader-keys-from-parent-mode (&rest _))
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) nil)
      (defun evil-define-key (&rest _))
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      ;; User sets nil before layer init (e.g. via `:variables' or `user-init').
      (setq markdown-fontify-code-blocks-natively nil)
      (markdown/init-markdown-mode)
      (require 'markdown-mode)
      (should-not markdown-fontify-code-blocks-natively)))
  (markdown-test--run-isolated
   `(progn
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defun spacemacs/inherit-leader-keys-from-parent-mode (&rest _))
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) nil)
      (defun evil-define-key (&rest _))
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      ;; Default when unset is t, and user-config setting nil after init sticks.
      (markdown/init-markdown-mode)
      (should (eq markdown-fontify-code-blocks-natively t))
      (setq markdown-fontify-code-blocks-natively nil)
      (require 'markdown-mode)
      (should-not markdown-fontify-code-blocks-natively))))

(ert-deftest markdown-insert-keybinding-handles-ret-and-keys ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (with-temp-buffer
        (spacemacs/insert-keybinding-markdown "\r")
        (should (equal (buffer-string) "~~"))
        (should (= (point) 2)))
      (with-temp-buffer
        (spacemacs/insert-keybinding-markdown (kbd "C-c C-c"))
        (should (equal (buffer-string) "~C-c C-c~"))))))

(ert-deftest markdown-hjkl-promotion-demotion-binds-and-unbinds ()
  (markdown-test--run-isolated
   `(progn
      (require 'evil)
      (require 'markdown-mode)
      (defun spacemacs//support-hjkl-navigation-p (&optional style)
        (memq style '(vim hybrid)))
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (spacemacs//markdown-hjkl-promotion-demotion 'vim)
      (let ((nmap (evil-get-auxiliary-keymap markdown-mode-map 'normal)))
        (should (eq (lookup-key nmap (kbd "M-h")) 'markdown-promote))
        (should (eq (lookup-key nmap (kbd "M-l")) 'markdown-demote)))
      ;; Custom user binding on M-h must survive Vim -> Emacs -> Vim.
      (evil-define-key 'normal markdown-mode-map (kbd "M-h") 'my-custom-mh)
      (spacemacs//markdown-hjkl-promotion-demotion 'emacs)
      (let ((nmap (evil-get-auxiliary-keymap markdown-mode-map 'normal)))
        (should (eq (lookup-key nmap (kbd "M-h")) 'my-custom-mh))
        (should-not (lookup-key nmap (kbd "M-l"))))
      (spacemacs//markdown-hjkl-promotion-demotion 'vim)
      (let ((nmap (evil-get-auxiliary-keymap markdown-mode-map 'normal)))
        (should (eq (lookup-key nmap (kbd "M-h")) 'my-custom-mh))
        (should (eq (lookup-key nmap (kbd "M-l")) 'markdown-demote))))))

(ert-deftest markdown-cross-layer-chrome-translate-and-auto-layer-fixes ()
  (markdown-test--run-isolated
   `(progn
      ;; 1. chrome/init-gmail-message-mode must not reference removed
      ;;    `spacemacs/set-markdown-keybindings'.
      (load ,(expand-file-name "layers/+tools/chrome/packages.el"
                               markdown-test--repo-root)
            nil t)
      (defun configuration-layer/layer-used-p (_) t)
      (chrome/init-gmail-message-mode)
      (provide 'gmail-message-mode)
      ;; 2. translate//set-translate-mode-paragraph-functions supports derived
      ;;    `gfm-mode' and sets buffer-local variables.
      (require 'markdown-mode)
      (defvar translate-forward-paragraph-function 'default-fwd)
      (defvar translate-backward-paragraph-function 'default-bwd)
      (load ,(expand-file-name "layers/+tools/translate/funcs.el"
                               markdown-test--repo-root)
            nil t)
      (with-temp-buffer
        (gfm-mode)
        (translate//set-translate-mode-paragraph-functions)
        (should (eq translate-forward-paragraph-function 'markdown-forward-paragraph))
        (should (eq translate-backward-paragraph-function 'markdown-backward-paragraph))
        (should (local-variable-p 'translate-forward-paragraph-function)))
      (should (eq (default-value 'translate-forward-paragraph-function) 'default-fwd))
      ;; 3. auto-layer.el markdown regex is anchored at end of filename.
      (let ((md-regex nil))
        (defun configuration-layer/lazy-install (layer &rest props)
          (when (eq layer 'markdown)
            (setq md-regex (car (plist-get props :extensions)))))
        (load ,(expand-file-name "layers/auto-layer.el" markdown-test--repo-root)
              nil t)
        (should md-regex)
        (should (string-match-p md-regex "README.md"))
        (should (string-match-p md-regex "doc.markdown"))
        (should (string-match-p md-regex "notes.mkd"))
        (should (string-match-p md-regex "paper.mdk"))
        (should (string-match-p md-regex "page.mdx"))
        (should-not (string-match-p md-regex "notes.mkd.bak"))
        (should-not (string-match-p md-regex "foo.md.txt"))))))

(ert-deftest markdown-leader-keymap-inheritance-and-mode-alist ()
  (markdown-test--run-isolated
   `(progn
      (require 'bind-map)
      (require 'which-key)
      (require 'evil)
      (defvar dotspacemacs-leader-key "SPC")
      (defvar dotspacemacs-emacs-leader-key "M-m")
      (defvar dotspacemacs-major-mode-leader-key ",")
      (defvar dotspacemacs-major-mode-emacs-leader-key "C-M-m")
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) t)
      (load ,(expand-file-name "core/core-keybindings.el" markdown-test--repo-root) nil t)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "layers/+lang/bibtex/packages.el"
                               markdown-test--repo-root)
            nil t)
      ;; Simulate chrome adding gmail-message-client-mode before markdown-mode loads.
      (add-to-list 'markdown--key-bindings-modes 'gmail-message-client-mode)
      (let ((auto-mode-alist nil))
        (markdown/init-markdown-mode)
        ;; Keep `.mdk' and `.mdx' (markdown-mode 2.7 lacked `.mdx' autoload).
        (should (equal (sort (mapcar #'car auto-mode-alist) #'string<)
                       '("\\.[Rq]md\\'" "\\.mdk\\'" "\\.mdx\\'"))))
      (markdown/init-gh-md)
      (markdown/init-markdown-toc)
      (bibtex/post-init-markdown-mode)
      (require 'markdown-mode)
      ;; Late user binding on `markdown-mode' must propagate automatically.
      (spacemacs/set-leader-keys-for-major-mode 'markdown-mode
        "cg" 'grip-mode)
      (dolist (mode '(markdown-mode gfm-mode markdown-view-mode
                                    gfm-view-mode gmail-message-client-mode))
        (let ((map (symbol-value (intern (format "spacemacs-%s-map" mode)))))
          (should (eq (lookup-key map (kbd "f")) 'markdown-follow-thing-at-point))
          (should (eq (lookup-key map (kbd "cr")) 'gh-md-render-buffer))
          (should (eq (lookup-key map (kbd "it")) 'markdown-toc-generate-toc))
          (should (eq (lookup-key map (kbd "ic")) 'org-ref-insert-link))
          (should (eq (lookup-key map (kbd "cg")) 'grip-mode))
          (should (assoc "c" (which-key--get-keymap-bindings map))))))))

(ert-deftest markdown-layer-files-enable-lexical-binding ()
  (dolist (file '("config.el" "funcs.el" "packages.el"))
    (with-temp-buffer
      (insert-file-contents (expand-file-name file markdown-test--layer-dir))
      (goto-char (point-min))
      (should (re-search-forward "lexical-binding:[ \t]+t" (line-end-position) t)))))

(ert-deftest markdown-has-table-p-avoids-false-positives ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      ;; Non-table markdown constructs must not trigger `valign'.
      (dolist (text '("+ bullet item\n+ second item\n"
                      "  + nested bullet\n"
                      "```diff\n+added line\n-removed line\n```\n"
                      "```diff\n--- a/file\n+++ b/file\n```\n"
                      "```c\n++counter;\n```\n"
                      "```sh\ncmd \\\n  | grep foo\n```\n"
                      "```elixir\nx\n|> f()\n```\n"
                      "```js\na\n|| b\n```\n"))
        (with-temp-buffer
          (insert text)
          (should-not (spacemacs//markdown-has-table-p))))
      ;; Non-markdown buffers must never activate valign via the helper.
      (let ((valign-calls 0))
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _) t))
                  ((symbol-function 'valign-mode) (lambda (&rest _) (cl-incf valign-calls))))
          (with-temp-buffer
            (text-mode)
            (insert "| a | b |\n|---|---|\n")
            (spacemacs//markdown-maybe-enable-valign)
            (should (= valign-calls 0)))))
      ;; Real pipe and table.el tables must trigger `valign'.
      (dolist (text '("| a | b |\n|---|---|\n| 1 | 2 |\n"
                      "  | a | b |\n  |---|---|\n"
                      "| | |\n|---|---|\n"
                      "+---+---+\n| a | b |\n+---+---+\n"
                      "┌───┬───┐\n│ a │ b │\n└───┴───┘\n"))
        (with-temp-buffer
          (insert text)
          (should (spacemacs//markdown-has-table-p)))))))

(ert-deftest markdown-quiet-code-fontify-silences-messages-and-runs-after-hook ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (require 'markdown-mode)
      (require 'cc-mode)
      (setq markdown-fontify-code-blocks-natively t
            c-noise-macro-names '("MY_EXPORT"))
      (let ((sample "# T\n\n```c\nMY_EXPORT int foo(void) { return 0; }\n```\n\n```sh\n#!/bin/bash\necho hi\n```\n")
            faces-plain faces-advised
            (hook-count 0))
        (with-temp-buffer
          (insert sample)
          (markdown-mode)
          (font-lock-ensure)
          (setq faces-plain
                (cl-loop for p from (point-min) to (1- (point-max))
                         collect (get-text-property p 'face))))
        (dolist (b (buffer-list))
          (when (string-prefix-p " *markdown-code-fontification:" (buffer-name b))
            (kill-buffer b)))
        (advice-add 'markdown-fontify-code-block-natively
                    :around #'spacemacs//markdown-fontify-code-block-quiet)
        (add-hook 'prog-mode-hook (lambda () (cl-incf hook-count)))
        (with-current-buffer "*Messages*"
          (let ((inhibit-read-only t)) (erase-buffer)))
        (with-temp-buffer
          (insert sample)
          (markdown-mode)
          (font-lock-ensure)
          (setq faces-advised
                (cl-loop for p from (point-min) to (1- (point-max))
                         collect (get-text-property p 'face))))
        (should (= hook-count 0))
        (should (equal faces-plain faces-advised))
        (should (equal "" (with-current-buffer "*Messages*" (buffer-string))))))))

(ert-deftest markdown-header-nav-and-view-mode-quit-bindings ()
  (markdown-test--run-isolated
   `(progn
      (require 'evil)
      (require 'markdown-mode)
      (defvar dotspacemacs-editing-style 'vim)
      (defvar spacemacs-editing-style-hook nil)
      (defun spacemacs/declare-prefix-for-mode (&rest _))
      (defun spacemacs/set-leader-keys-for-major-mode (&rest _))
      (defun spacemacs/inherit-leader-keys-from-parent-mode (&rest _))
      (defun spacemacs//support-hjkl-navigation-p (&optional _s) nil)
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (markdown/init-markdown-mode)
      (let ((md-nmap (evil-get-auxiliary-keymap markdown-mode-map 'normal))
            (view-nmap (evil-get-auxiliary-keymap markdown-view-mode-map 'normal)))
        (should (eq (lookup-key md-nmap "gj") 'markdown-forward-same-level))
        (should (eq (lookup-key md-nmap "gk") 'markdown-backward-same-level))
        (should (eq (lookup-key md-nmap "gh") 'markdown-up-heading))
        (should (eq (lookup-key md-nmap "gl") 'markdown-next-visible-heading))
        (should (eq (lookup-key view-nmap "q") 'kill-current-buffer))))))

(provide 'markdown-utest)
;;; markdown-utest.el ends here

(defun markdown-test--run-mermaid (form)
  "Run FORM in isolation with `markdown-mermaid-inline' and a fake mmdc.
The fake appends a line to `log' per run, fails on sources containing
\"BAD\", and otherwise copies its input to the output file."
  (markdown-test--run-isolated
   `(progn
      (add-to-list 'load-path
                   ,(expand-file-name "local/markdown-mermaid-inline"
                                      markdown-test--layer-dir))
      (require 'markdown-mermaid-inline)
      (let* ((script (expand-file-name "mmdc" user-emacs-directory))
             (log (expand-file-name "log" user-emacs-directory)))
        (with-temp-file script
          (insert "#!/bin/sh\n"
                  "while [ $# -gt 0 ]; do [ \"$1\" = -o ] && out=$2; shift; done\n"
                  "src=$(cat)\n"
                  "echo run >> '" log "'\n"
                  "case \"$src\" in *BAD*) echo 'Error: Parse error on line 1' >&2; exit 1;; esac\n"
                  "printf '%s' \"$src\" > \"$out\"\n"))
        (set-file-modes script #o755)
        (setq markdown-mermaid-inline-executable script
              markdown-mermaid-inline-cache-directory
              (expand-file-name "mermaid/" user-emacs-directory))
        (cl-flet ((runs () (if (file-exists-p log)
                               (with-temp-buffer
                                 (insert-file-contents log)
                                 (count-lines (point-min) (point-max)))
                             0))
                  (settle () (let ((deadline (+ (float-time) 10)))
                               (while (and (markdown-mermaid-inline--busy-p)
                                           (< (float-time) deadline))
                                 (accept-process-output nil 0.02))))
                  (shown () (mapcar (lambda (ov) (and (overlay-get ov 'display) t))
                                    (sort (copy-sequence markdown-mermaid-inline--overlays)
                                          (lambda (a b) (< (overlay-start a)
                                                           (overlay-start b))))))
                  (move (pos) (goto-char pos) (run-hooks 'post-command-hook)))
          (cl-letf (((symbol-function 'display-images-p) #'always)
                    ((symbol-function 'create-image)
                     (lambda (file &rest _) (list 'image :file file))))
            (with-temp-buffer
              (set-window-buffer nil (current-buffer))
              ,form)))))))

(ert-deftest markdown-mermaid-inline-finds-only-real-mermaid-blocks ()
  (markdown-test--run-mermaid
   '(progn
      (insert "```mermaid\ngraph LR\n```\n"
              "````markdown\n```mermaid\nnested\n```\n````\n"
              "```python\nx = 1\n```\n"
              "- item\n  ~~~ mermaid\n  mindmap\n    root\n  ~~~\n"
              "```mermaidish\nno\n```\n"
              "```mermaid\nunclosed\n")
      (should (equal (mapcar #'caddr (markdown-mermaid-inline--blocks))
                     '("graph LR\n" "mindmap\n  root\n"))))))

(ert-deftest markdown-mermaid-inline-reveals-source-at-point ()
  (markdown-test--run-mermaid
   '(let ((text "intro\n\n```mermaid\ngraph LR\n```\n\nend\n"))
      (insert text)
      (goto-char (point-min))
      (markdown-mermaid-inline-mode 1)
      ;; Source stays visible until the asynchronous render finishes.
      (should (equal (shown) '(nil)))
      (settle)
      (should (equal (shown) '(t)))
      (search-forward "graph")
      (move (point))
      (should (equal (shown) '(nil)))
      ;; Leaving unchanged source shows the image without another run.
      (move (point-max))
      (should (equal (shown) '(t)))
      (should (= (runs) 1))
      ;; Leaving edited source renders the new version.
      (search-backward "LR")
      (move (point))
      (insert "TD %% ")
      (move (point-max))
      (settle)
      (should (equal (shown) '(t)))
      (should (= (runs) 2))
      ;; Disabling leaves no overlays, hooks or text changes behind.
      (markdown-mermaid-inline-mode -1)
      (should-not markdown-mermaid-inline--overlays)
      (should-not (overlays-in (point-min) (point-max)))
      (should-not (memq 'markdown-mermaid-inline--post-command post-command-hook))
      (should (equal (buffer-string)
                     (replace-regexp-in-string "LR" "TD %% LR" text)))
      ;; Re-enabling is served from the cache.
      (markdown-mermaid-inline-mode 1)
      (should (equal (shown) '(t)))
      (should (= (runs) 2)))))

(ert-deftest markdown-mermaid-inline-keeps-source-on-error ()
  (markdown-test--run-mermaid
   '(progn
      (insert "\n```mermaid\nBAD\n```\n\n```mermaid\ngraph LR\n```\n\n```mermaid\ngraph LR\n```\n")
      (goto-char (point-min))
      (markdown-mermaid-inline-mode 1)
      (settle)
      (should (equal (shown) '(nil t t)))
      (should (string-match-p
               "Parse error"
               (mapconcat (lambda (ov) (or (overlay-get ov 'after-string) ""))
                          markdown-mermaid-inline--overlays "")))
      ;; Identical diagrams share one run; failures are not retried in a loop.
      (markdown-mermaid-inline--refresh)
      (settle)
      (should (= (runs) 2)))))

;; Starting mmdc dominates the cost, so guard when and in which order it runs.
(ert-deftest markdown-mermaid-inline-renders-displayed-buffers-first-on-screen ()
  (markdown-test--run-mermaid
   '(let ((main (current-buffer))
          (hidden (generate-new-buffer "hidden.md")))
      ;; A buffer that is not displayed does not start any process.
      (with-current-buffer hidden
        (insert "\n```mermaid\nhidden\n```\n")
        (goto-char (point-min))
        (markdown-mermaid-inline-mode 1)
        (should-not (markdown-mermaid-inline--busy-p)))
      ;; Showing it does.
      (set-window-buffer nil hidden)
      (markdown-mermaid-inline--window-changed (selected-window))
      (settle)
      (with-current-buffer hidden (should (equal (shown) '(t))))
      (should (= (runs) 1))
      ;; Popups that only change the window height must not refresh anything.
      (with-current-buffer hidden
        (markdown-mermaid-inline--window-changed (selected-window))
        (should-not markdown-mermaid-inline--timer))
      ;; The diagram on screen is rendered before earlier ones.
      (set-window-buffer nil main)
      (dotimes (i 5)
        (insert (format "```mermaid\ndiagram %d\n```\n%s" i (make-string 100 ?\n))))
      (search-backward "diagram 3")
      (forward-line -3)
      (set-window-start nil (point))
      (set-window-point nil (point))
      (let ((markdown-mermaid-inline-max-processes 1)
            started)
        (cl-letf (((symbol-function 'markdown-mermaid-inline--start)
                   (lambda (key source _theme)
                     (push (cons key t) markdown-mermaid-inline--running)
                     (setq started source))))
          (markdown-mermaid-inline-mode 1)
          (should (equal started "diagram 3\n"))
          (should (= (length markdown-mermaid-inline--queue) 4)))))))

(ert-deftest markdown-mermaid-inline-prunes-old-cached-images-once ()
  (markdown-test--run-mermaid
   '(let* ((dir markdown-mermaid-inline-cache-directory)
           (old (expand-file-name (concat (make-string 40 ?a) ".png") dir))
           (partial (expand-file-name (concat (make-string 40 ?b) ".partial.png") dir))
           (recent (expand-file-name (concat (make-string 40 ?c) ".png") dir))
           (foreign (expand-file-name "holiday.png" dir))
           (age (time-subtract nil (days-to-time 31))))
      (make-directory dir t)
      (dolist (file (list old partial recent foreign))
        (write-region "" nil file nil 'quiet))
      (dolist (file (list old partial foreign))
        (set-file-times file age))
      (markdown-mermaid-inline-mode 1)
      (should-not (file-exists-p old))
      (should-not (file-exists-p partial))
      (should (file-exists-p recent))
      ;; Never delete files this package did not create.
      (should (file-exists-p foreign))
      ;; Once per session, so that displayed images are never deleted.
      (set-file-times recent age)
      (markdown-mermaid-inline-mode -1)
      (markdown-mermaid-inline-mode 1)
      (should (file-exists-p recent)))))

(ert-deftest markdown-mermaid-inline-follows-theme-even-when-hidden ()
  (markdown-test--run-mermaid
   '(let ((theme "default") (main (current-buffer)))
      (cl-letf (((symbol-function 'markdown-mermaid-inline--theme)
                 (lambda () theme)))
        (insert "```mermaid\none\n```\n\n```mermaid\ntwo\n```\n")
        ;; Point is in the first block, so its source is revealed.
        (set-window-point nil (point-min))
        (goto-char (point-min))
        (markdown-mermaid-inline-mode 1)
        (settle)
        (should (equal (shown) '(nil t)))
        (let ((before (overlay-get (car markdown-mermaid-inline--overlays) 'display)))
          (set-window-buffer nil (get-buffer-create "other"))
          (setq theme "dark")
          (markdown-mermaid-inline--refresh)
          (should-not (markdown-mermaid-inline--busy-p))
          (set-window-buffer nil main)
          (markdown-mermaid-inline--window-changed (selected-window))
          (settle)
          (should (equal (shown) '(nil t)))
          (should-not (equal before (overlay-get (car markdown-mermaid-inline--overlays)
                                                 'display))))))))

(ert-deftest markdown-mermaid-inline-is-opt-in-and-deferred ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (defvar spacemacs-cache-directory user-emacs-directory)
      (add-to-list 'load-path
                   ,(expand-file-name "local/markdown-mermaid-inline"
                                      markdown-test--layer-dir))
      (defvar markdown-mode-hook nil)
      (markdown/init-markdown-mermaid-inline)
      (should-not markdown-mode-hook)
      (should (autoloadp (symbol-function 'markdown-mermaid-inline-mode)))
      (setq markdown-enable-inline-mermaid t)
      (markdown/init-markdown-mermaid-inline)
      (should (memq 'spacemacs//markdown-maybe-enable-inline-mermaid
                    markdown-mode-hook))
      ;; A terminal or a missing mmdc must not break opening Markdown files.
      (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
        (spacemacs//markdown-maybe-enable-inline-mermaid))
      (cl-letf (((symbol-function 'display-graphic-p) #'always)
                ((symbol-function 'executable-find) #'ignore))
        (with-temp-buffer
          (insert "```mermaid\ngraph LR\n```\n")
          (spacemacs//markdown-maybe-enable-inline-mermaid)
          (should-not (bound-and-true-p markdown-mermaid-inline-mode)))))))

(ert-deftest markdown-hidden-heading-markup-keeps-point-on-the-line ()
  (markdown-test--run-isolated
   `(progn
      (require 'evil)
      (require 'markdown-mode)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (evil-mode 1)
      (switch-to-buffer "headings")
      (insert "# One\n\ntext\n## Two\ntext\n")
      (setq-default markdown-hide-markup t)
      (markdown-mode)
      (when (fboundp 'spacemacs//markdown-setup-hidden-markup)
        (spacemacs//markdown-setup-hidden-markup))
      (font-lock-ensure)
      (dolist (case '((4 "$0" "^## Two") (5 "k" "^## Two")
                      (4 "Ix" "^## xTwo") (4 "0lv0d" "^## o$")))
        (evil-force-normal-state)
        (goto-char (point-min))
        (forward-line (1- (car case)))
        (let ((text (buffer-string)))
          (execute-kbd-macro (nth 1 case))
          (evil-force-normal-state)
          (ert-info ((format "%S: %S" case (buffer-string)))
            (should (= (line-number-at-pos) 4))
            (should (string-match-p (nth 2 case) (buffer-string))))
          (erase-buffer)
          (insert text)
          (font-lock-ensure)))
      ;; Commands such as `markdown-toc-generate-toc' insert here.
      (execute-kbd-macro "gg")
      (should (bobp))
      ;; Never type into the hidden underline of a Setext heading.
      (erase-buffer)
      (insert "text\n\nTitle\n=====\ntext\n")
      (font-lock-ensure)
      (goto-char (point-min))
      (forward-line 2)
      (execute-kbd-macro "jIx")
      (evil-force-normal-state)
      (should (string-match-p "^=====$" (buffer-string))))))
