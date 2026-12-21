;;; init.el --- Spacemacs configuration for the OCaml layer tests -*- lexical-binding: t; -*-

(defun dotspacemacs/layers ()
  (setq-default dotspacemacs-distribution 'spacemacs-base
                dotspacemacs-configuration-layers
                (pcase (getenv "OCAML_TEST_CLIENT")
                  ("merlin" '((auto-completion :variables
                                              auto-completion-enable-snippets-in-popup t)
                              syntax-checking spacemacs-project ocaml))
                  ("lsp" '(auto-completion
                           (ocaml :variables
                                  ocaml-backend 'lsp
                                  ocaml-lsp-server-settings
                                  '(:inlayHints (:hintFunctionParams t)))))
                  ("eglot" '(auto-completion (ocaml :variables ocaml-backend 'eglot)))
                  (_ '(ocaml)))))
(defun dotspacemacs/init ()
  (setq-default dotspacemacs-elpa-subdirectory nil
                dotspacemacs-enable-package-quickstart nil
                dotspacemacs-check-for-update nil
                dotspacemacs-enable-server nil))
(defun dotspacemacs/user-init ()
  (pcase (getenv "OCAML_TEST_CLIENT")
    ("lsp"
     (setq lsp-auto-guess-root t
           lsp-ocaml-lsp-server-command '("ocamllsp")
           lsp-enable-file-watchers nil
           lsp-keep-workspace-alive nil
           lsp-inlay-hint-enable t
           lsp-semantic-tokens-enable t
           lsp-use-lsp-ui nil
           lsp-enable-folding nil
           dotspacemacs-excluded-packages '(lsp-origami)))
    ("eglot" (setq eglot-autoshutdown nil eglot-sync-connect 8)))
  ;; Even a file revert after promotion can trigger Merlin. Give every
  ;; test buffer a one-shot command so no daemon outlives this runtime.
  (when (and (executable-find "sh") (executable-find "ocamlmerlin"))
    (let ((wrapper (make-temp-file "ocaml-test-merlin-" nil nil
                                   "#!/bin/sh\nshift\nexec ocamlmerlin single \"$@\"\n")))
      (set-file-modes wrapper #o700)
      (setq-default merlin-command wrapper))))
(defun dotspacemacs/config ())
(defun dotspacemacs/user-config ())
