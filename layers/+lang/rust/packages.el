;;; packages.el --- Rust Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Chris Hoeppner <me@mkaito.com>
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


(defconst rust-packages
  '(
    dap-mode
    flycheck
    ggtags
    ron-mode
    rustic
    smartparens))


(defun rust/pre-init-dap-mode ()
  (when (eq rust-backend 'lsp)
    (add-to-list 'spacemacs--dap-supported-modes 'rustic-mode)
    (add-hook 'rustic-mode-local-vars-hook #'spacemacs//rust-setup-dap)
    ;; Commands to install the adapters, which are only loaded with `dap-mode'.
    (autoload 'dap-cpptools-setup "dap-cpptools" nil t)
    (autoload 'dap-gdb-lldb-setup "dap-gdb-lldb" nil t)
    (advice-add 'lsp-rust-analyzer-debug :before #'spacemacs//rust-load-dap)))

(defun rust/post-init-flycheck ()
  (spacemacs/enable-flycheck 'rustic-mode))

(defun rust/post-init-ggtags ()
  (add-hook 'rustic-mode-local-vars-hook #'spacemacs/ggtags-mode-enable))

(defun rust/init-rustic ()
  (use-package rustic
    :defer t
    :mode ("\\.rs\\'" . rustic-mode)
    :init
    (add-hook 'rustic-mode-hook #'spacemacs//rust-setup-backend)

    (spacemacs/declare-prefix-for-mode 'rustic-mode "mc" "cargo")
    (spacemacs/declare-prefix-for-mode 'rustic-mode "mt" "tests")
    (spacemacs/declare-prefix-for-mode 'rustic-mode "mg" "goto")
    (spacemacs/declare-prefix-for-mode 'rustic-mode "mh" "help")
    (spacemacs/declare-prefix-for-mode 'rustic-mode "m=" "format")
    (spacemacs/set-leader-keys-for-major-mode 'rustic-mode
      "c." 'rustic-cargo-run-rerun
      "c=" 'rustic-cargo-fmt
      "ca" 'rustic-cargo-add
      "cc" 'rustic-cargo-build
      "cC" 'rustic-cargo-clean
      "cd" 'rustic-cargo-doc
      "cs" 'rustic-doc-search
      "ce" 'rustic-cargo-bench
      "ci" 'rustic-cargo-init
      "cl" 'rustic-cargo-clippy
      "cf" 'rustic-cargo-clippy-fix
      "cn" 'rustic-cargo-new
      "co" 'rustic-cargo-outdated
      "cr" 'rustic-cargo-rm
      "cu" 'rustic-cargo-update
      "cU" 'rustic-cargo-upgrade
      "cv" 'rustic-cargo-check
      "cx" 'rustic-cargo-run
      "ta" 'rustic-cargo-test-run
      "tt" 'rustic-cargo-current-test)

    (with-eval-after-load 'flycheck
      (add-to-list 'flycheck-checkers 'rustic-clippy))

    (with-eval-after-load 'lsp-mode
      (spacemacs/set-leader-keys-for-major-mode 'rustic-mode
        "=j" 'lsp-rust-analyzer-join-lines
        "==" 'lsp-format-buffer
        "Ti" 'lsp-inlay-hints-mode
        "bD" 'lsp-rust-analyzer-status
        "bS" 'lsp-rust-switch-server
        "gp" 'lsp-rust-find-parent-module
        "gg" 'lsp-find-definition
        "hm" 'lsp-rust-analyzer-expand-macro
        "hs" 'lsp-rust-analyzer-syntax-tree
        "v" 'lsp-extend-selection

        "," 'lsp-rust-analyzer-rerun
        "."  'lsp-rust-analyzer-run))
    :config
    ;; What `rustic-load-optional-libraries' loads, except for `rustic-babel',
    ;; which needs all of Org, and `rustic-playground', which is autoloaded.
    (mapc #'require '(rustic-compile rustic-popup rustic-cargo rustic-doc
                      rustic-clippy rustic-comint rustic-rustfmt rustic-rustfix
                      rustic-lsp rustic-expand rustic-spellcheck))
    (with-eval-after-load 'org
      (require 'rustic-babel))
    (with-eval-after-load 'flycheck
      (require 'rustic-flycheck)
      ;; Runs cargo in every new buffer of a crate, for checkers that
      ;; don't support `rustic-mode'.
      (remove-hook 'flycheck-mode-hook #'rustic-flycheck-setup))
    (advice-add 'rustic-before-save-hook :around #'spacemacs//rust-format-beside-cargo)
    (advice-add 'rustic-before-save-hook :around #'spacemacs//rust-format-stop-on-quit)))

(defun rust/post-init-smartparens ()
  (with-eval-after-load 'smartparens
    ;; Don't pair lifetime specifiers
    (sp-local-pair 'rustic-mode "'" nil :actions nil)))

(defun rust/init-ron-mode ()
  (use-package ron-mode
    :mode ("\\.ron\\'" . ron-mode)
    :defer t))
