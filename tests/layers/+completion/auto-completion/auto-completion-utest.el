;;; auto-completion-utest.el --- Auto-completion layer tests -*- lexical-binding: t; -*-

;; Run after initializing the auto-completion layer in an isolated Emacs.

(require 'ert)
(require 'shell)

(ert-deftest spacemacs-yasnippet-stays-off-in-shells-only ()
  (let ((shell (generate-new-buffer "yas-test-shell"))
        (text (generate-new-buffer "yas-test-text")))
    (unwind-protect
        (progn
          (with-current-buffer shell (shell-mode))
          (with-temp-buffer (spacemacs/load-yasnippet))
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
