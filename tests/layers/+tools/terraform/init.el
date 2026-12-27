;; -*- lexical-binding: nil; -*-
;; `company' and `flycheck' belong to other layers: without them the tests could
;; not see which backends and checkers a buffer gets.
(defun dotspacemacs/layers ()
  (setq-default
   dotspacemacs-distribution 'spacemacs
   dotspacemacs-configuration-layers '(auto-completion syntax-checking terraform)))
(defun dotspacemacs/init ())
(defun dotspacemacs/user-init ())
(defun dotspacemacs/user-config ())
