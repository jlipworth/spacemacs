;;; spacemacs-defaults-files-utest.el --- Buffers, files and windows -*- lexical-binding: t -*-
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

(require 'cl-lib)
(require 'ert)

(defvar defaults-test--trashed nil
  "The files moved to the trash.")

(defvar defaults-test--in-project nil
  "The project directory Projectile finds.")

(defvar defaults-test--invalidated 0
  "How often the file list of the project was dropped.")

(defmacro defaults-test--in-directory (dir &rest body)
  "Run BODY with DIR bound to a fresh directory.
The window layout, the recent files and the kill ring are restored,
and the buffers which BODY creates are killed."
  (declare (indent 1))
  `(let* ((,dir (file-name-as-directory
                 (file-truename (make-temp-file "defaults-test" t))))
          (before (buffer-list))
          (predicate (frame-parameter nil 'buffer-predicate))
          (recentf-list nil)
          (recentf-exclude nil)
          (kill-ring nil)
          (kill-ring-yank-pointer nil)
          (interprogram-cut-function nil)
          (interprogram-paste-function nil)
          (spacemacs--killed-buffer-list nil)
          (defaults-test--trashed nil)
          (defaults-test--invalidated 0)
          (defaults-test--in-project nil))
     (save-window-excursion
       (delete-other-windows)
       ;; Else only buffers of the current layout count as recent.
       (set-frame-parameter nil 'buffer-predicate nil)
       (unwind-protect
           (cl-letf (((symbol-function 'projectile-project-p)
                      (lambda (&rest _) defaults-test--in-project))
                     ;; The real one also cleans the recent files.
                     ((symbol-function 'projectile-invalidate-cache)
                      (lambda (&rest _)
                        (interactive)
                        (cl-incf defaults-test--invalidated)))
                     ;; Not the trash of the user: on macOS it does not depend
                     ;; on HOME.
                     ((symbol-function 'move-file-to-trash)
                      (lambda (file)
                        (push file defaults-test--trashed)
                        (let (delete-by-moving-to-trash)
                          (delete-file file)))))
             ,@body)
         (set-frame-parameter nil 'buffer-predicate predicate)
         (dolist (buffer (buffer-list))
           (unless (memq buffer before)
             (with-current-buffer buffer
               (set-buffer-modified-p nil)
               (remove-hook 'kill-buffer-hook
                            #'spacemacs//confirm-kill-buffer t))
             (kill-buffer buffer)))
         (delete-directory ,dir t)))))

(defmacro defaults-test--answering (answer &rest body)
  "Run BODY, replying ANSWER to yes-or-no questions."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'yes-or-no-p) (lambda (&rest _) ,answer))
             ((symbol-function 'y-or-n-p) (lambda (&rest _) ,answer)))
     ,@body))

(defun defaults-test--leader (keys &optional argument)
  "Call the command of the leader KEYS with the prefix ARGUMENT."
  (let ((command (lookup-key spacemacs-default-map (kbd keys)))
        (current-prefix-arg argument))
    (should (commandp command))
    (call-interactively command)))

(defun defaults-test--file (file &optional text)
  "Create FILE containing TEXT and return its name."
  (make-directory (file-name-directory file) t)
  (write-region (or text "one\ntwo\n") nil file nil 'silent)
  file)

(defun defaults-test--contents (file)
  "Return the contents of FILE."
  (with-temp-buffer
    (insert-file-contents file)
    (buffer-string)))

(defun defaults-test--shown ()
  "Return the buffer names of all windows, starting with the selected one."
  (mapcar (lambda (window) (buffer-name (window-buffer window)))
          (window-list nil 'no-minibuffer)))

(defun defaults-test--layout ()
  "Return the buffer names of all windows, from left to right and top down."
  (mapcar (lambda (window) (buffer-name (window-buffer window)))
          (window-list nil 'no-minibuffer (frame-first-window))))

(defun defaults-test--windows (&rest names)
  "Show the buffers NAMES side by side and select the first."
  (delete-other-windows)
  (switch-to-buffer (get-buffer-create (car names)))
  (let ((window (selected-window)))
    (dolist (name (cdr names))
      (setq window (split-window window nil 'right))
      (set-window-buffer window (get-buffer-create name))))
  (balance-windows))

;; Files: renaming

(ert-deftest defaults-rename-file-takes-buffers-and-recent-files-along ()
  (defaults-test--in-directory dir
    (let* ((old (defaults-test--file (concat dir "old.txt")))
           (new (concat dir "new.txt"))
           (buffer (find-file-noselect old)))
      (setq recentf-list (list old))
      (spacemacs/rename-file old new)
      (should-not (file-exists-p old))
      (should (equal (defaults-test--contents new) "one\ntwo\n"))
      (should (equal (buffer-file-name buffer) new))
      (should (equal (buffer-name buffer) "new.txt"))
      (should (member new recentf-list))
      (should-not (member old recentf-list)))))

(ert-deftest defaults-rename-directory-takes-its-files-along ()
  (defaults-test--in-directory dir
    (let* ((old (concat dir "src/a.txt"))
           (buffer (find-file-noselect (defaults-test--file old))))
      (setq recentf-list (list old))
      (spacemacs/rename-file (concat dir "src") (concat dir "lib"))
      (should (equal (buffer-file-name buffer) (concat dir "lib/a.txt")))
      (should (file-exists-p (concat dir "lib/a.txt")))
      (should (equal recentf-list (list (concat dir "lib/a.txt"))))
      ;; Into another directory, named with a slash at the end.
      (make-directory (concat dir "dest"))
      (spacemacs/rename-file (concat dir "lib/") (concat dir "dest/"))
      (should (equal (buffer-file-name buffer) (concat dir "dest/lib/a.txt")))
      (should (equal recentf-list (list (concat dir "dest/lib/a.txt")))))))

(ert-deftest defaults-rename-file-into-a-directory-keeps-the-name ()
  (defvar dired-backup-overwrite) ; dired-aux may not be loaded yet
  (defaults-test--in-directory dir
    (let* ((file (defaults-test--file (concat dir "a.txt")))
           (new (concat dir "sub/a.txt"))
           (buffer (find-file-noselect file))
           (dired-backup-overwrite 'always))
      (make-directory (concat dir "sub"))
      (spacemacs/rename-file file (concat dir "sub/"))
      (should-not (file-exists-p file))
      (should (file-exists-p new))
      (should (equal (buffer-file-name buffer) new)))))

(ert-deftest defaults-rename-file-does-not-overwrite ()
  (defaults-test--in-directory dir
    (let ((a (defaults-test--file (concat dir "a") "a"))
          (b (defaults-test--file (concat dir "b") "b")))
      (should-error (spacemacs/rename-file a b))
      (should (equal (defaults-test--contents a) "a"))
      (should (equal (defaults-test--contents b) "b")))))

(ert-deftest defaults-rename-current-buffer-file-creates-the-directory ()
  (defaults-test--in-directory dir
    (let ((old (defaults-test--file (concat dir "old.txt")))
          (new (concat dir "sub/new.txt")))
      (switch-to-buffer (find-file-noselect old))
      (setq recentf-list (list old))
      (goto-char 5)
      (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) new)))
        (defaults-test--answering t
          (defaults-test--leader "f R")))
      (should-not (file-exists-p old))
      (should (equal (defaults-test--contents new) "one\ntwo\n"))
      (should (equal buffer-file-name new))
      (should (equal (buffer-name) "new.txt"))
      (should-not (buffer-modified-p))
      (should (= (point) 5))
      (should (equal recentf-list (list new))))))

(ert-deftest defaults-rename-current-buffer-file-into-a-directory-keeps-the-name ()
  (defaults-test--in-directory dir
    (let ((old (defaults-test--file (concat dir "old.txt"))))
      (make-directory (concat dir "sub"))
      (switch-to-buffer (find-file-noselect old))
      (cl-letf (((symbol-function 'read-file-name)
                 (lambda (&rest _) (concat dir "sub/"))))
        (spacemacs/rename-current-buffer-file))
      (should (equal buffer-file-name (concat dir "sub/old.txt")))
      (should (file-exists-p buffer-file-name)))))

(ert-deftest defaults-rename-current-buffer-file-keeps-unsaved-edits ()
  (defaults-test--in-directory dir
    (let ((old (defaults-test--file (concat dir "old.txt")))
          (new (concat dir "new.txt")))
      (switch-to-buffer (find-file-noselect old))
      (insert "unsaved ")
      (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) new)))
        (spacemacs/rename-current-buffer-file))
      ;; The edits are only in the buffer, so Emacs must still ask to save them.
      (should (equal (defaults-test--contents new) "one\ntwo\n"))
      (should (equal (buffer-string) "unsaved one\ntwo\n"))
      (should (buffer-modified-p))
      (save-buffer)
      (should (equal (defaults-test--contents new) "unsaved one\ntwo\n"))
      (should-not (file-exists-p old)))))

(ert-deftest defaults-rename-buffer-without-a-file ()
  (defaults-test--in-directory _dir
    (get-buffer-create "defaults-taken")
    (switch-to-buffer (get-buffer-create "defaults-plain"))
    (let ((names (list "defaults-taken" "defaults-free")))
      (cl-letf (((symbol-function 'read-key) (lambda (&rest _) ?r))
                ((symbol-function 'read-string) (lambda (&rest _) (pop names))))
        (defaults-test--answering t
          (spacemacs/rename-current-buffer-file))))
    (should (equal (buffer-name) "defaults-free"))
    (should (get-buffer "defaults-taken"))))

;; Files: deleting

(ert-deftest defaults-delete-current-buffer-file-asks ()
  (defaults-test--in-directory dir
    (let* ((file (defaults-test--file (concat dir "a.txt")))
           (buffer (find-file-noselect file)))
      (switch-to-buffer buffer)
      (defaults-test--answering nil
        (spacemacs/delete-current-buffer-file))
      (should (file-exists-p file))
      (should (buffer-live-p buffer))
      (defaults-test--answering t
        (defaults-test--leader "f d"))
      (should-not (file-exists-p file))
      (should (equal defaults-test--trashed (list file)))
      (should-not (buffer-live-p buffer)))))

(ert-deftest defaults-delete-current-buffer-file-without-asking ()
  "The prefix argument, and SPC f D once the legacy prompt is off."
  (defaults-test--in-directory dir
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (&rest _) (error "Should not ask"))))
      (dolist (delete (list (lambda () (spacemacs/delete-current-buffer-file '(4)))
                            (lambda ()
                              (let (spacemacs-keep-legacy-current-buffer-delete-bindings)
                                (defaults-test--leader "f D")))))
        (let* ((file (defaults-test--file (concat dir "a.txt")))
               (buffer (find-file-noselect file)))
          (switch-to-buffer buffer)
          (funcall delete)
          (should-not (file-exists-p file))
          (should-not (buffer-live-p buffer)))))))

(ert-deftest defaults-delete-current-buffer-file-yes-still-asks-by-default ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "a.txt")))
          (spacemacs-keep-legacy-current-buffer-delete-bindings t))
      (switch-to-buffer (find-file-noselect file))
      (cl-letf (((symbol-function 'display-warning) #'ignore))
        (defaults-test--answering nil
          (spacemacs/delete-current-buffer-file-yes)))
      (should (file-exists-p file)))))

(ert-deftest defaults-delete-file-removes-file-and-buffer ()
  (defaults-test--in-directory dir
    (let* ((file (defaults-test--file (concat dir "a.txt")))
           (other (defaults-test--file (concat dir "b.txt")))
           (buffer (find-file-noselect file)))
      (defaults-test--answering nil
        (spacemacs/delete-file-confirm other)
        (spacemacs/delete-file-confirm file))
      (should (file-exists-p other))
      (should (file-exists-p file))
      (should (buffer-live-p buffer))
      (spacemacs/delete-file file)
      (should-not (file-exists-p file))
      (should-not (buffer-live-p buffer)))))

(ert-deftest defaults-renaming-and-deleting-refreshes-the-project ()
  (defaults-test--in-directory dir
    (let ((a (concat dir "a"))
          (b (concat dir "b")))
      (dolist (defaults-test--in-project (list nil dir))
        (dolist (change
                 (list (lambda () (spacemacs/rename-file a b))
                       (lambda () (spacemacs/delete-file a))
                       (lambda ()
                         (switch-to-buffer (find-file-noselect a))
                         (cl-letf (((symbol-function 'read-file-name)
                                    (lambda (&rest _) b)))
                           (spacemacs/rename-current-buffer-file)))
                       (lambda ()
                         (switch-to-buffer (find-file-noselect a))
                         (spacemacs/delete-current-buffer-file '(4)))))
          (setq defaults-test--invalidated 0)
          (defaults-test--file a)
          (funcall change)
          (should (= defaults-test--invalidated
                     (if defaults-test--in-project 1 0)))
          (when (get-file-buffer b) (kill-buffer (get-file-buffer b)))
          (when (file-exists-p b) (delete-file b)))))))

;; Files: copying paths

(ert-deftest defaults-delete-file-takes-a-relative-name ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "one/a.txt")))
          (other (defaults-test--file (concat dir "two/a.txt"))))
      ;; Killing the visiting buffer shows one in another directory.
      (switch-to-buffer (get-buffer-create "defaults-other"))
      (setq default-directory (concat dir "two/"))
      (find-file file)
      (spacemacs/delete-file "a.txt")
      (should-not (file-exists-p file))
      (should (file-exists-p other)))))

(ert-deftest defaults-delete-file-keeps-the-buffer-on-failure ()
  (defaults-test--in-directory dir
    (let ((buffer (find-file-noselect (defaults-test--file (concat dir "a.txt")))))
      (cl-letf (((symbol-function 'delete-file)
                 (lambda (&rest _) (signal 'file-error '("Permission denied")))))
        (should-error (spacemacs/delete-file (buffer-file-name buffer))
                      :type 'file-error))
      (should (buffer-live-p buffer)))))

(ert-deftest defaults-copy-file-path-commands ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "real/name.el.txt")
                                     "one\ntwo\n")))
      (make-symbolic-link (concat dir "real") (concat dir "link"))
      (switch-to-buffer (find-file-noselect (concat dir "link/name.el.txt")))
      (fundamental-mode)
      (goto-char (point-min))
      (forward-line 1)
      (forward-char 2)
      (cl-flet ((copy (keys) (defaults-test--leader keys) (current-kill 0)))
        (should (equal (copy "f y y") file))
        (should (equal (copy "f y d")
                       (concat dir "real/")))
        (should (equal (copy "f y n") "name.el.txt"))
        (should (equal (copy "f y N") "name.el"))
        (should (equal (copy "f y l")
                       (concat file ":2")))
        (let ((column-number-indicator-zero-based t))
          (should (equal (copy "f y c")
                         (concat file ":2:2"))))
        (let ((column-number-indicator-zero-based nil))
          (should (equal (copy "f y c")
                         (concat file ":2:3"))))
        (should (equal (copy "f y b") "name.el.txt"))))))

(ert-deftest defaults-copy-file-path-outside-a-file ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "a.txt"))))
      (switch-to-buffer (get-buffer-create "defaults-plain"))
      (dolist (command '(spacemacs/copy-file-path
                         spacemacs/copy-file-name
                         spacemacs/copy-file-name-base
                         spacemacs/copy-file-path-with-line
                         spacemacs/copy-file-path-with-line-column))
        (should-error (funcall command) :type 'user-error))
      (should-not kill-ring)
      ;; In Dired, the file under the cursor.
      (switch-to-buffer (dired-noselect dir))
      (dired-goto-file file)
      (spacemacs/copy-file-path)
      (should (equal (current-kill 0) file)))))

;; Files: saving, encoding, opening

(ert-deftest defaults-save-as-writes-and-visits-as-asked ()
  (defaults-test--in-directory dir
    (switch-to-buffer (get-buffer-create "defaults-source"))
    (insert "one\ntwo\n")
    (let ((kept (concat dir "new/dir/kept")))
      ;; As typed by the user, answering "Don't open".
      (funcall-interactively #'spacemacs/save-as kept nil)
      (should (equal (defaults-test--contents kept) "one\ntwo\n"))
      (should-not (get-file-buffer kept))
      (should (equal (buffer-name) "defaults-source")))
    (spacemacs/save-as (concat dir "other") :other)
    (should (equal (buffer-name) "other"))
    (should (equal (sort (defaults-test--shown) #'string<)
                   '("defaults-source" "other")))
    (delete-other-windows)
    (switch-to-buffer "defaults-source")
    (spacemacs/save-as (concat dir "here") :current)
    (should (equal (defaults-test--shown) '("here")))))

(ert-deftest defaults-save-as-asks-where-to-open-the-file ()
  (defaults-test--in-directory dir
    (let ((file (concat dir "copy")))
      ;; (SETTING ANSWER WINDOWS), without an answer it must not ask.
      (dolist (case '((ask "Current window" ("copy"))
                      (ask "Other window" ("copy" "defaults-source"))
                      (ask "Don't open" ("defaults-source"))
                      (:current nil ("copy"))
                      (nil nil ("defaults-source"))))
        (pcase-let ((`(,spacemacs-save-as-visit-action ,answer ,windows) case))
          (delete-other-windows)
          (switch-to-buffer (get-buffer-create "defaults-source"))
          (erase-buffer)
          (insert (format "%s" case))
          (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) file))
                    ((symbol-function 'completing-read)
                     (lambda (_prompt choices &rest _)
                       (should (member answer choices))
                       answer)))
            (defaults-test--leader "f c"))
          (should (equal (defaults-test--contents file) (format "%s" case)))
          (should (equal (defaults-test--shown) windows))
          (when (get-file-buffer file)
            (kill-buffer (get-file-buffer file)))
          (delete-file file))))))

