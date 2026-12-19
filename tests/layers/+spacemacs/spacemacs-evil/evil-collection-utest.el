;;; evil-collection-utest.el --- Shared keymap tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs with Evil, evil-collection and Magit
;; on the load path.  The layer registers global after-load hooks.
(require 'ert)
(require 'use-package)
(setq evil-want-keybinding nil)
(require 'evil)
(require 'dired)
(evil-mode 1)

(let ((layer (expand-file-name "../../../../layers/+spacemacs/spacemacs-evil/"
                               (file-name-directory load-file-name))))
  (load (expand-file-name "funcs.el" layer))
  (load (expand-file-name "packages.el" layer)))

(setq spacemacs-evil-collection-allowed-list '(simple magit ediff))
(cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'ignore))
  (spacemacs-evil/init-evil-collection))

(ert-deftest spacemacs-evil-magit-section-keys ()
  (require 'magit)
  (with-temp-buffer
    (use-local-map magit-status-mode-map)
    (insert (propertize "f" 'keymap magit-file-section-map)
            (propertize "h" 'keymap magit-hunk-section-map))
    (evil-local-mode 1)
    (dolist (state '(normal emacs motion emacs))
      (evil-change-state state)
      (dolist (pos '(1 2))
        (goto-char pos)
        (if (eq state 'emacs)
            (progn
              (should (eq (key-binding (kbd "RET")) 'magit-diff-visit-file))
              (should (eq (key-binding (kbd "C-j")) 'magit-diff-visit-worktree-file))
              (should-not (key-binding (kbd "S-<return>")))
              (should (eq (key-binding "I") 'magit-init)))
          (should (eq (key-binding (kbd "RET")) 'magit-diff-visit-worktree-file))
          (should (eq (key-binding (kbd "S-<return>")) 'magit-diff-visit-file))
          (when (eq state 'normal)
            (should (eq (key-binding (kbd "C-j")) 'magit-section-forward))))))))

(ert-deftest spacemacs-evil-ediff-control-keys ()
  (require 'ediff)
  (with-temp-buffer
    (let ((ediff-mode-map nil)
          (ediff-split-window-function 'split-window-horizontally))
      (ediff-setup-keymap)
      (use-local-map ediff-mode-map)
      (evil-local-mode 1)
      (evil-normal-state)
      (should (eq (key-binding "j") 'ediff-next-difference))
      (should (eq (key-binding "h") 'ediff-copy-B-to-A))
      (should (eq (key-binding "zl") 'evil-collection-ediff-scroll-right))
      (evil-motion-state)
      (should (eq (key-binding "d") 'ediff-jump-to-difference))
      (evil-emacs-state)
      (should (eq (key-binding "j") 'ediff-jump-to-difference))
      (should (eq (key-binding "h") 'ediff-toggle-hilit))
      (should (eq (key-binding "z") 'ediff-suspend))
      (evil-normal-state)
      (should (eq (key-binding "k") 'ediff-previous-difference)))))

(ert-deftest spacemacs-evil-special-mode-refresh ()
  (with-temp-buffer
    (special-mode)
    (evil-local-mode 1)
    (evil-motion-state)
    (should (eq (key-binding "gr") 'revert-buffer))
    (evil-emacs-state)
    (should (eq (key-binding "g") 'revert-buffer))))
