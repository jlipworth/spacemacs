;;; compile.el --- Compile installed packages together with other Emacs processes -*- lexical-binding: t; -*-
;; Each process takes the next package of the list CI_COMPILE that nobody has taken.

(require 'package)
;; As in start.el: vterm asks whether to compile its module.
(dolist (ask '(y-or-n-p yes-or-no-p)) (advice-add ask :override #'ignore))
(setq package-user-dir (getenv "CI_COMPILE_DIR"))
(setq message-log-max t)
(package-activate-all)
(dolist (dir (with-temp-buffer (insert-file-contents (getenv "CI_COMPILE")) (split-string (buffer-string) "\n" t)))
  (when (condition-case nil
            (progn (make-directory (concat (getenv "CI_COMPILE") "." (file-name-nondirectory dir))) t)
          (file-already-exists nil))
    (package--compile (package-load-descriptor dir))))
;; For start.el, also what was not printed. Nothing of this if a package stops Emacs.
(princ "\nCI: all compiled\n")
(dolist (name '("*Warnings*" "*Messages*"))
  (when (get-buffer name) (princ (with-current-buffer name (buffer-string)))))
