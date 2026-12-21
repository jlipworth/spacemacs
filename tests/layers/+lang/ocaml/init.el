;;; init.el --- Spacemacs configuration for the OCaml layer tests -*- lexical-binding: t; -*-

(defun dotspacemacs/layers ()
  (setq-default dotspacemacs-distribution 'spacemacs-base
                dotspacemacs-configuration-layers
                (pcase (getenv "OCAML_TEST_CLIENT")
                  ("merlin" '((auto-completion :variables
                                              auto-completion-enable-snippets-in-popup t)
                              syntax-checking spacemacs-project ocaml))
                  (_ '(ocaml)))))
(defun dotspacemacs/init ()
  (setq-default dotspacemacs-elpa-subdirectory nil
                dotspacemacs-enable-package-quickstart nil
                dotspacemacs-check-for-update nil
                dotspacemacs-enable-server nil))
(defun dotspacemacs/user-init ()
  ;; Visiting a file can trigger Merlin. Give every
  ;; test buffer a one-shot command so no daemon outlives this runtime.
  (when (and (executable-find "sh") (executable-find "ocamlmerlin"))
    (let ((wrapper (make-temp-file "ocaml-test-merlin-" nil nil
                                   "#!/bin/sh\nshift\nexec ocamlmerlin single \"$@\"\n")))
      (set-file-modes wrapper #o700)
      (setq-default merlin-command wrapper))))
(defun dotspacemacs/config ())
(defun dotspacemacs/user-config ())
