;;; shell-scripts-utest.el --- Unit tests for the shell-scripts layer -*- lexical-binding: t -*-
;;
;; Copyright (c) 2026 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.
;;
;; License: GPLv3

;; Runs in a started Spacemacs, see init.el.  No shell tool is run.
(require 'cl-lib)
(require 'ert)

(load (expand-file-name "../../../../layers/+tools/lsp/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(defvar lsp-navigation 'both)
(defvar sh-shell-file)

(defmacro shell-scripts-test--with-file (name &rest body)
  "Visit a new file NAME and run BODY in its buffer."
  (declare (indent 1))
  `(let ((dir (make-temp-file "shell-scripts-utest" t)))
     (unwind-protect
         (save-window-excursion
           (find-file (expand-file-name ,name dir))
           (unwind-protect (progn ,@body)
             (set-buffer-modified-p nil)
             (kill-buffer)))
       (delete-directory dir t))))

;; Before a test loads shfmt.
(defconst shell-scripts-test--first-format-key
  (shell-scripts-test--with-file "a.sh" (key-binding (kbd "M-m m ="))))

(defun shell-scripts-test--keys (mode &rest functions)
  "Return the (KEY . COMMAND) pairs which FUNCTIONS bind for MODE.
They may also bind them when the first script opens."
  (let (sh-mode-hook ; only what FUNCTIONS add
        keys)
    (cl-flet ((record (for &rest bindings)
                (when (eq for mode)
                  (cl-loop for (key command) on bindings by #'cddr
                           do (push (cons (if (stringp key) (key-description (kbd key)) key)
                                          command)
                                    keys)))))
      (cl-letf (((symbol-function 'spacemacs/set-leader-keys-for-major-mode) #'record)
                ((symbol-function 'spacemacs/set-leader-keys-for-minor-mode) #'record)
                ((symbol-function 'spacemacs/set-leader-keys) #'ignore)
                ((symbol-function 'lsp-deferred) #'ignore))
        (mapc #'funcall functions)
        (shell-scripts-test--with-file "a.sh")))
    keys))

(ert-deftest test-shell-scripts-lsp-and-bashate-only-for-sh-and-bash ()
  (pcase-dolist (`(,shell . ,supported) '((bash . t) (sh . t) (zsh . nil)))
    (with-temp-buffer
      (setq-local sh-shell shell)
      (let ((shell-scripts-backend 'lsp)
            flycheck-disabled-checkers
            started)
        (cl-letf (((symbol-function 'lsp-deferred) (lambda () (setq started t)))
                  ((symbol-function 'flycheck-bashate-setup) #'ignore))
          (spacemacs//shell-scripts-setup-backend)
          (spacemacs//shell-scripts-setup-bashate))
        (should (eq started supported))
        (should (eq (not (memq 'bashate flycheck-disabled-checkers)) supported))))))

(ert-deftest shell-scripts-zsh-files-are-zsh-without-lsp-or-bashate ()
  (let ((shell-scripts-backend 'lsp)
        (sh-shell-file "/bin/bash")
        started)
    (cl-letf (((symbol-function 'lsp-deferred)
               (lambda () (push sh-shell started))))
      (dolist (name '("a.zsh" ".zshrc" ".zshenv" ".zprofile" "zprofile"
                      "zlogin" "zlogout" "zpreztorc" "zshrc" "zshenv"))
        (shell-scripts-test--with-file name
          (should (eq major-mode 'sh-mode))
          (should (eq sh-shell 'zsh))
          (should (memq 'bashate flycheck-disabled-checkers))))
      (should-not started)
      (shell-scripts-test--with-file "a.sh"
        (should-not (memq 'bashate flycheck-disabled-checkers)))
      (should (equal started '(sh))))))

(ert-deftest shell-scripts-bashate-runs-after-the-other-checkers ()
  (require 'flycheck)
  (pcase-dolist (`(,shell ,missing . ,checkers)
                 '(("bash" nil sh-bash sh-shellcheck bashate)
                   ("sh" nil sh-posix-dash sh-shellcheck bashate)
                   ("sh" ("dash") sh-posix-bash sh-shellcheck bashate)
                   ("sh" ("shellcheck") sh-posix-dash bashate)
                   ("bash" ("bash" "shellcheck") bashate)
                   ("bash" ("bashate") sh-bash sh-shellcheck)))
    (shell-scripts-test--with-file "a.sh"
      (sh-set-shell shell)
      (let* ((flycheck-executable-find
              (lambda (name) (unless (member name missing) name)))
             (checker (flycheck-get-checker-for-buffer))
             used)
        (while checker
          (push checker used)
          (setq checker (flycheck-get-next-checker-for-buffer checker)))
        (should (equal (list shell missing (nreverse used))
                       (list shell missing checkers)))))))

(ert-deftest shell-scripts-names-ending-like-a-runcom-keep-their-shell ()
  (let ((sh-shell-file "/bin/bash"))
    (dolist (name '("setup-zlogin" "my-zprofile"))
      (shell-scripts-test--with-file name
        (insert "#!/bin/bash\n")
        (sh-mode)
        (should (eq sh-shell 'bash))))))

(ert-deftest shell-scripts-prezto-runcoms-open-in-sh-mode ()
  (dolist (name '("zpreztorc" "zlogin" "zlogout" "zprofile" "zshenv" "zshrc"))
    (shell-scripts-test--with-file name
      (should (equal (list name major-mode) (list name 'sh-mode))))))

(ert-deftest shell-scripts-company-backends-and-checking-per-mode ()
  (shell-scripts-test--with-file "a.sh"
    (should (equal (car company-backends) '(company-shell company-shell-env)))
    (should (memq major-mode flycheck-global-modes)))
  (shell-scripts-test--with-file "a.fish"
    (should (eq major-mode 'fish-mode))
    (should (equal (car company-backends)
                   '(company-shell company-shell-env company-fish-shell))))
  (let ((shell-scripts-backend 'lsp)
        (company-backends-sh-mode-raw spacemacs-default-company-backends)
        (company-backends-sh-mode nil))
    (shell-scripts/post-init-company)
    (cl-letf (((symbol-function 'lsp-deferred) #'ignore))
      (shell-scripts-test--with-file "a.sh"
        (should (eq (car company-backends) 'company-capf))))))

(ert-deftest shell-scripts-saved-scripts-become-executable ()
  (dolist (case '((t "#!/bin/sh\n" t) (t "echo\n" nil) (nil "#!/bin/sh\n" nil)))
    (pcase-let ((`(,mark ,text ,executable) case))
      (let ((shell-scripts-mark-executable-after-save mark))
        (shell-scripts-test--with-file "a.sh"
          (insert text)
          (save-buffer)
          (should (eq (and (file-executable-p buffer-file-name) t) executable))))))
  ;; Only shell scripts.
  (shell-scripts-test--with-file "a.txt"
    (insert "#!/bin/sh\n")
    (save-buffer)
    (should-not (file-executable-p buffer-file-name))))

(ert-deftest shell-scripts-shebang-is-inserted-only-on-request ()
  (let ((answer (lambda (&rest _) t)))
    (cl-letf (((symbol-function 'y-or-n-p) answer))
      (shell-scripts-test--with-file "new.sh"
        (should (equal (buffer-string) ""))
        (spacemacs/insert-shebang)
        (should (equal (buffer-string) "#!/usr/bin/env bash\n")))
      ;; Loading the package must not turn on insertion for new files.
      (shell-scripts-test--with-file "other.sh"
        (should (equal (buffer-string) "")))
      (shell-scripts-test--with-file "old.sh"
        (insert "echo\n")
        (goto-char (point-max))
        (spacemacs/insert-shebang)
        (should (equal (buffer-string) "#!/usr/bin/env bash\necho\n"))
        (should (eobp))
        (spacemacs/insert-shebang)
        (should (equal (buffer-string) "#!/usr/bin/env bash\necho\n")))))
  (should (file-in-directory-p insert-shebang-track-ignored-filename
                               spacemacs-cache-directory)))

(ert-deftest shell-scripts-format-on-save-passes-the-arguments-to-shfmt ()
  (require 'shfmt)
  (shell-scripts-test--with-file "a.sh"
    (should-not (bound-and-true-p shfmt-on-save-mode)))
  (let* ((bin (make-temp-file "shell-scripts-shfmt" t))
         (shfmt (expand-file-name "shfmt" bin))
         (args (expand-file-name "args" bin))
         (hook (copy-sequence sh-mode-hook))
         (shell-scripts-format-on-save t)
         (shell-scripts-shfmt-args '("-i" "4"))
         (shfmt-arguments nil))
    (unwind-protect
        (progn
          (write-region (format "#!/bin/sh\necho \"$@\" >%s\necho formatted\n"
                                (shell-quote-argument args))
                        nil shfmt nil 'quiet)
          (set-file-modes shfmt #o700)
          (shell-scripts/init-shfmt)
          (let ((shfmt-command shfmt))
            (shell-scripts-test--with-file "a.sh"
              (insert "echo   a\n")
              (save-buffer)
              (should (equal (buffer-string) "formatted\n"))
              (with-temp-buffer
                (insert-file-contents args)
                (should (string-match-p "\\`--filename .*/a\\.sh -i 4\n\\'"
                                        (buffer-string)))))))
      (setq sh-mode-hook hook)
      (delete-directory bin t))))

(ert-deftest shell-scripts-keys-move-out-of-the-way-of-lsp ()
  (let ((keys (let (shell-scripts-backend)
                (shell-scripts-test--keys 'sh-mode #'shell-scripts/init-shfmt))))
    (should (eq (cdr (assoc "=" keys)) 'shfmt-buffer)))
  (let* ((shell-scripts-backend 'lsp)
         (keys (shell-scripts-test--keys 'sh-mode
                                         #'shell-scripts/init-sh-script
                                         #'shell-scripts/init-shfmt
                                         #'shell-scripts/init-insert-shebang))
         (lsp-keys (shell-scripts-test--keys 'lsp-mode #'spacemacs/lsp-bind-keys)))
    (should (eq (cdr (assoc "= =" keys)) 'shfmt-buffer))
    (should-not (assoc "=" keys))
    (should (assoc "= =" (shell-scripts-test--keys 'sh-mode #'shell-scripts/init-shfmt)))
    (should (assoc "= b" lsp-keys))
    (should-not (cl-intersection (remove "= =" (mapcar #'car keys))
                                 (cl-remove-if-not #'stringp (mapcar #'car lsp-keys))
                                 :test #'equal))))

(ert-deftest shell-scripts-keys-run-commands ()
  (should (eq shell-scripts-test--first-format-key 'shfmt-buffer))
  (should (eq (lookup-key spacemacs-default-map (kbd "i !")) 'spacemacs/insert-shebang))
  (shell-scripts-test--with-file "a.sh"
    (dolist (binding '(("\\" . sh-backslash-region)
                       ("i !" . spacemacs/insert-shebang)
                       ("i c" . sh-case)
                       ("i i" . sh-if)
                       ("i f" . sh-function)
                       ("i o" . sh-for)
                       ("i e" . sh-indexed-loop)
                       ("i w" . sh-while)
                       ("i r" . sh-repeat)
                       ("i s" . sh-select)
                       ("i u" . sh-until)
                       ("i g" . sh-while-getopts)
                       ("=" . shfmt-buffer)))
      (should (equal (cons (car binding) (key-binding (kbd (concat "M-m m " (car binding)))))
                     binding))
      (should (commandp (cdr binding))))))

(ert-deftest shell-scripts-org-runs-shell-blocks ()
  (require 'org)
  (should (cdr (assq 'shell org-babel-load-languages))))

(ert-deftest shell-scripts-backend-follows-the-lsp-layer ()
  "The lsp layer makes `lsp' the default, and `lsp' pulls in the lsp layer."
  (let ((dir (configuration-layer/get-layer-path 'shell-scripts))
        (backend shell-scripts-backend))
    (unwind-protect
        (dolist (used '(nil t))
          (let (declared)
            (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                       (lambda (_) used))
                      ((symbol-function 'configuration-layer/declare-layer-dependencies)
                       (lambda (layers) (setq declared layers))))
              (makunbound 'shell-scripts-backend)
              (load (concat dir "config.el") nil t)
              (should (eq shell-scripts-backend (if used 'lsp nil)))
              (load (concat dir "layers.el") nil t))
            (should (equal declared (and used '(lsp))))))
      (setq shell-scripts-backend backend))))
