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

(defun test-evil-mc--keys (keys &optional text)
  "Return the text after typing KEYS with a cursor on each \"aa\".
With TEXT, put a cursor on each copy of its first word instead."
  (save-window-excursion
    (with-temp-buffer
      (switch-to-buffer (current-buffer))
      (insert (or text "aa bb aa\naa\n"))
      (goto-char (point-min))
      (text-mode)
      (should (bound-and-true-p evil-mc-mode))
      (evil-local-mode 1)
      (evil-normal-state)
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

(ert-deftest test-evil-mc-paste-at-all-cursors ()
  ;; With several cursors, p and P paste what each cursor copied.
  (let ((dotspacemacs-enable-paste-transient-state t)
        (kill-ring nil)
        (select-enable-clipboard nil))
    (dolist (case '(("w y i w b P" . "1ab 1 2ab 2\n3ab 3\n")
                    ("w y i w b p" . "a1b 1 a2b 2\na3b 3\n")))
      (should (equal (test-evil-mc--keys (car case) "ab 1 ab 2\nab 3\n")
                     (cdr case))))))

(ert-deftest test-evil-mc-is-on-in-text-and-code-but-not-in-magit ()
  (dolist (mode '(text-mode prog-mode))
    (with-temp-buffer
      (funcall mode)
      (should (bound-and-true-p evil-mc-mode))
      ;; Its keys would hide those of Magit.
      (run-hooks 'magit-mode-hook)
      (should-not evil-mc-mode))))

(ert-deftest test-evil-mc-keys-add-cursors-line-by-line ()
  (pcase-dolist (`(,line ,key ,expected) '((0 "C-M-j" "Za\nZb\nc\n")
                                           (2 "C-M-k" "a\nZb\nZc\n")))
    (save-window-excursion
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        (insert "a\nb\nc\n")
        (goto-char (point-min))
        (forward-line line)
        (text-mode)
        (evil-local-mode 1)
        (evil-normal-state)
        (unwind-protect (execute-kbd-macro (kbd (concat key " i Z <escape>")))
          (evil-mc-undo-all-cursors))
        (should (equal (buffer-string) expected))))))

(ert-deftest test-evil-mc-paste-transient-state-needs-a-single-cursor ()
  (let ((dotspacemacs-enable-paste-transient-state t))
    (with-temp-buffer
      (insert "aa bb aa\n")
      (goto-char (point-min))
      (text-mode)
      (evil-local-mode 1)
      (should (spacemacs//evil-mc-paste-transient-state-p))
      (evil-mc-make-all-cursors)
      (unwind-protect
          (should-not (spacemacs//evil-mc-paste-transient-state-p))
        (evil-mc-undo-all-cursors))
      (let ((dotspacemacs-enable-paste-transient-state nil))
        (should-not (spacemacs//evil-mc-paste-transient-state-p))))))
