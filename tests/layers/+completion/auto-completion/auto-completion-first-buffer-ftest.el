;;; auto-completion-first-buffer-ftest.el --- Snippets in the first buffer -*- lexical-binding: t; -*-

;; A file of its own with a single test, as YASnippet loads only once.

(require 'ert)
(require 'shell)

(ert-deftest spacemacs-first-code-buffer-enables-snippets-except-in-shells ()
  (let ((shell (generate-new-buffer "yas-test-shell"))
        (text (generate-new-buffer "yas-test-text")))
    (unwind-protect
        (progn
          (with-current-buffer shell (shell-mode))
          (should-not (featurep 'yasnippet))
          (with-temp-buffer
            (emacs-lisp-mode)
            (should (bound-and-true-p yas-minor-mode))
            (insert "kbd")
            (should (eq (lookup-key global-map (kbd "M-/")) 'hippie-expand))
            (let ((inhibit-message t)) (hippie-expand nil))
            (should (string-prefix-p "(kbd " (buffer-string))))
          (with-current-buffer shell (should-not yas-minor-mode))
          (with-current-buffer text
            (text-mode)
            (should yas-minor-mode))
          ;; A shell opened after `yas-global-mode' was enabled.
          (with-current-buffer shell
            (shell-mode)
            (should-not yas-minor-mode)))
      (kill-buffer shell)
      (kill-buffer text))))
