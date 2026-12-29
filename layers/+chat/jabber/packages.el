;;; packages.el --- jabber Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Tosh Lyons <tosh.lyons@gmail.com>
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


(defconst jabber-packages
  '(
    jabber
    window-purpose))

(defun jabber/init-jabber ()
  (use-package jabber
    :defer t
    :init
    (add-hook 'jabber-post-connect-hooks 'spacemacs/jabber-connect-hook)
    (spacemacs/set-leader-keys "acj" 'jabber-connect-all)))

(defun jabber/post-init-window-purpose ()
  (purpose-set-extension-configuration
   :jabber-layer
   (purpose-conf :mode-purposes '((jabber-browse-mode . chat)
                                  (jabber-chat-mode . chat)
                                  (jabber-console-mode . chat)))))
