;;; spacemacs-editing-utest.el --- spacemacs-editing Unit Test File -*- lexical-binding: t -*-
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
(require 'ert)

(ert-deftest test-spacemacs-editing-global-indent-toggles ()
  (should (eq (lookup-key spacemacs-default-map (kbd "t C-S-i"))
              'spacemacs/toggle-aggressive-indent-globally))
  (should (eq (lookup-key spacemacs-default-map (kbd "t TAB"))
              'spacemacs/toggle-indent-guide-globally)))

(ert-deftest test-whitespace-cleanup-toggle-without-dotfile-setting ()
  (let ((dotspacemacs-whitespace-cleanup nil))
    (with-temp-buffer
      (spacemacs/toggle-whitespace-cleanup-on)
      (should ws-butler-mode)
      (should-not (memq 'spacemacs-whitespace-cleanup/clean-up before-save-hook))
      (spacemacs/toggle-whitespace-cleanup-off)
      (should-not ws-butler-mode))))

(ert-deftest test-dired-gnu-ls-is-checked-once-per-remote-host ()
  (let (spacemacs--dired-gnu-ls-hosts
        (calls 0)
        (status 1))
    (cl-letf (((symbol-function 'process-file)
               (lambda (&rest _) (cl-incf calls) status)))
      (let ((default-directory "/tmp/"))
        (should (spacemacs//dired-gnu-ls-p)))
      (should (= calls 0))
      (let ((default-directory "/ssh:bsd:/tmp/"))
        (should-not (spacemacs//dired-gnu-ls-p))
        (should-not (spacemacs//dired-gnu-ls-p)))
      (should (= calls 1))
      (setq status 0)
      (let ((default-directory "/ssh:gnu:/tmp/"))
        (should (spacemacs//dired-gnu-ls-p)))
      (should (= calls 2)))))
