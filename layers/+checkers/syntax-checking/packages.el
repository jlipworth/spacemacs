;;; packages.el --- Syntax Checking Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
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

;;; Commentary:

;;; Code:


(defconst syntax-checking-packages
  '(
    flycheck
    popwin))

(defun syntax-checking/init-flycheck ()
  (use-package flycheck
    :defer t
    :commands (flycheck-buffer
               flycheck-clear
               flycheck-copy-errors-as-kill
               flycheck-describe-checker
               flycheck-disable-checker
               flycheck-explain-error-at-point
               flycheck-get-error-list-window
               flycheck-list-errors
               flycheck-select-checker
               flycheck-set-checker-executable
               flycheck-verify-setup)
    :spacediminish (" ⓢ" " s")
    :init
    (spacemacs|add-transient-hook prog-mode-hook
      (lambda () (when syntax-checking-enable-by-default
                   (global-flycheck-mode 1)))
      lazy-load-flycheck)
    (setq flycheck-standard-error-navigation syntax-checking-use-standard-error-navigation
          flycheck-global-modes nil)
    ;; key bindings
    (spacemacs/set-leader-keys
      "eb" #'flycheck-buffer
      "ec" #'flycheck-clear
      "ed" #'flycheck-disable-checker
      "eh" #'flycheck-describe-checker
      "el" #'spacemacs/toggle-flycheck-error-list
      "eL" #'spacemacs/goto-flycheck-error-list
      "es" #'flycheck-select-checker
      "eS" #'flycheck-set-checker-executable
      "ev" #'flycheck-verify-setup
      "ey" #'flycheck-copy-errors-as-kill
      "ex" #'flycheck-explain-error-at-point)
    (spacemacs|add-toggle syntax-checking
      :mode flycheck-mode
      :documentation "Enable error and syntax checking."
      :evil-leader "ts")
    :config
    (when syntax-checking-enable-tooltips
      ;; `global-flycheck-annotate-mode' skips the modes that are not in
      ;; `flycheck-global-modes', where LSP or a layer enables Flycheck.
      (add-hook 'flycheck-mode-hook #'spacemacs//flycheck-annotate)
      (add-hook 'lsp-ui-sideline-mode-hook
                #'spacemacs//flycheck-annotate-yield-to-lsp-ui))
    (advice-add 'flycheck-perform-deferred-syntax-check
                :before-until #'spacemacs//flycheck-let-lsp-start-first)
    ;; Custom fringe/margin indicator
    (pcase-let ((`(,bitmap . ,margin-str) syntax-checking-indication-symbol))
      (when (booleanp syntax-checking-use-original-bitmaps)
        (warn "`syntax-checking-use-original-bitmaps' is deprecated. Use `syntax-checking-indication-symbol' instead.")
        (setq bitmap (unless syntax-checking-use-original-bitmaps
                       'syntax-checking--fringe-indicator)))
      (flycheck-redefine-standard-error-levels margin-str bitmap))

    (evilified-state-evilify-map flycheck-error-list-mode-map
      :mode flycheck-error-list-mode
      :bindings
      "j" #'flycheck-error-list-next-error
      "k" #'flycheck-error-list-previous-error
      "J" #'next-line
      "K" #'previous-line)))

(defun syntax-checking/pre-init-popwin ()
  (spacemacs|use-package-add-hook popwin
    :post-config
    (push syntax-checking--buffer-config
          popwin:special-display-config)))
