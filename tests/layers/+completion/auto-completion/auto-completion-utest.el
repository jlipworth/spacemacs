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

(defun auto-completion-test--expand (mode smartparens)
  "Return `smartparens-mode' inside and after a snippet in a MODE buffer.
SMARTPARENS non-nil means to enable it first."
  (with-temp-buffer
    (funcall mode)
    (spacemacs/load-yasnippet)
    (smartparens-mode (if smartparens 1 -1))
    (yas-expand-snippet "a ${1:b} c$0")
    (yas--post-command-handler)
    (let ((inside smartparens-mode))
      (yas-next-field)
      (yas--post-command-handler)
      (list inside smartparens-mode))))

(ert-deftest spacemacs-snippets-restore-smartparens-per-buffer ()
  (require 'hippie-exp)
  (require 'smartparens)
  (should (equal (auto-completion-test--expand 'emacs-lisp-mode t) '(nil t)))
  (should (equal (auto-completion-test--expand 'text-mode nil) '(nil nil)))
  (should (equal (auto-completion-test--expand 'emacs-lisp-mode t) '(nil t))))

(ert-deftest spacemacs-nested-snippets-restore-smartparens ()
  (require 'hippie-exp)
  (require 'smartparens)
  (with-temp-buffer
    (emacs-lisp-mode)
    (spacemacs/load-yasnippet)
    (smartparens-mode 1)
    (yas-expand-snippet "a ${1:b} c$0")
    (yas-expand-snippet "d ${1:e} f$0")
    (should-not smartparens-mode)
    (yas-next-field)
    (yas--post-command-handler)
    (should-not smartparens-mode)
    (goto-char (point-max))
    (yas--post-command-handler)
    (should smartparens-mode)))

(ert-deftest spacemacs-snippets-work-without-smartparens-loaded ()
  (with-temp-buffer
    (text-mode)
    (setq spacemacs--smartparens-enabled-initially nil)
    (let ((loaded (boundp 'smartparens-mode))
          (value (bound-and-true-p smartparens-mode)))
      (unwind-protect
          (progn
            (when loaded (makunbound 'smartparens-mode))
            (spacemacs//smartparens-disable-before-expand-snippet)
            (spacemacs//smartparens-restore-after-exit-snippet))
        (when loaded (setq smartparens-mode value))))))

(ert-deftest spacemacs-company-popup-keeps-C-k-in-insert-state ()
  (require 'company)
  (let ((binding (lookup-key evil-insert-state-map (kbd "C-k"))))
    (unwind-protect
        (progn
          ;; Killing a buffer that shows a popup starts without an end.
          (run-hook-with-args 'company-completion-started-hook nil)
          (run-hook-with-args 'company-completion-started-hook nil)
          (run-hook-with-args 'company-completion-cancelled-hook nil)
          (should (eq (lookup-key evil-insert-state-map (kbd "C-k")) binding)))
      (define-key evil-insert-state-map (kbd "C-k") binding))))

(defun auto-completion-test--sorted-backend (command &rest _)
  (pcase command
    ('prefix "a")
    ('candidates (list "ac" "ab"))
    ('sorted t)))

(ert-deftest spacemacs-snippets-keep-the-order-of-the-backend ()
  (require 'company)
  (with-temp-buffer
    (emacs-lisp-mode)
    (spacemacs/load-yasnippet)
    (yas-define-snippets 'emacs-lisp-mode '(("aa" "text" "aa")))
    (let* ((auto-completion-enable-snippets-in-popup t)
           (company-backend (spacemacs//show-snippets-in-company
                             'auto-completion-test--sorted-backend)))
      (insert "a")
      (let ((candidates (company-calculate-candidates "a" nil "")))
        (should (equal (seq-take candidates 2) '("ac" "ab")))
        (should (member "aa" (nthcdr 2 candidates))))
      ;; An existing group with snippets is left alone.
      (should (equal (spacemacs//show-snippets-in-company company-backend)
                     company-backend)))))

(ert-deftest spacemacs-text-mode-does-not-load-the-tag-backends ()
  (require 'company)
  (let (backends)
    (cl-letf (((symbol-function 'company-init-backend)
               (lambda (backend) (push backend backends))))
      (with-temp-buffer
        (text-mode)
        (should company-mode)))
    (setq backends (flatten-tree backends))
    (should (memq 'company-files backends))
    (should (memq 'company-dabbrev backends))
    ;; Users can enable this one with `company-dabbrev-code-modes'.
    (should (memq 'company-dabbrev-code backends))
    (should-not (seq-intersection backends '(company-etags company-gtags)))))

(ert-deftest spacemacs-text-mode-backends-are-set-before-company-loads ()
  ;; The emoji layer adds its backend to `text-mode' without loading Company.
  (let ((raw company-backends-text-mode-raw)
        (hook text-mode-hook))
    (unwind-protect
        (progn
          (makunbound 'company-backends-text-mode-raw)
          (cl-letf (((symbol-function 'spacemacs//auto-completion-call-when-idle)
                     #'ignore)
                    ;; Do not run `:config', as if Company were not loaded.
                    ((symbol-function 'eval-after-load) #'ignore))
            (auto-completion/init-company))
          (eval '(spacemacs|add-company-backends
                   :backends company-emoji :modes text-mode)
                t)
          (let ((backends (flatten-tree company-backends-text-mode-raw)))
            (should (memq 'company-emoji backends))
            (should-not (seq-intersection backends
                                          '(company-etags company-gtags)))))
      (setq company-backends-text-mode-raw raw
            text-mode-hook hook))))
