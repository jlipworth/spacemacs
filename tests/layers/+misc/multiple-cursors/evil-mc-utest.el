;;; evil-mc-utest.el --- multiple-cursors Unit Test File -*- lexical-binding: t -*-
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

;; CI: full configuration

(require 'ert)

(defun test-evil-mc--keys (keys)
  "Return the text after typing KEYS with a cursor on each \"aa\"."
  (save-window-excursion
    (with-temp-buffer
      (switch-to-buffer (current-buffer))
      (insert "aa bb aa\naa\n")
      (goto-char (point-min))
      (evil-local-mode 1)
      (evil-normal-state)
      (evil-mc-mode 1)
      (evil-mc-make-all-cursors)
      (unwind-protect (execute-kbd-macro (kbd keys))
        (evil-mc-undo-all-cursors))
      (buffer-string))))

(ert-deftest test-evil-mc-escape-sequence-at-all-cursors ()
  (require 'evil-escape)
  (let ((evil-escape-key-sequence "jk")
        (evil-escape-mode evil-escape-mode))
    (evil-escape-mode 1)
    (dolist (escape '("<escape>" "j k"))
      (should (equal (test-evil-mc--keys (concat "i Z " escape))
                     "aZa bb aZa\naZa\n"))
      (should (equal (test-evil-mc--keys (concat "c i w Z " escape))
                     "Z bb Z\nZ\n")))
    ;; An incomplete sequence is ordinary text.
    (should (equal (test-evil-mc--keys "i j x <escape>")
                   "ajxa bb ajxa\najxa\n"))))
