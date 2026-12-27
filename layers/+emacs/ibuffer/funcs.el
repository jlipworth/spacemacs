;;; funcs.el --- ibuffer Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Aleksandr Guljajev <gulj.aleks@gmail.com>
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


(defun spacemacs//ibuffer-create-buffs-group ()
  "Group the buffers of the current IBuffer by major mode."
  (require 'ibuf-ext)
  (let ((ignore-modes '(Buffer-menu-mode
                        compilation-mode
                        minibuffer-inactive-mode
                        ibuffer-mode
                        magit-process-mode
                        messages-buffer-mode
                        fundamental-mode
                        completion-list-mode
                        help-mode
                        Info-mode))
        groups)
    (dolist (buffer (buffer-list (selected-frame)))
      (let ((mode (buffer-local-value 'major-mode buffer)))
        (unless (or (memq mode ignore-modes)
                    (assoc (symbol-name mode) groups))
          (push `(,(symbol-name mode) (mode . ,mode)) groups))))
    (setq ibuffer-filter-groups groups
          ibuffer-hidden-filter-groups nil)
    (ibuffer-update nil t)))
