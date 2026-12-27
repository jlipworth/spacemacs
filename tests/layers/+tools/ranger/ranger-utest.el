;;; ranger-utest.el --- Unit tests for the ranger layer -*- lexical-binding: t; -*-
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

;; Run in an isolated `emacs -Q --batch' with dirvish on the `load-path'.
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(defvar dotspacemacs-default-icons-font nil)
(defvar dirvish-preview-dispatchers)
(defvar ranger-test--layout nil)
(defun get-current-persp (&rest _) ranger-test--layout)
(dolist (fn '(spacemacs/declare-prefix spacemacs/set-leader-keys))
  (unless (fboundp fn) (defalias fn #'ignore)))

(let ((dir (expand-file-name "../../../../layers/+tools/ranger/"
                             (file-name-directory
                              (or load-file-name buffer-file-name)))))
  (dolist (file '("config.el" "funcs.el" "packages.el"))
    (load (expand-file-name file dir) nil t)))

(ert-deftest ranger-dirvish-sessions-belong-to-a-layout ()
  (skip-unless (locate-library "dirvish"))
  (setq ranger-override-dired 'dirvish)
  (ranger/init-dirvish)
  (let* ((root (file-name-as-directory (make-temp-file "ranger-test" t)))
         (dir-a (file-name-as-directory (expand-file-name "a" root)))
         (dir-b (file-name-as-directory (expand-file-name "b" root)))
         (dirvish-preview-dispatchers nil)
         buf-a buf-b)
    (unwind-protect
        (progn
          (make-directory dir-a)
          (make-directory dir-b)
          (setq ranger-test--layout (list 'A))
          (dired dir-a)
          (setq buf-a (current-buffer))
          (setq ranger-test--layout (list 'B))
          (switch-to-buffer "*scratch*")
          (dired dir-b)
          (setq buf-b (current-buffer))
          (dirvish-quit)
          (should-not (buffer-live-p buf-b))
          (should (buffer-live-p buf-a)))
      (dolist (buf (list buf-a buf-b))
        (when (buffer-live-p buf) (kill-buffer buf)))
      (delete-directory root t))))
