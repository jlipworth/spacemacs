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

(require 'cl-lib)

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
