;;; core-quelpa-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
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

(require 'quelpa)

(defun core-quelpa-utest--run (script)
  "Run shell SCRIPT with `quelpa--run', return (EXIT-STATUS . OUTPUT)."
  (with-temp-buffer
    (let ((status (quelpa--run :name "quelpa-utest"
                               :command (list "sh" "-c" script)
                               :buffer (current-buffer))))
      (cons status (buffer-string)))))

(ert-deftest test-quelpa--run--returns-exit-status-and-all-output ()
  (let ((result (core-quelpa-utest--run
                 "head -c 50000 /dev/zero | tr '\\0' x; exit 3")))
    (should (equal 3 (car result)))
    (should (equal 50000 (length (cdr result))))))

(ert-deftest test-quelpa--run--process-already-dead-when-waiting-starts ()
  ;; The sentinel has not run yet in that case, the status must not be taken
  ;; for a success.
  (let ((wait (lambda (&rest _)
                (let ((end (+ (float-time) 0.2)))
                  ;; busy loop: waiting would let Emacs run the sentinel
                  (while (< (float-time) end))))))
    (advice-add 'make-process :after wait)
    (unwind-protect
        (should (equal 3 (car (core-quelpa-utest--run "exit 3"))))
      (advice-remove 'make-process wait))))

(ert-deftest test-quelpa--run--does-not-poll ()
  (let ((start (float-time)))
    (dotimes (_ 5) (core-quelpa-utest--run "exit 0"))
    (should (< (- (float-time) start) 0.4))))
