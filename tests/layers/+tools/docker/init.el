;; -*- lexical-binding: nil; -*-
;; `flycheck' belongs to another layer: without it the tests could
;; not see which checkers a buffer gets.  `lsp' is for its checker and keys.
(defun dotspacemacs/layers ()
  (setq-default
   dotspacemacs-distribution 'spacemacs
   dotspacemacs-configuration-layers '(syntax-checking lsp docker)))
(defun dotspacemacs/init ())
(defun dotspacemacs/user-init ())
(defun dotspacemacs/user-config ())
