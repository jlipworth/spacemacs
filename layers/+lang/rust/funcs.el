;;; funcs.el --- rust Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: NJBS <DoNotTrackMeUsingThis@gmail.com>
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


(defun spacemacs//rust-setup-backend ()
  "Conditionally setup rust backend."
  (when (eq rust-backend 'lsp)
    (spacemacs//rust-setup-lsp)))

(defun spacemacs//rust-setup-dap ()
  "Conditionally setup rust DAP integration."
  ;; currently DAP is only available using LSP
  (spacemacs//rust-setup-lsp-dap))


;; lsp
(defun spacemacs//lsp-layer-not-installed-message ()
  (message (concat "`lsp' layer is not installed, "
                   "please add `lsp' layer to your dotfile.")))

(defun spacemacs//rust-setup-lsp ()
  "Setup lsp backend."
  (if (configuration-layer/layer-used-p 'lsp)
      (progn
        (lsp-deferred)
        (spacemacs/set-leader-keys-for-major-mode 'rustic-mode
          (if lsp-use-upstream-bindings "wR" "bR") 'spacemacs/lsp-rust-analyzer-reload-workspace))
    (spacemacs//lsp-layer-not-installed-message)))

(defun spacemacs//rust-setup-lsp-dap ()
  "Setup DAP integration.
The adapters load `dap-mode', so leave them until the first debug command."
  (with-eval-after-load 'dap-mode
    (require 'dap-cpptools)
    (require 'dap-lldb)
    (require 'dap-gdb-lldb)
    (dap-register-debug-template "Rust::GDB Run Configuration"
                                 (list :type "gdb"
                                       :request "launch"
                                       :name "GDB::Run"
                                       :gdbpath "rust-gdb"
                                       :target nil
                                       :dap-compilation "cargo build"
                                       :dap-compilation-dir "${workspaceFolder}"
                                       :cwd "${workspaceFolder}"))
    (dap-register-debug-template "Rust::LLDB Run Configuration"
                                 (list :type "lldb-vscode"
                                       :request "launch"
                                       :name "LLDB::Run"
                                       :program "${workspaceFolder}/target/debug/${workspaceFolderBasename}"
                                       :dap-compilation "cargo build"
                                       :dap-compilation-dir "${workspaceFolder}"
                                       :cwd "${workspaceFolder}"))))

(defun spacemacs//rust-load-dap (&rest _)
  "Load `dap-mode' and the adapters.
`lsp-rust-analyzer-debug' and the Debug lens refuse to run without them."
  (require 'dap-mode))

(defun spacemacs/lsp-rust-analyzer-reload-workspace ()
  "Reload workspaces to pick up changes in Cargo.toml."
  (interactive)
  (when (member 'rust-analyzer (spacemacs//lsp-client-server-id))
    (lsp-rust-analyzer-reload-workspace)
    (message "Reloaded workspace")))


;; rustfmt

(defun spacemacs//rust-format-beside-cargo (function)
  "Call FUNCTION, but don't ask to kill a running cargo process.
Advice for `rustic-before-save-hook'.  Only if Emacs waits for rustfmt:
otherwise the result would replace what is typed meanwhile."
  (if (or (not (eq rustic-format-on-save-method 'rustic-format-file))
          (file-remote-p (or buffer-file-name default-directory))
          (eq rustic-cargo-clippy-trigger-fix 'on-save)
          (process-live-p (get-process rustic-format-process-name)))
      (funcall function)
    (cl-letf (((symbol-function 'rustic-compilation-process-live) #'ignore))
      (funcall function))))

(defun spacemacs//rust-format-stop-on-quit (function)
  "Call FUNCTION, and stop the rustfmt process it started if the user quits.
Advice for `rustic-before-save-hook'.  Otherwise the result would replace what
is typed after quitting."
  (let ((old (get-process rustic-format-process-name))
        done)
    (unwind-protect
        (prog1 (funcall function)
          (setq done t))
      (unless done
        (when-let* ((new (get-process rustic-format-process-name)))
          (unless (eq new old)
            (set-process-sentinel new #'ignore)
            (delete-process new)))))))


;; Misc

(defvar spacemacs//rust-quick-run-tmp-file nil
  "Stores filename for the rust-quick-run function")

(defun spacemacs//rust-quick-run-generate-tmp-file-name (input-file-name)
  (concat temporary-file-directory
          (file-name-nondirectory (buffer-file-name))
          "-"
          (md5 (buffer-file-name))))

(defun spacemacs//rust-quick-run-compilation-finish-function (buffer status)
  (setq compilation-finish-functions
        (delete 'spacemacs//rust-quick-run-compilation-finish-function
                compilation-finish-functions))
  (when (string-match "finished" status)
    (newline)
    (shell-command
     (shell-quote-argument spacemacs//rust-quick-run-tmp-file) t)))

(defun spacemacs/rust-quick-run ()
  "Quickly run a Rust file using rustc.
Meant for a quick-prototype flow only - use `spacemacs/open-junk-file' to open a
junk Rust file, type in some code and quickly run it. If you want to use
third-party crates, create a new project using `cargo-process-new' and run using
`cargo-process-run'."
  (interactive)
  (setq spacemacs//rust-quick-run-tmp-file
        (spacemacs//rust-quick-run-generate-tmp-file-name(buffer-file-name)))
  (add-to-list 'compilation-finish-functions
               'spacemacs//rust-quick-run-compilation-finish-function)
  (compile
   (format "rustc -o %s %s"
           (shell-quote-argument spacemacs//rust-quick-run-tmp-file)
           (shell-quote-argument buffer-file-name))))
