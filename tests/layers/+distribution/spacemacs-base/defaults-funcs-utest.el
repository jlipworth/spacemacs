;;; defaults-funcs-utest.el --- Spacemacs Defaults Unit Test File -*- lexical-binding: t -*-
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

(require 'bug-reference)
(require 'cl-lib)
(require 'recentf)
(require 'tramp)

(ert-deftest test-uniquify-lines-stays-in-region ()
  (with-temp-buffer
    (insert "a\na\na\na\n")
    (let ((end (point)))
      (insert "b\nb\n")
      (cl-letf (((symbol-function 'region-active-p) (lambda () t))
                ((symbol-function 'region-beginning) #'point-min)
                ((symbol-function 'region-end) (lambda () end)))
        (spacemacs/uniquify-lines)))
    (should (equal (buffer-string) "a\nb\nb\n"))
    (cl-letf (((symbol-function 'region-active-p) #'ignore)
              ((symbol-function 'evil-visual-state-p) #'ignore))
      (spacemacs/uniquify-lines))
    (should (equal (buffer-string) "a\nb\n"))))

(defun test-sudo-edit--target (file)
  "Return the name `spacemacs/sudo-edit' visits for FILE."
  (let (target)
    (cl-letf (((symbol-function 'find-file)
               (lambda (name &rest _) (setq target name))))
      (let ((buffer-file-name file))
        (spacemacs/sudo-edit)))
    target))

(ert-deftest test-sudo-edit-remote-file-as-root ()
  (should (equal (test-sudo-edit--target "/ssh:me@host:/etc/hosts")
                 "/ssh:me@host|sudo:root@host:/etc/hosts"))
  (should (equal (test-sudo-edit--target "/ssh:host:/etc/hosts")
                 "/ssh:host|sudo:root@host:/etc/hosts"))
  (should (equal (test-sudo-edit--target "/etc/hosts")
                 "/sudo:root@localhost:/etc/hosts")))

(ert-deftest test-kill-other-buffers-keeps-layout-list-intact ()
  (let* ((buffers (mapcar #'generate-new-buffer '("a" "b" "c")))
         (current (nth 1 buffers))
         (layout (copy-sequence buffers)))
    (unwind-protect
        (cl-progv '(persp-mode) '(t)
          (cl-letf (((symbol-function 'persp-buffer-list) (lambda () layout))
                    ((symbol-function 'yes-or-no-p) #'always))
            (with-current-buffer current
              (spacemacs/kill-other-buffers)))
          (should (equal (mapcar #'buffer-live-p buffers) '(nil t nil)))
          (should (equal layout buffers)))
      (mapc #'kill-buffer (seq-filter #'buffer-live-p buffers)))))

(ert-deftest test-recentf-timer-does-not-save-unloaded-list ()
  (let ((saves 0)
        (save (timer--function recentf-auto-save-timer)))
    (cl-letf (((symbol-function 'recentf-save-list)
               (lambda () (cl-incf saves))))
      (let ((recentf-mode nil)) (funcall save))
      (should (= saves 0))
      (let ((recentf-mode t)) (funcall save))
      (should (= saves 1)))))

(ert-deftest test-yes-or-no-p-stays-primitive ()
  (should (subrp (symbol-function 'yes-or-no-p)))
  (should use-short-answers))

(ert-deftest test-bug-reference-settings-reused-per-directory ()
  (let ((spacemacs--bug-reference-vc-settings (make-hash-table :test 'equal))
        (lookups 0))
    (cl-letf (((symbol-function 'vc-responsible-backend) (lambda (&rest _) 'Git))
              ((symbol-function 'vc-call-backend)
               (lambda (_backend _op dir &rest _)
                 (cl-incf lookups)
                 (unless (string-prefix-p "/none/" dir)
                   "https://github.com/owner/repo.git"))))
      (cl-flet ((format-in (dir)
                  (with-temp-buffer
                    (setq default-directory dir)
                    (bug-reference-try-setup-from-vc)
                    bug-reference-url-format)))
        (let ((first (format-in "/repo/")))
          (should first)
          (should (equal (format-in "/repo/") first))
          (should (= lookups 1)))
        ;; but not for long: the remote may change
        (let ((entry (gethash "/repo/" spacemacs--bug-reference-vc-settings)))
          (setcar entry (- (car entry) 61))
          (format-in "/repo/")
          (should (= lookups 2)))
        ;; The directory of the file counts, not `default-directory'.
        (with-temp-buffer
          (setq default-directory "/repo/"
                buffer-file-name "/other/file.el")
          (bug-reference-try-setup-from-vc)
          (setq buffer-file-name nil)
          (should (= lookups 3)))
        ;; Failures are not remembered: a remote may be added later.
        (should-not (format-in "/none/"))
        (setq lookups 0)
        (should-not (format-in "/none/"))
        (should (> lookups 0))))))

(ert-deftest test-builtin-command-bindings-exist ()
  (require 'image-mode)
  (let ((map (symbol-value (intern "spacemacs-image-mode-map"))))
    (dolist (key '("t0" "tr"))
      (should (commandp (lookup-key map key)))))
  (dolist (key '("aYsm" "ttu" "ttv"))
    (should (commandp (lookup-key spacemacs-default-map key)))))

(ert-deftest test-evil-shift-width-follows-major-mode ()
  (dolist (case '((dockerfile-mode . dockerfile-indent-offset)
                  (nginx-mode . nginx-indent-level)
                  (powershell-mode . powershell-indent)
                  (swift-mode . swift-mode:basic-offset)))
    (with-temp-buffer
      (cl-progv (list (cdr case)) '(7)
        (setq major-mode (car case))
        (spacemacs//set-evil-shift-width)
        (should (= evil-shift-width 7))))))

(ert-deftest test-minibuffer-prompt-is-intangible ()
  (should (plist-get minibuffer-prompt-properties 'cursor-intangible))
  (should (memq 'cursor-intangible-mode minibuffer-setup-hook)))

(defun test-paste-indent (text line keys)
  "Return TEXT after typing KEYS on LINE, with the mark at the start."
  (save-window-excursion
    (with-temp-buffer
      (switch-to-buffer (current-buffer))
      (emacs-lisp-mode)
      (evil-local-mode 1)
      (evil-normal-state)
      (insert text)
      (goto-char (point-min))
      (when mark-active (deactivate-mark))
      (set-marker (mark-marker) (and (> line 0) (point)))
      (forward-line line)
      (execute-kbd-macro keys)
      (buffer-string))))

(ert-deftest test-paste-lines-indents-only-the-pasted-text ()
  (let (kill-ring kill-ring-yank-pointer)
    ;; No mark in the buffer.
    (should (equal (test-paste-indent "(a)\n" 0 "yyp") "(a)\n(a)\n"))
    ;; Text between the mark and the pasted line keeps its alignment.
    (dolist (paste '("p" "P"))
      (should (equal (test-paste-indent "(setq a 1\n         b 2)\n(b)\n" 2
                                        (concat "yy" paste))
                     "(setq a 1\n         b 2)\n(b)\n(b)\n")))
    ;; The pasted lines are indented.
    (should (equal (test-paste-indent "(b)\n(c)\n(progn\n  (a))\n" 0 "2yy2j2p")
                   (concat "(b)\n(c)\n(progn\n"
                           (apply #'concat (make-list 2 "  (b)\n  (c)\n"))
                           "  (a))\n")))))

(ert-deftest test-paste-from-register-indents-only-the-pasted-text ()
  (let (kill-ring kill-ring-yank-pointer evil-last-paste)
    ;; No mark in the buffer.
    (should (equal (test-paste-indent "(a)\n" 0 "\"ayy\"ap") "(a)\n(a)\n"))
    ;; A stale mark before misaligned text.
    (should (equal (test-paste-indent "(setq a 1\n         b 2)\n(b)\n" 2
                                      "\"ayy\"ap")
                   "(setq a 1\n         b 2)\n(b)\n(b)\n"))
    (should (equal (test-paste-indent "(b)\n(progn\n  (a))\n" 0 "\"ayyj\"ap")
                   "(b)\n(progn\n  (b)\n  (a))\n"))))

(ert-deftest test-paste-over-selection-and-blocks ()
  (let (kill-ring kill-ring-yank-pointer)
    ;; The text replacing a selection is indented,
    (should (equal (test-paste-indent "(b)\n(progn\n  (a)\n  (c))\n" 0 "yyjjVp")
                   "(b)\n(progn\n  (b)\n  (c))\n"))
    ;; but not with a prefix argument.
    (let ((paste (symbol-function 'evil-paste-after)))
      (with-temp-buffer
        (emacs-lisp-mode)
        (evil-local-mode 1)
        (insert "(b)\n(progn\n  (a)\n  (c))\n")
        (goto-char (point-min))
        (evil-yank-line (point) (line-beginning-position 2) 'line)
        (forward-line 2)
        (evil-visual-line)
        (funcall paste '(4))
        (should (equal (buffer-string) "(b)\n(progn\n(b)\n  (c))\n"))))
    ;; Lines that receive a block keep their columns, also when the block comes
    ;; from the expression register.
    (dolist (paste (list "P" (vconcat "\"=P(get-register ?a)" [return])))
      (should (equal (test-paste-indent "ab\nab\n      x\n      x\n" 0
                                        (vconcat "\C-v" "j\"ayjj0ll" paste))
                     "ab\nab\n  a    x\n  a    x\n")))))

;; `yank-pop' deletes a rectangle of the wrong size after an Evil block that was
;; not indented.
(ert-deftest test-yank-pop-after-a-block-keeps-other-text ()
  (let (kill-ring kill-ring-yank-pointer)
    (with-temp-buffer
      (insert "a\n")
      (kill-new "t")
      (evil-yank-rectangle 1 2)
      (erase-buffer)
      (emacs-lisp-mode)
      (evil-local-mode 1)
      (evil-emacs-state)
      (insert "  foo\n  bar\n  baz\n")
      (goto-char 3)
      (let (last-command)
        (yank)
        (setq last-command 'yank)
        (yank-pop))
      (should (equal (buffer-string) "tfoo\n  bar\n  baz\n")))))

(ert-deftest test-paste-reads-its-source-once ()
  (let* (kill-ring kill-ring-yank-pointer
         (reads 0)
         (count-read (lambda (&rest _) (cl-incf reads))))
    (advice-add 'current-kill :before count-read)
    (advice-add 'evil-get-register :before count-read)
    (unwind-protect
        (dolist (keys '("p" "\"ap"))
          (kill-new "(b)\n")
          (evil-set-register ?a "(b)\n")
          (setq reads 0)
          (test-paste-indent "(a)\n" 0 keys)
          (should (= reads 1)))
      (advice-remove 'current-kill count-read)
      (advice-remove 'evil-get-register count-read))))
