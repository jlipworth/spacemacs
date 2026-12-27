;;; packages.el --- docker Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;; Copyright (c) 2015 Alan Zimmerman & Contributors
;;
;; Author: Alan Zimmerman <alan.zimm@gmail.com>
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


(defconst docker-packages
  '(
    docker
    dockerfile-mode
    flycheck))

(defun docker/init-docker ()
  (use-package docker
    :defer t
    :init
    (spacemacs/set-leader-keys "atd" #'docker)
    (with-eval-after-load 'docker-container
      (spacemacs//docker-list-keys docker-container-mode-map))
    (with-eval-after-load 'docker-context
      (spacemacs//docker-list-keys docker-context-mode-map))
    (with-eval-after-load 'docker-image
      (spacemacs//docker-list-keys docker-image-mode-map))
    (with-eval-after-load 'docker-network
      (spacemacs//docker-list-keys docker-network-mode-map))
    (with-eval-after-load 'docker-volume
      (spacemacs//docker-list-keys docker-volume-mode-map))
    (with-eval-after-load 'docker-compose
      (spacemacs//docker-list-keys docker-compose-project-mode-map))))

(defun docker/init-dockerfile-mode ()
  (use-package dockerfile-mode
    :defer t
    :init (add-hook 'dockerfile-mode-local-vars-hook #'spacemacs//docker-dockerfile-setup-backend)
    :config
    (spacemacs/set-leader-keys-for-major-mode 'dockerfile-mode
      (if (null docker-dockerfile-backend) "b" "cb") 'dockerfile-build-buffer
      (if (null docker-dockerfile-backend) "B" "cB") 'dockerfile-build-no-cache-buffer)
    (if (package-installed-p 'docker)
        (spacemacs/set-leader-keys-for-major-mode 'dockerfile-mode
          "d" 'docker
          "i" 'docker-images
          "p" 'docker-containers))))

(defun docker/post-init-flycheck ()
  (spacemacs/enable-flycheck 'dockerfile-mode)
  ;; With LSP on, Flycheck uses only the `lsp' checker: run hadolint after it.
  (with-eval-after-load 'flycheck
    (with-eval-after-load 'lsp-diagnostics
      (lsp-diagnostics-lsp-checker-if-needed)
      (flycheck-add-next-checker 'lsp 'dockerfile-hadolint))))
