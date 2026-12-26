;;; core-release-management-ftest.el --- Spacemacs Functional Test File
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

(require 'core-spacemacs)

;; ---------------------------------------------------------------------------
;; spacemacs//git
;; ---------------------------------------------------------------------------

(ert-deftest test-git--repository-state ()
  (let* ((root (make-temp-file "spacemacs-git" t))
         (spacemacs-start-directory (file-name-as-directory root))
         (buffers (buffer-list)))
    (unwind-protect
        (progn
          ;; not a repository yet
          (should-not (spacemacs//git-get-current-branch))
          (should-not (spacemacs/git-get-current-branch-rev))
          (should-not (spacemacs//git-working-directory-dirty))
          (spacemacs//git "init" "-q" "-b" "main")
          (spacemacs//git "-c" "user.name=test" "-c" "user.email=test@localhost"
                          "-c" "commit.gpgsign=false"
                          "commit" "-q" "--allow-empty" "-m" "test")
          (spacemacs//git "tag" "v0.1.2")
          (should (equal "main" (spacemacs//git-get-current-branch)))
          (should (string-match-p "\\`[0-9a-f]+\\'"
                                  (spacemacs/git-get-current-branch-rev)))
          (should-not (spacemacs//git-working-directory-dirty))
          (write-region "" nil (expand-file-name "new" root) nil 'silent)
          (should (equal "?? new" (spacemacs//git-working-directory-dirty)))
          (should (eq t (spacemacs//git-add-remote "self" root)))
          (should-not (spacemacs//git-add-remote "self" root))
          (should (eq t (spacemacs//git-fetch-tags "self" "main")))
          (should (equal "v0.1.2" (spacemacs//git-latest-tag "self" "main")))
          (should (eq t (spacemacs//git-hard-reset-to-tag "v0.1.2")))
          (should (eq t (spacemacs//git-remove-remote "self")))
          (should-not (spacemacs//git-latest-tag "self" "main"))
          ;; no process buffer is left behind
          (should (equal buffers (buffer-list))))
      (delete-directory root t))))

;; ---------------------------------------------------------------------------
;; spacemacs//git-fetch-tags
;; ---------------------------------------------------------------------------

(ert-deftest test-git-fetch-tags--command-is-working ()
  (should (equal t (spacemacs//git-fetch-tags "origin" "develop"))))

(ert-deftest test-git-fetch-tags--input-is-not-a-remote ()
  (should (equal nil (spacemacs//git-fetch-tags "qwerty" "master"))))
