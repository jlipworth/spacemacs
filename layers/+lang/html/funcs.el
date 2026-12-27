;;; funcs.el --- HTML Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defun spacemacs/emmet-expand ()
  (interactive)
  (unless (if (bound-and-true-p yas-minor-mode)
              (call-interactively 'emmet-expand-yas)
            (call-interactively 'emmet-expand-line))
    (indent-for-tab-command)))

(defun spacemacs/impatient-mode ()
  (interactive)
  (if (bound-and-true-p impatient-mode)
      (impatient-mode -1)
    (unless (process-status "httpd")
      (httpd-start))
    (impatient-mode)
    (when (string-match-p "\\.html\\'" (buffer-name))
      (imp-visit-buffer))))

;; Emacs does not know that a string can contain another one in #{...} (SCSS)
;; or @{...} (Less).  It is wrong about everything after such a string.
(defun spacemacs//css-parsed-p (end)
  "Return non-nil if Emacs parses the strings before END correctly."
  (save-excursion
    (goto-char (point-min))
    (let ((ok t))
      (while (and ok (re-search-forward "[#@]{" end t))
        (when-let* ((quote (nth 3 (save-excursion (syntax-ppss (1- (point)))))))
          ;; Accept only what cannot end the string or hide the "}".
          (setq ok (and (looking-at
                         (pcase quote
                           (?\" "\\(?:[^\"'{}\\\n]\\|'[^\"'{}\\\n]*'\\)*}")
                           (?\' "\\(?:[^\"'{}\\\n]\\|\"[^\"'{}\\\n]*\"\\)*}")
                           ;; an URL without quotes, which also ends with ")"
                           (_ "[^\"'){}\\\n]*}")))
                        ;; comments
                        (not (string-match-p "/[*/]" (match-string 0)))))))
      ok)))

;; The "{" of #{...} and @{...} does not open a block.
(defun spacemacs//css-block-open-p (pos)
  "Return non-nil if a block opens at POS, which is not in a string or comment."
  (and (eq (char-after pos) ?{)
       (not (memq (char-before pos) '(?# ?@)))))

(defun spacemacs//css-block-bounds ()
  "Return the positions of the braces of the CSS block at point.
That is the block whose selector is at point, if its \"{\" is on the same line,
or else the innermost block around point."
  (save-excursion
    (when (and (eolp) (eq (char-before) ?}))
      (backward-char))
    (let* ((parents (nth 9 (syntax-ppss)))
           (open (save-excursion
                   (catch 'found
                     (while (re-search-forward "[{};]" (line-end-position) t)
                       (let* ((pos (1- (point)))
                              (state (save-excursion (syntax-ppss pos))))
                         ;; Skip strings, comments and escapes.
                         (unless (or (nth 8 state) (nth 5 state))
                           (cond ((spacemacs//css-block-open-p pos)
                                  (throw 'found pos))
                                 ((eq (char-after pos) ?{))
                                 ((or (null (nth 1 state))
                                      (spacemacs//css-block-open-p (nth 1 state)))
                                  (throw 'found nil)))))))))
           (open (or open
                     (cl-find-if #'spacemacs//css-block-open-p parents
                                 :from-end t)))
           (close (and open (ignore-errors (1- (scan-sexps open 1))))))
      (cond ((not open)
             (user-error "No CSS block here"))
            ((not (eq (and close (char-after close)) ?}))
             (user-error "The braces of this CSS block do not match"))
            ((not (spacemacs//css-parsed-p close))
             (user-error "Cannot tell where the strings before the end of this CSS block end"))
            ;; The space or newline belongs to the escape.
            ((progn (goto-char open)
                    (re-search-forward
                     "\\\\\\(?:[ \t\n]\\|[[:xdigit:]]\\{1,6\\}[ \t]*\n\\)"
                     close t))
             (user-error "This CSS block has escaped spaces or newlines")))
      (cons open close))))

(defun spacemacs/css-expand-statement ()
  "Expand the CSS block at point to one line for each declaration."
  (interactive)
  (save-excursion
    (pcase-let* ((`(,open . ,close) (spacemacs//css-block-bounds))
                 (end (copy-marker close t)))
      (cl-flet ((break-line ()
                  (unless (looking-at-p "[ \t]*\\(?:$\\|/[/*]\\)")
                    (delete-horizontal-space)
                    (newline))))
        (goto-char (1+ open))
        (break-line)
        (while (search-forward ";" end t)
          (let ((state (save-excursion (syntax-ppss (1- (point))))))
            ;; Skip strings, comments, URLs, escapes and nested blocks.
            (when (and (not (nth 8 state))
                       (not (nth 5 state))
                       (eq (nth 1 state) open))
              (break-line))))
        (goto-char end)
        (skip-chars-backward " \t")
        (unless (bolp)
          (break-line))
        ;; lsp would format this part of the file with the server.
        (let (indent-region-function)
          (goto-char open)
          (forward-line)
          (indent-region (point) (1+ end))))
      (set-marker end nil))))

(defun spacemacs/css-contract-statement ()
  "Contract the CSS block at point to one line.
Newlines in or right after a comment to the end of the line are kept."
  (interactive)
  (pcase-let ((`(,open . ,close) (spacemacs//css-block-bounds)))
    (goto-char close)
    (while (search-backward "\n" open t)
      (unless (save-excursion (nth 8 (syntax-ppss)))
        (delete-region (progn (skip-chars-backward " \t") (point))
                       (progn (skip-chars-forward " \t\n") (point)))
        (unless (or (looking-back "\\(?:^\\|[^\\]\\){\\|\n" (- (point) 2))
                    (eq (char-after) ?}))
          (insert " ")
          (backward-char))))
    (goto-char open)
    (beginning-of-line)))

(defun spacemacs//setup-lsp-for-web-mode-buffers ()
  "Start lsp-mode and configure for buffer."
  (if (configuration-layer/layer-used-p 'lsp)
      (lsp-deferred)
    (message "`lsp' layer is not installed, please add `lsp' layer to your dotfile.")))

(defun spacemacs//setup-lsp-for-html-buffer ()
  "Turn on lsp if the buffer visits a file with the extension html."
  (when (and buffer-file-name
             (string= (file-name-extension buffer-file-name) "html"))
    (spacemacs//setup-lsp-for-web-mode-buffers)))

(defun spacemacs//web-setup-transient-state ()
  (defvar spacemacs--web-ts-full-hint-toggle nil
    "Toggle the state of the web transient state documentation.")

  (defvar spacemacs--web-ts-full-hint nil
    "Display full web transient state documentation.")

  (defvar spacemacs--web-ts-minified-hint nil
    "Display minified web transient state documentation.")

  (defun spacemacs//web-ts-toggle-hint ()
    "Toggle the full hint docstring for the web transient state."
    (interactive)
    (setq spacemacs--web-ts-full-hint-toggle
          (not spacemacs--web-ts-full-hint-toggle)))

  (defun spacemacs//web-ts-hint ()
    "Return a condensed/full hint for the web transient state"
    (concat
     " "
     (if spacemacs--web-ts-full-hint-toggle
         spacemacs--web-ts-full-hint
       (concat "[" (propertize "?" 'face 'hydra-face-red) "] help"
               spacemacs--web-ts-minified-hint))))

  (spacemacs|transient-state-format-hint web
    spacemacs--web-ts-minified-hint "\n
Navigate: _j_ _k_ _J_ _K_ _h_ _l_ Element: _c_ _d_ _D_ _r_ _w_ Other: _p_")

  (spacemacs|transient-state-format-hint web
    spacemacs--web-ts-full-hint
    (format "\n[_?_] toggle help
Navigate^^^^                 Element^^                    Other
[_j_/_k_] next/prev element  [_c_] clone                  [_p_] xpath (display path)
[_J_/_K_] next/prev sibling  [_d_] vanish (keep content)  [_q_] quit
[_h_/_l_] parent/child       [_D_] kill (inkl. content)
^^^^                         [_r_] rename
^^^^                         [_w_] wrap"))

  (spacemacs|define-transient-state web
    :title "Web Transient State"
    :hint-is-doc t
    :dynamic-hint (spacemacs//web-ts-hint)
    :foreign-keys run
    :evil-leader-for-mode (web-mode . ".")
    :bindings
    ("?" spacemacs//web-ts-toggle-hint)
    ;; Navigate
    ("j"  web-mode-element-next)
    ("k"  web-mode-element-previous)
    ("J"  web-mode-element-sibling-next)
    ("gj" web-mode-element-sibling-next)
    ("K"  web-mode-element-sibling-previous)
    ("gk" web-mode-element-sibling-previous)
    ("h"  web-mode-element-parent)
    ("l"  web-mode-element-child)
    ;; Element
    ("c" web-mode-element-clone)
    ("d" web-mode-element-vanish)
    ("D" web-mode-element-kill)
    ("r" web-mode-element-rename)
    ("w" web-mode-element-wrap)
    ;; Other
    ("p" web-mode-dom-xpath)
    ("q" nil :exit t)
    ("<escape>" nil :exit t)))
