;;; ibuffer-utest.el --- Unit tests for the ibuffer layer -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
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

;; Run in an isolated `emacs -Q --batch'.
(require 'ert)
(require 'ibuffer)

(load (expand-file-name "../../../../layers/+emacs/ibuffer/funcs.el"
                        (file-name-directory
                         (or load-file-name buffer-file-name)))
      nil t)

(ert-deftest ibuffer-groups-by-mode-keep-the-saved-groups ()
  (let ((ibuffer-hook '(spacemacs//ibuffer-create-buffs-group))
        (saved '(("mine" ("Text" (mode . text-mode)))))
        (buffers (list (generate-new-buffer "ibuffer-test-1")
                       (generate-new-buffer "ibuffer-test-2"))))
    (unwind-protect
        (progn
          (dolist (buffer buffers)
            (with-current-buffer buffer (emacs-lisp-mode)))
          (setq ibuffer-saved-filter-groups saved)
          (ibuffer)
          (should (equal ibuffer-saved-filter-groups saved))
          (should (equal (assoc "emacs-lisp-mode" ibuffer-filter-groups)
                         '("emacs-lisp-mode" (mode . emacs-lisp-mode))))
          (should-not (assoc "fundamental-mode" ibuffer-filter-groups))
          (should (= (length ibuffer-filter-groups)
                     (length (delete-dups
                              (mapcar #'car ibuffer-filter-groups)))))
          (goto-char (point-min))
          (should (search-forward "[ emacs-lisp-mode ]" nil t)))
      (mapc #'kill-buffer buffers)
      (kill-buffer "*Ibuffer*"))))
