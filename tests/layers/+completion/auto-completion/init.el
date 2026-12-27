;;; init.el --- Test dotfile for the auto-completion layer -*- lexical-binding: t; -*-

(defun dotspacemacs/layers ()
  (setq-default
   dotspacemacs-distribution 'spacemacs
   dotspacemacs-configuration-layers '((auto-completion :variables
                                                        auto-completion-complete-with-key-sequence "jk")
                                       emacs-lisp)))
(defun dotspacemacs/init ())
(defun dotspacemacs/user-init ())
(defun dotspacemacs/config ())
(defun dotspacemacs/user-config ())
