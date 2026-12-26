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

;; ---------------------------------------------------------------------------
;; quelpa--run
;; ---------------------------------------------------------------------------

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

(ert-deftest test-quelpa--run--async-exits-only-its-own-recursive-edit ()
  (let ((quelpa-async-p t)
        (edits 0)
        (exits 0)
        (depth 0)
        nested)
    (cl-letf (((symbol-function 'recursion-depth) (lambda () depth))
              ((symbol-function 'recursive-edit)
               (lambda ()
                 (cl-incf edits)
                 (cl-incf depth)
                 (catch 'exit
                   (when nested
                     ;; the user enters another one and leaves it later
                     (cl-incf depth)
                     (sleep-for 0.5)
                     (setq nested 'left)
                     (cl-decf depth))
                   (while t (accept-process-output nil 0.1)))
                 (cl-decf depth)))
              ((symbol-function 'exit-recursive-edit)
               (lambda ()
                 (cl-incf exits)
                 (throw 'exit nil))))
      (setq nested t)
      (should (equal 3 (car (core-quelpa-utest--run "sleep 0.1; exit 3"))))
      (should (equal '(1 1) (list edits exits)))
      ;; the nested one was not exited by the sentinel
      (should (eq nested 'left))
      (setq nested nil)
      (should (equal 3 (car (core-quelpa-utest--run "sleep 0.1; exit 3"))))
      (should (equal '(2 2) (list edits exits)))
      ;; The process ends before `quelpa--run' waits for it: the user may be
      ;; in a recursive edit of the debugger, for example.
      (let ((wait (lambda (proc)
                    (while (process-live-p proc) (sleep-for 0.01))
                    proc)))
        (advice-add 'make-process :filter-return wait)
        (unwind-protect
            (should (equal 3 (car (core-quelpa-utest--run "exit 3"))))
          (advice-remove 'make-process wait)))
      (should (equal '(2 2) (list edits exits))))))

;; ---------------------------------------------------------------------------
;; quelpa-build--checkout-git
;; ---------------------------------------------------------------------------

(defun core-quelpa-utest--git (dir &rest args)
  "Run git with ARGS in DIR."
  (let ((default-directory (file-name-as-directory dir)))
    (should (eq 0 (apply #'call-process "git" nil nil nil
                         "-c" "user.name=test" "-c" "user.email=test@localhost"
                         "-c" "commit.gpgsign=false" "-c" "tag.gpgsign=false"
                         args)))))

(ert-deftest test-quelpa-build--checkout-git--moved-tag ()
  "A tag moved upstream does not make the update check fail."
  (let* ((root (make-temp-file "spacemacs-quelpa" t))
         (quelpa-build-dir root)
         (repo (expand-file-name "repo" root))
         (dir (file-name-as-directory (expand-file-name "clone" root)))
         (config `(:fetcher git :url ,repo :files ("*.el")))
         (commit (lambda (n)
                   (write-region (format ";; %d" n) nil
                                 (expand-file-name "foo.el" repo) nil 'silent)
                   (core-quelpa-utest--git repo "add" ".")
                   (core-quelpa-utest--git
                    repo "commit" "-q" "-m" "test"
                    "--date" (format "2026-01-0%dT12:00:00Z" n))
                   (core-quelpa-utest--git repo "tag" "-f" "nightly"))))
    (unwind-protect
        (let ((process-environment
               (cons "GIT_COMMITTER_DATE=2026-01-01T12:00:00Z" process-environment)))
          (make-directory repo)
          (core-quelpa-utest--git repo "init" "-q" "-b" "main")
          (funcall commit 1)
          (should (string-prefix-p
                   "20260101." (quelpa-build--checkout-git 'foo config dir)))
          (push "GIT_COMMITTER_DATE=2026-01-02T12:00:00Z" process-environment)
          (funcall commit 2)
          (should (string-prefix-p
                   "20260102." (quelpa-build--checkout-git 'foo config dir))))
      (delete-directory root t))))

(ert-deftest test-quelpa-build--update-git-to-ref--submodules ()
  (let ((dir (file-name-as-directory (make-temp-file "spacemacs-quelpa" t)))
        commands)
    (unwind-protect
        (cl-letf (((symbol-function 'quelpa-build--run-process)
                   (lambda (_dir &rest command) (push (cadr command) commands))))
          (quelpa-build--update-git-to-ref dir "HEAD")
          (should-not (member "submodule" commands))
          (write-region "" nil (concat dir ".gitmodules") nil 'silent)
          (quelpa-build--update-git-to-ref dir "HEAD")
          (should (equal 2 (cl-count "submodule" commands :test #'equal))))
      (delete-directory dir t))))

(ert-deftest test-quelpa-build--run-process--git-does-not-prompt ()
  (with-temp-buffer
    (quelpa-build--run-process temporary-file-directory
                               "sh" "-c" "echo $GIT_TERMINAL_PROMPT")
    (should (equal "0" (string-trim (buffer-string))))))
