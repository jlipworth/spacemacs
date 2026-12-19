;;; core-spacemacs-ftest.el --- Spacemacs Functional Test File
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Alberto Zaccagni <me@lazywithclass.com>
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

(require 'mocker)
(require 'core-spacemacs)

(ert-deftest assertion-library-should-work ()
  "the assertion library should work"
  (mocker-let ((foo (n)
                    ((:input '(1) :output 1)))
               (bar (n m)
                    ((:input '(2 2) :output 2))))
    (should (equal (foo 1) 1))
    (should (equal (bar 2 2) 2))))

(ert-deftest test-package-regenerate-autoloads--invalid-descriptor ()
  "A malformed package descriptor must not prevent later regeneration."
  (let* ((root (make-temp-file "spacemacs-autoloads-" t))
         (broken (expand-file-name "broken-1.0" root))
         (valid (expand-file-name "valid-1.0" root))
         (package-alist nil)
         warnings)
    (unwind-protect
        (progn
          (make-directory broken)
          (make-directory valid)
          (with-temp-file (expand-file-name "broken-pkg.el" broken)
            (insert "(define-package"))
          (with-temp-file (expand-file-name "valid-pkg.el" valid)
            (insert "(define-package \"valid\" \"1.0\" \"Test package\")"))
          (with-temp-file (expand-file-name "valid.el" valid)
            (insert ";;;###autoload\n(defun valid-command () (interactive))\n"))
          (cl-letf (((symbol-function 'display-warning)
                     (lambda (type message &rest _)
                       (when (eq type 'spacemacs)
                         (push message warnings)))))
            (spacemacs//package-regenerate-autoloads (list root)))
          (should (= 1 (length warnings)))
          (should (string-match-p "broken-1.0" (car warnings)))
          (should (file-exists-p (expand-file-name "valid-autoloads.el" valid))))
      (delete-directory root t))))

(ert-deftest test-package-regenerate-autoloads--preserve-other-files ()
  "Regeneration owns only the package's autoload file, even on failure."
  (let* ((root (make-temp-file "spacemacs-autoloads-" t))
         (dir (expand-file-name "sample-1.0" root))
         (file (expand-file-name "sample-autoloads.el" dir))
         (backup (concat file ".bak"))
         (other (expand-file-name "other-autoloads.el" dir))
         (package-alist nil))
    (unwind-protect
        (progn
          (make-directory dir)
          (with-temp-file (expand-file-name "sample-pkg.el" dir)
            (insert "(define-package \"sample\" \"1.0\" \"Test package\")"))
          (with-temp-file file (insert ";; original"))
          (with-temp-file backup (insert ";; existing backup"))
          (with-temp-file other (insert ";; unrelated"))
          (cl-letf (((symbol-function 'package-generate-autoloads)
                     (lambda (&rest _)
                       (with-temp-file file (insert ";; incomplete"))
                       (error "Generation failed")))
                    ((symbol-function 'display-warning) #'ignore))
            (spacemacs//package-regenerate-autoloads (list root)))
          (should (equal (with-temp-buffer (insert-file-contents file) (buffer-string))
                         ";; original"))
          (spacemacs//package-regenerate-autoloads (list root))
          (should (equal (with-temp-buffer (insert-file-contents backup) (buffer-string))
                         ";; existing backup"))
          (should (file-exists-p other)))
      (delete-directory root t))))
