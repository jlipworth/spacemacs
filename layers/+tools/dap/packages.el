;;; packages.el --- DAP mode functions File for Spacemacs  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Ivan Yonchovski (yyoncho@gmail.com)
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


(defconst dap-packages
  '(dap-mode))

(defun dap/init-dap-mode ()
  (use-package dap-mode
    :defer t
    :commands (dap-breakpoint-add
               dap-breakpoint-condition
               dap-breakpoint-delete
               dap-breakpoint-delete-all
               dap-breakpoint-hit-condition
               dap-breakpoint-log-message
               dap-breakpoint-toggle
               dap-continue
               dap-debug
               dap-debug-edit-template
               dap-debug-last
               dap-debug-recent
               dap-delete-all-sessions
               dap-disconnect
               dap-eval
               dap-eval-region
               dap-eval-thing-at-point
               dap-go-to-output-buffer
               dap-mode-mouse-set-clear-breakpoint
               dap-next
               dap-restart-frame
               dap-step-in
               dap-step-out
               dap-switch-session
               dap-switch-stack-frame
               dap-switch-thread)
    :init
    (autoload 'dap-ui-breakpoints "dap-ui" nil t)
    (autoload 'dap-ui-expressions-add "dap-ui" nil t)
    (add-hook 'lsp-after-open-hook #'spacemacs//dap-load-for-saved-breakpoints)

    ;; mouse support
    (spacemacs|add-toggle dap-mouse
      :status dap-tooltip-mode
      :on (progn (dap-tooltip-mode)
                 (tooltip-mode))
      :off (progn (dap-tooltip-mode -1)
                  (tooltip-mode -1))
      :documentation "Enable mouse support in DAP mode.")

    (spacemacs|add-toggle dap-ui-controls
      :status dap-ui-controls-mode
      :on (dap-ui-controls-mode)
      :off (dap-ui-controls-mode -1)
      :documentation "Enable dap-ui-controls-mode")

    ;; key bindings
    (let ((bindings (list
                     ;; transient state
                     "d."  #'dap-hydra
                     ;; repl
                     "d'"  #'dap-ui-repl
                     ;; abandon
                     "da"  #'dap-disconnect
                     "dA"  #'dap-delete-all-sessions
                     ;; breakpoints
                     "dbb" #'dap-breakpoint-toggle
                     "dbc" #'dap-breakpoint-condition
                     "dbl" #'dap-breakpoint-log-message
                     "dbh" #'dap-breakpoint-hit-condition
                     "dba" #'dap-breakpoint-add
                     "dbd" #'dap-breakpoint-delete
                     "dbD" #'dap-breakpoint-delete-all
                     ;; debuging/running
                     "ddd" #'dap-debug
                     "dde" #'dap-debug-edit-template
                     "ddl" #'dap-debug-last
                     "ddr" #'dap-debug-recent
                     ;; eval
                     "dee" #'dap-eval
                     "der" #'dap-eval-region
                     "det" #'dap-eval-thing-at-point
                     "dea" #'dap-ui-expressions-add
                     ;; stepping
                     "dc"  #'dap-continue
                     "di"  #'dap-step-in
                     "do"  #'dap-step-out
                     "dr"  #'dap-restart-frame
                     "ds"  #'dap-next
                     ;; switching
                     "dSs" #'dap-switch-session
                     "dSt" #'dap-switch-thread
                     "dSf" #'dap-switch-stack-frame
                     ;; toggles
                     "dTm" 'spacemacs/toggle-dap-mouse
                     ;; windows
                     "dwo" #'dap-go-to-output-buffer
                     "dwl" #'dap-ui-locals
                     "dws" #'dap-ui-sessions
                     "dwb" #'dap-ui-breakpoints))
          (prefixes '("d"  "debug"
                      "db" "breakpoints"
                      "dd" "debugging"
                      "de" "eval"
                      "dS" "switch"
                      "dT" "toggles"
                      "dw" "debug windows")))

      ;; Set global prefixes
      (apply #'spacemacs/declare-prefix prefixes)

      ;; Set global key bindings
      (apply #'spacemacs/set-leader-keys bindings)

      ;; Defer major-mode bindings until `lsp-mode' loads so they run after
      ;; language layers register their own debug keys (e.g. elixir/php `db'),
      ;; without eagerly loading `dap-mode' or `dap-ui'.
      (with-eval-after-load 'lsp-mode
        ;; `dap-mode-map' has these too, but only once `dap-mode' is loaded.
        (dolist (area '(left-fringe left-margin))
          (define-key lsp-mode-map (vector area 'mouse-1)
                      #'dap-mode-mouse-set-clear-breakpoint))

        (dolist (mode spacemacs--dap-supported-modes)

          ;; avoid clash with other debug key bindings
          (spacemacs/set-leader-keys-for-major-mode mode "db" nil)
          (spacemacs/set-leader-keys-for-major-mode mode "dd" nil)

          ;; Set prefixes
          (cl-do* ((x prefixes (cddr x))
                   (y (cdr x) (cdr x)))
              ((or (null x) (null y)))
            (spacemacs/declare-prefix-for-mode mode
              (concat "m" (car x)) (car y)))

          ;; Set bindings
          (apply #'spacemacs/set-leader-keys-for-major-mode mode bindings))))
    :config
    (when (fboundp 'evil-evilified-state)
      (dolist (hook '(dap-ui-sessions-mode-hook
                      dap-ui-breakpoints-mode-hook
                      dap-ui-breakpoints-ui-list-mode-hook))
        (add-hook hook #'evil-evilified-state)))
    ;; Enabling `dap-mode' again, on a dotfile reload, would replace the current
    ;; breakpoints with the saved ones.
    (unless dap-mode
      (dap-mode 1))
    (dap-ui-mode 1)
    (dap-ui-many-windows-mode 1)
    (spacemacs//dap-setup-open-buffers)
    (when dap-enable-mouse-support
      (dolist (hook '(dap-session-created-hook
                      dap-session-changed-hook
                      dap-terminated-hook))
        (add-hook hook #'spacemacs//dap-update-mouse-support)))
    (when dap-enable-ui-controls
      (spacemacs/toggle-dap-ui-controls-on))))
