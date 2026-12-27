;;; ibuffer-utest.el --- Unit tests for the ibuffer layer -*- lexical-binding: t; -*-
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
(require 'ibuffer)

(ert-deftest ibuffer-groups-by-mode-keep-the-saved-groups ()
  (let ((ibuffer-hook '(spacemacs//ibuffer-create-buffs-group))
        (saved '(("mine" ("Text" (mode . text-mode)))))
        (buffers (list (generate-new-buffer "ibuffer-test-1")
                       (generate-new-buffer "ibuffer-test-2"))))
    (unwind-protect
        (progn
          (dolist (buffer buffers)
            (with-current-buffer buffer (emacs-lisp-mode)))
          (setq ibuffer-saved-filter-groups saved)
          (ibuffer)
          (should (equal ibuffer-saved-filter-groups saved))
          (should (equal (assoc "emacs-lisp-mode" ibuffer-filter-groups)
                         '("emacs-lisp-mode" (mode . emacs-lisp-mode))))
          (should-not (assoc "fundamental-mode" ibuffer-filter-groups))
          (should (= (length ibuffer-filter-groups)
                     (length (delete-dups
                              (mapcar #'car ibuffer-filter-groups)))))
          (goto-char (point-min))
          (should (search-forward "[ emacs-lisp-mode ]" nil t)))
      (mapc #'kill-buffer buffers)
      (kill-buffer "*Ibuffer*"))))

(defun ibuffer-test--groups (by)
  "Open IBuffer grouping buffers BY and return the names of the groups."
  (let ((ibuffer-group-buffers-by by))
    ;; `ibuffer' reuses a live buffer without running `ibuffer-hook'.
    (when (get-buffer "*Ibuffer*") (kill-buffer "*Ibuffer*"))
    (ibuffer)
    (with-current-buffer "*Ibuffer*"
      (mapcar #'car ibuffer-filter-groups))))

(ert-deftest ibuffer-groups-follow-the-layer-variable ()
  (require 'ibuf-ext)
  (let* ((root (file-truename (make-temp-file "ibuffer-test" t)))
         (project (expand-file-name "ibuffer-project/" root))
         (ibuffer-saved-filter-groups nil)
         (ibuffer-default-sorting-mode 'recency)
         buffers)
    (unwind-protect
        (progn
          (make-directory project)
          (write-region "" nil (expand-file-name ".projectile" project))
          (dolist (name '("b.el" "a.el"))
            (push (find-file-noselect (expand-file-name name project)) buffers))
          (let ((groups (ibuffer-test--groups 'projects)))
            (should (member "Projectile:ibuffer-project" groups))
            (should-not (member "emacs-lisp-mode" groups)))
          (with-current-buffer "*Ibuffer*"
            (should (eq ibuffer-sorting-mode 'alphabetic)))
          (let ((groups (ibuffer-test--groups 'modes)))
            (should (member "emacs-lisp-mode" groups))
            (should-not (member "Projectile:ibuffer-project" groups)))
          ;; Only the groups of projects are sorted.
          (with-current-buffer "*Ibuffer*"
            (should (eq ibuffer-sorting-mode 'recency)))
          (should-not (ibuffer-test--groups nil)))
      (mapc #'kill-buffer buffers)
      (when (get-buffer "*Ibuffer*") (kill-buffer "*Ibuffer*"))
      (delete-directory root t))))

(ert-deftest ibuffer-keys-open-and-move-in-ibuffer ()
  (dolist (command (list (lookup-key global-map (kbd "C-x C-b"))
                         (lookup-key spacemacs-default-map "bI")
                         (evil-ex-completed-binding "buffers")))
    (should (eq command 'ibuffer)))
  (when (get-buffer "*Ibuffer*") (kill-buffer "*Ibuffer*"))
  (save-window-excursion
    (unwind-protect
        (progn
          (call-interactively #'ibuffer)
          (should (eq (key-binding "gr") 'ibuffer-update))
          (dolist (key '("gj" "]"))
            (should (eq (key-binding key) 'ibuffer-forward-filter-group)))
          (dolist (key '("gk" "["))
            (should (eq (key-binding key) 'ibuffer-backward-filter-group))))
      (kill-buffer "*Ibuffer*"))))
