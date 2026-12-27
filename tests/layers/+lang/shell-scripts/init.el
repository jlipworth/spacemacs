;; -*- lexical-binding: nil; -*-
;; `company', `flycheck' and `org' belong to other layers: without them the tests
;; could not see what this layer adds to them.
(defun dotspacemacs/layers ()
  (setq-default
   dotspacemacs-distribution 'spacemacs
   dotspacemacs-configuration-layers '(auto-completion syntax-checking org shell-scripts)))
(defun dotspacemacs/init ())
(defun dotspacemacs/user-init ())
(defun dotspacemacs/user-config ())
