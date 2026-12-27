;;; spacemacs-completion-utest.el --- spacemacs-completion tests -*- lexical-binding: t; -*-

;; CI: full configuration

;; Don't call `spacemacs-completion/init-default-helm-config' here: that would
;; hide it if the startup no longer does.

(require 'cl-lib)
(require 'ert)

;; Ivy is not part of the default configuration.
(defvar ivy-minibuffer-map)
(defvar ivy-switch-buffer-map)
(defvar ivy-reverse-i-search-map)
(defvar counsel-find-file-map)

(defconst completion-test--helm-loaded-at-startup (featurep 'helm))

(defun completion-test--keys (map &rest keys)
  "Return the commands of KEYS in MAP."
  (mapcar (lambda (key) (lookup-key map (kbd key))) keys))

(ert-deftest spacemacs-completion-helm-is-set-up-when-it-loads ()
  (should-not completion-test--helm-loaded-at-startup)
  (should (eq helm-display-function 'spacemacs//display-helm-window))
  (require 'helm)
  (require 'helm-files)
  (should (equal (completion-test--keys helm-map "M-SPC" "<tab>" "TAB" "C-z")
                 '(spacemacs/helm-navigation-transient-state/body
                   helm-execute-persistent-action
                   helm-execute-persistent-action
                   helm-select-action)))
  (should (eq (lookup-key helm-find-files-map (kbd "<backtab>"))
              'helm-find-files-up-one-level))
  (should (memq 'spacemacs//helm-hjkl-navigation spacemacs-editing-style-hook))
  (should (memq 'spacemacs//helm-hide-minibuffer-maybe
                helm-minibuffer-set-up-hook))
  (should (memq 'spacemacs//hide-cursor-in-helm-buffer
                helm-after-initialize-hook)))

(ert-deftest spacemacs-completion-helm-keys-follow-the-editing-style ()
  (require 'helm)
  (require 'helm-files)
  (unwind-protect
      (progn
        (run-hook-with-args 'spacemacs-editing-style-hook 'emacs)
        (should (equal (completion-test--keys helm-map "C-j" "C-k" "C-h")
                       '(helm-execute-persistent-action
                         helm-delete-minibuffer-contents nil)))
        (run-hook-with-args 'spacemacs-editing-style-hook 'vim)
        (should (equal (completion-test--keys helm-map "C-j" "C-k" "C-h")
                       '(helm-next-line helm-previous-line helm-next-source)))
        (should (equal (completion-test--keys helm-find-files-map "C-l" "C-h")
                       '(helm-execute-persistent-action
                         helm-find-files-up-one-level))))
    (run-hook-with-args 'spacemacs-editing-style-hook
                        dotspacemacs-editing-style)))

;; Ido is used without Helm, Ivy and Vertico; its packages are not needed here.
(ert-deftest spacemacs-completion-ido-is-set-up ()
  (require 'ido)
  (let (ido-minibuffer-setup-hook ido-setup-hook)
    (unwind-protect
        (progn
          (spacemacs-completion/init-ido-vertical-mode)
          (should (equal ido-minibuffer-setup-hook
                         '(spacemacs//ido-minibuffer-setup ido-vertical-mode)))
          (should (commandp 'ido-vertical-mode))
          (should (equal ido-setup-hook '(spacemacs//ido-setup)))
          (should (commandp 'spacemacs/ido-navigation-transient-state/body)))
      (advice-remove 'ido-read-internal
                     'ido-read-internal@ido-read-internal-with-minibuffer-other-window))))

(ert-deftest spacemacs-completion-helm-window-is-a-side-window ()
  (require 'helm)
  (let ((helm (get-buffer-create "*helm completion-test*"))
        (help (get-buffer-create "*Helm Help*")))
    (unwind-protect
        (save-window-excursion
          (delete-other-windows)
          (spacemacs//display-helm-window helm)
          (should (eq (window-parameter (get-buffer-window helm) 'window-side)
                      helm-position))
          (delete-window (get-buffer-window helm))
          (spacemacs//display-helm-window help)
          (should-not (window-parameter (get-buffer-window help) 'window-side)))
      (kill-buffer helm)
      (kill-buffer help))))

(ert-deftest spacemacs-completion-helm-header-hidden-for-a-single-source ()
  (require 'helm)
  (let ((helm-no-header t)
        (height (face-attribute 'helm-source-header :height)))
    (spacemacs//helm-update-header-line-faces)
    (let ((helm-sources '(one)))
      (run-hooks 'helm-before-initialize-hook))
    (should (equal (face-attribute 'helm-source-header :height) 0.1))
    (let ((helm-sources '(one two)))
      (run-hooks 'helm-before-initialize-hook))
    (should (equal (face-attribute 'helm-source-header :height) height))))

(ert-deftest spacemacs-completion-helm-mouse-cannot-leave-the-minibuffer ()
  (require 'helm)
  (let ((mouse (lambda ()
                 (lookup-key evil-motion-state-map [down-mouse-1]))))
    (let ((helm-prevent-escaping-from-minibuffer t))
      (with-temp-buffer
        (let ((helm-buffer (buffer-name)))
          (run-hooks 'helm-after-initialize-hook)))
      (should-not (funcall mouse))
      (run-hooks 'helm-cleanup-hook)
      (should (eq (funcall mouse) 'evil-mouse-drag-region)))
    (let ((helm-prevent-escaping-from-minibuffer nil))
      (spacemacs//prevent-minibuffer-escape)
      (should (eq (funcall mouse) 'evil-mouse-drag-region)))))

(ert-deftest spacemacs-completion-helm-transient-state-actions ()
  (require 'helm)
  (let (called)
    (cl-letf (((symbol-function 'helm-select-nth-action)
               (lambda (n) (push n called)))
              ((symbol-function 'helm-ag-edit)
               (lambda (&rest _) (push 'ag called)))
              ((symbol-function 'spacemacs/helm-find-files-edit)
               (lambda (&rest _) (push 'files called))))
      ;; Key 1 is the first action, key 0 the tenth.
      (spacemacs/helm-action-1)
      (spacemacs/helm-action-10)
      (dolist (helm-buffer '("*helm-ag*" "*helm find files*" "*helm M-x*"))
        (spacemacs/helm-ts-edit)))
    (should (equal (nreverse called) '(0 9 ag files)))))

(ert-deftest spacemacs-completion-ivy-keys-follow-the-editing-style ()
  (let ((ivy-minibuffer-map (make-sparse-keymap))
        (ivy-switch-buffer-map (make-sparse-keymap))
        (ivy-reverse-i-search-map (make-sparse-keymap))
        (counsel-find-file-map (make-sparse-keymap))
        (spacemacs-editing-style-hook nil)
        ;; Only what the layer leaves for Ivy, as other packages wait for it too.
        (after-load-alist nil)
        (features (remq 'ivy features)))
    (spacemacs-completion/init-default-ivy-config)
    (should-not (lookup-key ivy-minibuffer-map (kbd "C-j")))
    (provide 'ivy)
    (dolist (map (list ivy-minibuffer-map ivy-switch-buffer-map
                       ivy-reverse-i-search-map))
      (should (equal (completion-test--keys map "C-j" "C-k")
                     '(ivy-next-line ivy-previous-line))))
    (should (equal (completion-test--keys ivy-minibuffer-map "C-l" "<escape>")
                   '(ivy-alt-done minibuffer-keyboard-quit)))
    (should (eq (lookup-key counsel-find-file-map (kbd "C-h"))
                'counsel-up-directory))
    (run-hook-with-args 'spacemacs-editing-style-hook 'emacs)
    (should (equal (completion-test--keys ivy-minibuffer-map
                                          "C-j" "C-k" "C-h" "C-l")
                   '(ivy-alt-done ivy-kill-line nil nil)))))
