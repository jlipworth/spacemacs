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

(ert-deftest markdown-leader-bindings-deferred-until-markdown-mode-loads ()
  (markdown-test--run-isolated
   `(progn
      (let ((bindings nil))
        (defun spacemacs/set-leader-keys-for-major-mode (mode &rest pairs)
          (push (cons mode pairs) bindings))
        (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
        (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
        (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
        (load ,(expand-file-name "layers/+lang/bibtex/packages.el"
                                 markdown-test--repo-root)
              nil t)
        (markdown/init-gh-md)
        (markdown/init-markdown-toc)
        (markdown/init-vmd-mode)
        (bibtex/post-init-markdown-mode)
        ;; Nothing should call `spacemacs/set-leader-keys-for-major-mode' at startup.
        (should-not bindings)
        (should-not (featurep 'markdown-mode))
        (should-not (featurep 'gh-md))
        (should-not (featurep 'markdown-toc))
        ;; Once `markdown-mode' loads, all deferred bindings register without
        ;; eagerly loading gh-md or markdown-toc.
        (require 'markdown-mode)
        (should bindings)
        (should-not (featurep 'gh-md))
        (should-not (featurep 'markdown-toc))))))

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

(provide 'markdown-utest)
;;; markdown-utest.el ends here
