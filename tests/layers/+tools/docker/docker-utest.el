;;; docker-utest.el --- Unit tests for the docker layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with evil, docker, flycheck, lsp-mode and
;; their dependencies on `load-path'.  No Docker command is run.
(require 'cl-lib)
(require 'ert)
(require 'use-package nil t)

(dolist (file '("funcs.el" "packages.el"))
  (load (expand-file-name (concat "../../../../layers/+tools/docker/" file)
                          (file-name-directory (or load-file-name buffer-file-name)))
        nil t))

(ert-deftest docker-list-commands-win-over-evil-motions ()
  "The keys of a Docker list run its commands; `l' and `N' stay motions."
  (skip-unless (and (require 'evil nil t) (locate-library "docker")))
  (cl-letf (((symbol-function 'spacemacs/set-leader-keys) #'ignore))
    (docker/init-docker))
  (require 'docker)
  (dolist (type '(container context image network volume compose-project))
    (let ((map (symbol-value (intern (format "docker-%s-mode-map" type)))))
      (should (eq (lookup-key (evil-get-auxiliary-keymap map 'motion) "?")
                  (intern (format "docker-%s-help" type))))))
  (let ((keys (evil-get-auxiliary-keymap docker-container-mode-map 'motion)))
    (should (eq (lookup-key keys "L") 'docker-container-logs))
    (should-not (lookup-key keys "l"))
    (should-not (lookup-key keys "N"))))

(ert-deftest docker-hadolint-runs-after-lsp ()
  "Flycheck runs hadolint after the `lsp' checker."
  (skip-unless (and (require 'flycheck nil t) (locate-library "lsp-diagnostics")))
  (cl-letf (((symbol-function 'spacemacs/enable-flycheck) #'ignore))
    (docker/post-init-flycheck))
  (require 'lsp-diagnostics)
  (should (memq 'dockerfile-hadolint (flycheck-checker-get 'lsp 'next-checkers))))
