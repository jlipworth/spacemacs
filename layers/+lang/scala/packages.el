;;; packages.el --- Scala Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.


(defconst scala-packages
  '(
    lsp-mode
    lsp-metals
    dap-mode
    flycheck
    flyspell
    ggtags
    sbt-mode
    scala-mode
    (scala-ts-mode :toggle (memq 'scala-ts-mode scala--modes))))

(defun scala/post-init-flycheck ()
  (dolist (mode scala--modes)
    (spacemacs/enable-flycheck mode)))

(defun scala/post-init-flyspell ()
  (dolist (mode scala--modes)
    (spell-checking/add-flyspell-hook (intern (format "%s-hook" mode)))))

(defun scala/init-sbt-mode ()
  (use-package sbt-mode
    :defer t
    :config
    ;; WORKAROUND: https://github.com/hvesalai/emacs-sbt-mode/issues/31
    ;; allows for using SPACE in the minibuffer
    (substitute-key-definition
     'minibuffer-complete-word
     'self-insert-command
     minibuffer-local-completion-map)
    ;; sbt-supershell kills sbt-mode:  https://github.com/hvesalai/emacs-sbt-mode/issues/152
    (setq sbt:program-options '("-Dsbt.supershell=false"))
    :init
    (when (eq scala-sbt-window-position 'bottom)
      (setq sbt:display-buffer-action
            (list #'spacemacs//scala-display-sbt-at-bottom)))
    (dolist (mode scala--modes)
      (spacemacs/declare-prefix-for-mode mode "mb" "sbt")
      (spacemacs/declare-prefix-for-mode mode "mg" "goto")
      (spacemacs/set-leader-keys-for-major-mode mode
        "b." 'sbt-hydra
        "bb" 'sbt-command
        "bc" #'spacemacs/scala-sbt-compile
        "bt" #'spacemacs/scala-sbt-test
        "bI" #'spacemacs/scala-sbt-compile-it
        "bT" #'spacemacs/scala-sbt-compile-test
        "b=" #'spacemacs/scala-sbt-scalafmt-all))))

(defun scala/init-scala-mode ()
  (use-package scala-mode
    :defer t
    :init
    ;; A previously installed scala-ts-mode registers its own file patterns.
    (when (and scala-enable-tree-sitter
               (boundp 'major-mode-remap-alist)
               (not (memq 'scala-ts-mode scala--modes)))
      (add-to-list 'major-mode-remap-alist '(scala-ts-mode . scala-mode)))
    (dolist (ext '(".cfe" ".cfs" ".si" ".gen" ".lock"))
      (add-to-list 'completion-ignored-extensions ext))
    :config
    ;; Automatically insert asterisk in a comment when enabled
    (defun scala/newline-and-indent-with-asterisk ()
      (interactive)
      (newline-and-indent)
      (when scala-auto-insert-asterisk-in-comments
        (scala-indent:insert-asterisk-on-multiline-comment)))

    (evil-define-key 'insert scala-mode-map
      (kbd "RET") 'scala/newline-and-indent-with-asterisk)

    (evil-define-key 'normal scala-mode-map "J" 'spacemacs/scala-join-line)

    ;; Compatibility with `aggressive-indent'
    (setq scala-indent:align-forms t
          scala-indent:align-parameters t
          scala-indent:default-run-on-strategy
          scala-indent:operator-strategy)))

(defun scala/init-scala-ts-mode ()
  (use-package scala-ts-mode
    :defer t
    :init
    (add-to-list 'major-mode-remap-alist '(scala-mode . scala-ts-mode))))

(defun scala/pre-init-dap-mode ()
  (when (spacemacs//scala-backend-metals-p)
    (dolist (mode scala--modes)
      (add-to-list 'spacemacs--dap-supported-modes mode)))
  (spacemacs//scala-setup-dap))

(defun scala/post-init-lsp-mode ()
  (when (spacemacs//scala-backend-metals-p)
    (spacemacs//scala-setup-metals)))

(defun scala/init-lsp-metals ()
  (use-package lsp-metals
    :defer t
    :init
    (spacemacs//scala-setup-treeview)))

(defun scala/post-init-ggtags ()
  (when scala-enable-gtags
    (dolist (mode scala--modes)
      (add-hook (intern (format "%s-local-vars-hook" mode))
                #'spacemacs/ggtags-mode-enable))))
