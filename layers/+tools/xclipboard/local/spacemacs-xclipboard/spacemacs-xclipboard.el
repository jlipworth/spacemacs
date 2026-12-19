;;; spacemacs-xclipboard.el --- Add support for xclipboard in the terminal  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Authors: Charles Weill <weill@google.com>
;;          Google LLC.
;;; Commentary:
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

;;
;;; Code:

(defun spacemacs/xclipboard-get-display ()
  (let ((display (when (getenv "TMUX")
                   (let ((out (shell-command-to-string "tmux show-environment DISPLAY")))
                     (when (string-match "^DISPLAY=\\(.+\\)" out)
                       (match-string 1 out))))))
    (if (and display (not (string-empty-p display)))
        display
      (or (let ((env-display (getenv "DISPLAY")))
            (and env-display (not (string-empty-p env-display)) env-display))
          ":0"))))

(defun spacemacs//xclipboard-get-copy-command ()
  (or xclipboard-copy-command
      (cond
       ((executable-find "pbcopy")
        (if (executable-find "reattach-to-user-namespace")
            "reattach-to-user-namespace pbcopy"
          "pbcopy"))
       ((executable-find "clip.exe") "clip.exe")
       ((executable-find "xsel") "xsel -ib")
       ((executable-find "putclip") "putclip")
       (t ""))))

(defun spacemacs//xclipboard-get-paste-command ()
  (or xclipboard-paste-command
      (cond
       ((executable-find "pbpaste")
        (if (executable-find "reattach-to-user-namespace")
            "reattach-to-user-namespace pbpaste"
          "pbpaste"))
       ((executable-find "paste.exe") "paste.exe")
       ((executable-find "xsel") "xsel -ob")
       ((executable-find "getclip") "getclip")
       (t ""))))

(defun spacemacs/xclipboard-copy ()
  "Copies selection to x-clipboard."
  (interactive)
  (if (display-graphic-p)
      (progn
        (message "Copied region to x-clipboard!")
        (call-interactively 'clipboard-kill-ring-save))
    (if (region-active-p)
        (let ((display (spacemacs/xclipboard-get-display)))
          (shell-command-on-region
           (region-beginning) (region-end)
           (format "DISPLAY=%s %s"
                   display
                   (spacemacs//xclipboard-get-copy-command)))
          (message "Copied region to clipboard \"%s\"!" display)
          (deactivate-mark))
      (message "No region active; can't copy to clipboard!"))))

(defun spacemacs/xclipboard-paste ()
  "Pastes from x-clipboard."
  (interactive)
  (if (display-graphic-p)
      (progn
        (clipboard-yank)
        (message "graphics active"))
    (let ((display (spacemacs/xclipboard-get-display)))
      (insert (shell-command-to-string
               (format "DISPLAY=%s %s"
                       display
                       (spacemacs//xclipboard-get-paste-command))))
      (message "Pasted from clipboard \"%s\"!" display))))

(provide 'spacemacs-xclipboard)