(ert-deftest defaults-save-as-writes-only-the-region ()
  (defaults-test--in-directory dir
    (switch-to-buffer (get-buffer-create "defaults-source"))
    (insert "one\ntwo\n")
    (goto-char 5)
    (let ((transient-mark-mode t))
      (push-mark (point-max) t t)
      (funcall-interactively #'spacemacs/save-as (concat dir "part") nil))
    (should (equal (defaults-test--contents (concat dir "part")) "two\n"))))

(ert-deftest defaults-line-ending-conversion-reaches-the-file ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "a.txt"))))
      (switch-to-buffer (find-file-noselect file))
      (cl-flet ((saved ()
                  (let ((inhibit-message t))
                    (set-buffer-modified-p t)
                    (save-buffer))
                  (with-temp-buffer
                    (insert-file-contents-literally file)
                    (buffer-string))))
        (spacemacs/unix2dos)
        (should (equal (saved) "one\r\ntwo\r\n"))
        (spacemacs/dos2unix)
        (should (equal (saved) "one\ntwo\n"))))))

(ert-deftest defaults-large-files-can-be-opened-literally ()
  (defaults-test--in-directory dir
    (let* ((dotspacemacs-large-file-size 1)
           (text (concat ";; " (make-string (* 1024 1024) ?x) "\n"))
           (large (defaults-test--file (concat dir "large.el") text))
           (kept (defaults-test--file (concat dir "kept.el") text))
           (small (defaults-test--file (concat dir "small.el") ";; x\n")))
      (defaults-test--answering t
        (with-current-buffer (find-file-noselect small)
          (should (eq major-mode 'emacs-lisp-mode))
          (should-not buffer-read-only))
        (with-current-buffer (find-file-noselect large)
          (should (eq major-mode 'fundamental-mode))
          (should buffer-read-only)
          (should (eq buffer-undo-list t)))
        (let ((spacemacs-large-file-modes-list '(emacs-lisp-mode)))
          (with-current-buffer (find-file-noselect kept)
            (should (eq major-mode 'emacs-lisp-mode))
            (should-not buffer-read-only)))))))

(ert-deftest defaults-sudo-edit-opens-the-file-as-root ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "a.txt")))
          opened)
      (switch-to-buffer (find-file-noselect file))
      (cl-letf (((symbol-function 'find-file)
                 (lambda (name &rest _) (setq opened name))))
        (spacemacs/sudo-edit)
        (should (equal opened (concat "/sudo:root@localhost:" file)))
        ;; A remote file keeps its host as the first hop.
        (cl-letf (((symbol-function 'read-file-name)
                   (lambda (&rest _) "/ssh:me@host:/etc/hosts")))
          (spacemacs/sudo-edit '(4)))
        (should (equal opened "/ssh:me@host|sudo:root@host:/etc/hosts"))))))

(ert-deftest defaults-open-in-external-app ()
  (defaults-test--in-directory dir
    (let* ((file (defaults-test--file (concat dir "a.txt")))
           (dired (dired-noselect dir))
           run)
      (cl-letf (((symbol-function 'call-process)
                 (lambda (program &optional _in _out _display &rest args)
                   (setq run (cons program args))
                   0))
                ((symbol-function 'start-process)
                 (lambda (_name _buffer program &rest args)
                   (setq run (cons program args)))))
        (switch-to-buffer (find-file-noselect file))
        (dolist (system '((darwin . "open") (gnu/linux . "xdg-open")))
          (let ((system-type (car system)))
            (spacemacs/open-file-or-directory-in-external-app nil)
            (should (equal run (list (cdr system) file)))
            (spacemacs/open-file-or-directory-in-external-app '(4))
            (should (equal run (list (cdr system) dir)))))
        ;; In Dired, the file under the cursor.
        (switch-to-buffer dired)
        (dired-goto-file file)
        (let ((system-type 'darwin))
          (spacemacs/open-file-or-directory-in-external-app nil))
        (should (equal run (list "open" file)))
        (setq run nil)
        (switch-to-buffer (get-buffer-create "defaults-plain"))
        (spacemacs/open-file-or-directory-in-external-app nil)
        (should-not run)))))

;; Buffers

(ert-deftest defaults-useful-buffers ()
  (defaults-test--in-directory _dir
    (let ((spacemacs-useless-buffers-regexp '("\\*defaults-"))
          (spacemacs-useful-buffers-regexp '("\\*defaults-keep\\*")))
      (should (spacemacs/useful-buffer-p (get-buffer-create "defaults-text")))
      (should (spacemacs/useful-buffer-p (get-buffer-create "*defaults-keep*")))
      (should (spacemacs/useless-buffer-p (get-buffer-create "*defaults-log*")))
      ;; REPLs are always useful.
      (with-current-buffer (get-buffer-create "*defaults-repl*")
        (comint-mode)
        (should (spacemacs/useful-buffer-p (current-buffer)))))))

(ert-deftest defaults-switching-buffers-skips-the-useless-ones ()
  (defaults-test--in-directory _dir
    (let ((spacemacs-useless-buffers-regexp '("\\*defaults-"))
          (spacemacs-useful-buffers-regexp nil))
      ;; The frame of batch Emacs is older than the setting for new ones.
      (set-frame-parameter nil 'buffer-predicate
                           (alist-get 'buffer-predicate default-frame-alist))
      (dolist (name '("defaults-a" "*defaults-log*" "defaults-b"))
        (switch-to-buffer (get-buffer-create name)))
      (should (equal (buffer-name (other-buffer)) "defaults-a"))
      (defaults-test--leader "b p")
      (should (equal (buffer-name) "defaults-a")))))

(ert-deftest defaults-whole-buffer-commands ()
  (defaults-test--in-directory _dir
    (switch-to-buffer (get-buffer-create "defaults-a"))
    (insert "one\ntwo\n")
    (goto-char 5)
    (defaults-test--leader "b Y")
    (should (equal (current-kill 0) "one\ntwo\n"))
    (should (equal (buffer-string) "one\ntwo\n"))
    (switch-to-buffer (get-buffer-create "defaults-b"))
    (insert "old")
    (defaults-test--leader "b P")
    (should (equal (buffer-string) "one\ntwo\n"))
    (defaults-test--answering nil (defaults-test--leader "b e"))
    (should (equal (buffer-string) "one\ntwo\n"))
    (defaults-test--answering t (defaults-test--leader "b e"))
    (should (equal (buffer-string) ""))))

(ert-deftest defaults-messages-and-dotfile-keys ()
  (defaults-test--in-directory _dir
    (message "defaults-test message")
    (defaults-test--leader "b m")
    (should (eq (window-buffer) (messages-buffer)))
    (with-current-buffer (messages-buffer)
      (should (= (window-point) (point-max)))
      (should (eq evil-state 'normal)))
    (defaults-test--leader "f e d")
    (should (file-equal-p buffer-file-name (dotspacemacs/location)))))

(ert-deftest defaults-new-empty-buffer ()
  (defaults-test--in-directory _dir
    (switch-to-buffer (get-buffer-create "defaults-start"))
    (let ((dotspacemacs-new-empty-buffer-major-mode 'emacs-lisp-mode))
      (spacemacs/new-empty-buffer))
    (should (string-prefix-p "untitled" (buffer-name)))
    (should (eq major-mode 'emacs-lisp-mode))
    (should buffer-offer-save)
    (should (= (count-windows) 1))
    ;; Killing it with text in it offers to save it first.
    (insert "text")
    (let (saved)
      (cl-letf (((symbol-function 'save-buffer)
                 (lambda (&rest _) (setq saved t))))
        (defaults-test--answering nil
          (kill-buffer)))
      (should saved))))

(ert-deftest defaults-new-empty-buffer-in-a-split ()
  (defaults-test--in-directory _dir
    (dolist (case '((spacemacs/new-empty-buffer-left left)
                    (spacemacs/new-empty-buffer-right right)
                    (spacemacs/new-empty-buffer-above above)
                    (spacemacs/new-empty-buffer-below below)))
      (delete-other-windows)
      (switch-to-buffer (get-buffer-create "defaults-start"))
      (funcall (car case))
      (should (string-prefix-p "untitled" (buffer-name)))
      (should (= (count-windows) 2))
      (let ((start (get-buffer-window "defaults-start")))
        (should (eq (window-in-direction
                     (pcase (cadr case)
                       ('left 'right) ('right 'left)
                       ('above 'below) ('below 'above)))
                    start))))))

(ert-deftest defaults-kill-other-buffers-asks-and-keeps-this-one ()
  (defaults-test--in-directory _dir
    ;; Without layouts, so that the whole buffer list is concerned.
    (let ((persp-mode nil)
          killed)
      (defaults-test--windows "defaults-a" "defaults-b")
      (cl-letf (((symbol-function 'kill-buffer)
                 (lambda (buffer)
                   ;; Emacs kills temporary buffers of its own meanwhile.
                   (unless (string-prefix-p " " (buffer-name buffer))
                     (push (buffer-name buffer) killed)))))
        (defaults-test--answering nil
          (spacemacs/kill-other-buffers))
        (should-not killed)
        (should (= (count-windows) 2))
        (defaults-test--answering t
          (spacemacs/kill-other-buffers '(4))))
      (should (member "defaults-b" killed))
      (should-not (member "defaults-a" killed))
      (should (= (count-windows) 1)))))

(ert-deftest defaults-kill-matching-buffers-rudely ()
  (defaults-test--in-directory _dir
    (dolist (name '("defaults-kill-1" "defaults-kill-2" " defaults-kill-3"
                    "defaults-keep"))
      (with-current-buffer (get-buffer-create name)
        (insert "unsaved")))
    (should (= (spacemacs/rudekill-matching-buffers "defaults-kill") 2))
    (should (get-buffer " defaults-kill-3"))
    (should (get-buffer "defaults-keep"))
    (should (= (spacemacs/rudekill-matching-buffers "defaults-kill" t) 1))
    (should-not (get-buffer " defaults-kill-3"))))

(ert-deftest defaults-reopen-killed-buffer ()
  (defaults-test--in-directory dir
    (let ((a (defaults-test--file (concat dir "a")))
          (b (defaults-test--file (concat dir "b"))))
      (kill-buffer (find-file-noselect a))
      (kill-buffer (find-file-noselect b))
      (kill-buffer (get-buffer-create "defaults-plain"))
      (spacemacs/reopen-killed-buffer)
      (should (equal buffer-file-name b))
      (spacemacs/reopen-killed-buffer)
      (should (equal buffer-file-name a)))))

(ert-deftest defaults-scratch-buffer-gets-the-configured-mode ()
  (defaults-test--in-directory _dir
    (when (get-buffer "*scratch*")
      (with-current-buffer "*scratch*"
        (remove-hook 'kill-buffer-hook #'spacemacs//confirm-kill-buffer t)
        (set-buffer-modified-p nil))
      (kill-buffer "*scratch*"))
    (switch-to-buffer (get-buffer-create "defaults-start"))
    (let* ((ran 0)
           (dotspacemacs-scratch-mode 'emacs-lisp-mode)
           (spacemacs-scratch-mode-hook (list (lambda () (cl-incf ran)))))
      (defaults-test--leader "b s")
      (should (equal (buffer-name) "*scratch*"))
      (should (eq major-mode 'emacs-lisp-mode))
      ;; With an argument, in another window; the mode is not run again.
      (switch-to-buffer "defaults-start")
      (spacemacs/switch-to-scratch-buffer '(4))
      (should (= (count-windows) 2))
      (should (equal (buffer-name) "*scratch*"))
      (should (= ran 1))
      ;; Killing it with text in it offers to save it first.
      (insert "text")
      (let (saved)
        (cl-letf (((symbol-function 'save-buffer)
                   (lambda (&rest _) (setq saved t))))
          (defaults-test--answering nil
            (kill-buffer)))
        (should saved)))))

;; Windows

(ert-deftest defaults-toggle-maximize-window-restores-the-layout ()
  (defaults-test--in-directory _dir
    (dolist (keep '(t nil))
      (let ((dotspacemacs-maximize-window-keep-side-windows keep))
        (defaults-test--windows "defaults-a" "defaults-b")
        (display-buffer-in-side-window (get-buffer-create "defaults-side")
                                       '((side . bottom)))
        (defaults-test--leader "w m")
        (should (equal (defaults-test--shown)
                       (if keep
                           '("defaults-a" "defaults-side")
                         '("defaults-a"))))
        (spacemacs/toggle-maximize-window)
        (should (equal (defaults-test--shown)
                       '("defaults-a" "defaults-b" "defaults-side")))
        (let ((ignore-window-parameters t))
          (delete-other-windows))))))

(ert-deftest defaults-maximize-in-one-direction ()
  (defaults-test--in-directory _dir
    (dolist (case '(("w _"
                     ("defaults-a" "defaults-below"))
                    ("w |"
                     ("defaults-a" "defaults-right"))))
      (delete-other-windows)
      (switch-to-buffer (get-buffer-create "defaults-a"))
      (let ((below (split-window nil nil 'below))
            (right (split-window nil nil 'right)))
        (set-window-buffer below (get-buffer-create "defaults-below"))
        (set-window-buffer right (get-buffer-create "defaults-right")))
      (defaults-test--leader (car case))
      (should (equal (sort (defaults-test--shown) #'string<) (cadr case))))))

(ert-deftest defaults-swap-and-rotate-windows ()
  (defaults-test--in-directory _dir
    (defaults-test--windows "defaults-a" "defaults-b" "defaults-c")
    (spacemacs/swap-windows (selected-window) (next-window))
    (should (equal (defaults-test--layout)
                   '("defaults-b" "defaults-a" "defaults-c")))
    (defaults-test--windows "defaults-a" "defaults-b" "defaults-c")
    (spacemacs/rotate-windows-forward 1)
    (should (equal (defaults-test--layout)
                   '("defaults-c" "defaults-a" "defaults-b")))
    (defaults-test--windows "defaults-a" "defaults-b" "defaults-c")
    (spacemacs/rotate-windows-backward 1)
    (should (equal (defaults-test--layout)
                   '("defaults-b" "defaults-c" "defaults-a")))
    ;; A dedicated window keeps its buffer.
    (defaults-test--windows "defaults-a" "defaults-b" "defaults-c")
    (spacemacs/toggle-current-window-dedication)
    (should (window-dedicated-p))
    (spacemacs/rotate-windows-forward 1)
    (should (equal (defaults-test--layout)
                   '("defaults-a" "defaults-c" "defaults-b")))
    (spacemacs/toggle-current-window-dedication)
    (should-not (window-dedicated-p))))

(ert-deftest defaults-window-layout-toggle ()
  (defaults-test--in-directory _dir
    (defaults-test--windows "defaults-a" "defaults-b")
    (spacemacs/window-layout-toggle)
    (should (window-in-direction 'below))
    (should-not (window-in-direction 'right))
    (spacemacs/window-layout-toggle)
    (should (window-in-direction 'right))
    (should-not (window-in-direction 'below))
    (should (equal (defaults-test--shown) '("defaults-a" "defaults-b")))
    (defaults-test--windows "defaults-a" "defaults-b" "defaults-c")
    (should-error (spacemacs/window-layout-toggle))))

(ert-deftest defaults-move-and-swap-buffers-by-window-number ()
  (defaults-test--in-directory _dir
    (cl-letf (((symbol-function 'winum--ignore-window-p) ; all, in batch mode
               #'ignore))
      (cl-flet ((start ()
                  (defaults-test--windows "defaults-a" "defaults-b")
                  (winum--update))
                ;; What a window shows after its buffer left depends on history.
                (left () (car (defaults-test--layout)))
                (right () (cadr (defaults-test--layout))))
        ;; Move, and follow the buffer.
        (start)
        (buffer-to-window-2)
        (should-not (equal (left) "defaults-a"))
        (should (equal (right) "defaults-a"))
        (should (equal (buffer-name (window-buffer)) "defaults-a"))
        ;; Move, and stay.
        (start)
        (move-buffer-window-no-follow-2)
        (should (equal (right) "defaults-a"))
        (should-not (equal (buffer-name (window-buffer)) "defaults-a"))
        (start)
        (swap-buffer-window-no-follow-2)
        (should (equal (defaults-test--layout) '("defaults-b" "defaults-a")))
        (should (equal (buffer-name (window-buffer)) "defaults-b"))
        (start)
        (buffer-to-window-2 '(4))
        (should (equal (defaults-test--layout) '("defaults-b" "defaults-a")))
        (should (equal (buffer-name (window-buffer)) "defaults-a"))
        ;; No such window.
        (start)
        (buffer-to-window-5)
        (should (equal (defaults-test--layout)
                       '("defaults-a" "defaults-b")))))))

(ert-deftest defaults-window-split-layouts ()
  (defaults-test--in-directory _dir
    (let ((spacemacs-window-split-ignore-prefixes nil)
          (spacemacs-window-split-delete-function
           'spacemacs/window-split-default-delete))
      (dolist (name '("defaults-d" "defaults-c" "defaults-b" "defaults-a"))
        (switch-to-buffer (get-buffer-create name)))
      (spacemacs/window-split-grid)
      (should (= (count-windows) 4))
      (should (equal (sort (defaults-test--shown) #'string<)
                     '("defaults-a" "defaults-b" "defaults-c" "defaults-d")))
      (should (window-in-direction 'right))
      (should (window-in-direction 'below))
      ;; The current buffer, then the most recent ones.
      (spacemacs/window-split-triple-columns)
      (should (equal (defaults-test--layout)
                     '("defaults-a" "defaults-b" "defaults-c")))
      (should-not (window-in-direction 'below))
      (spacemacs/window-split-double-columns)
      (should (equal (defaults-test--layout) '("defaults-a" "defaults-b")))
      (should (window-in-direction 'right))
      (spacemacs/window-split-single-column)
      (should (equal (defaults-test--shown) '("defaults-a"))))))

(ert-deftest defaults-window-split-keeps-ignored-windows ()
  (defaults-test--in-directory _dir
    (let ((spacemacs-window-split-ignore-prefixes '("defaults-tree"))
          (spacemacs-window-split-delete-function
           'spacemacs/window-split-default-delete))
      (defaults-test--windows "defaults-a" "defaults-tree" "defaults-b")
      (spacemacs/window-split-single-column)
      (should (equal (defaults-test--shown) '("defaults-a" "defaults-tree")))
      ;; A prefix argument removes them too.
      (spacemacs/window-split-single-column t)
      (should (equal (defaults-test--shown) '("defaults-a"))))))

(ert-deftest defaults-find-file-in-a-split ()
  (defaults-test--in-directory dir
    (let ((file (defaults-test--file (concat dir "a.txt"))))
      (dolist (case '((spacemacs/find-file-vsplit left)
                      (spacemacs/find-file-split above)))
        (delete-other-windows)
        (switch-to-buffer (get-buffer-create "defaults-start"))
        (funcall (car case) file)
        (should (equal (buffer-file-name (window-buffer)) file))
        (should (= (count-windows) 2))
        (should (eq (window-in-direction (cadr case))
                    (get-buffer-window "defaults-start")))))))

(ert-deftest defaults-show-and-hide-the-compilation-window ()
  (defaults-test--in-directory _dir
    (let ((next-error-last-buffer (get-buffer-create "defaults-compilation")))
      (switch-to-buffer (get-buffer-create "defaults-a"))
      (spacemacs/show-hide-compilation-window)
      (should (get-buffer-window "defaults-compilation"))
      (spacemacs/show-hide-compilation-window)
      (should-not (get-buffer-window "defaults-compilation")))
    (let (next-error-last-buffer)
      (should-error (spacemacs/switch-to-compilation-buffer)
                    :type 'user-error))))

;;; spacemacs-defaults-files-utest.el ends here
