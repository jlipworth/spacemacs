;;; prettier-utest.el --- Unit tests for the prettier layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch'; no packages are needed.
(require 'ert)

(load (expand-file-name "../../../../layers/+tools/prettier/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(defvar prettier-use-project-biome)

(ert-deftest prettier-uses-biome-only-in-biome-projects ()
  (let* ((root (file-name-as-directory (make-temp-file "prettier-utest" t)))
         (bin (expand-file-name "node_modules/.bin/biome" root))
         (output (expand-file-name "output" root))
         (prettier-use-project-biome t)
         (format (lambda ()
                   (with-temp-buffer
                     (setq buffer-file-name (expand-file-name "src/a.ts" root))
                     (prog1 (spacemacs//prettier-or-biome
                             (lambda (&rest _) 'prettier) nil output nil)
                       (setq buffer-file-name nil))))))
    (skip-unless (not (eq system-type 'windows-nt)))
    (unwind-protect
        (progn
          (make-directory (expand-file-name "src" root))
          (should (eq (funcall format) 'prettier))
          (write-region "{}" nil (expand-file-name "biome.json" root) nil 'quiet)
          (should-error (funcall format) :type 'user-error)
          (make-directory (file-name-directory bin) t)
          (write-region "#!/bin/sh\npwd -P\necho \"$@\"\n" nil bin nil 'quiet)
          (set-file-modes bin #o700)
          (let ((prettier-use-project-biome nil))
            (should (eq (funcall format) 'prettier)))
          (should (eql (funcall format) 0))
          (should (equal (with-temp-buffer
                           (insert-file-contents output)
                           (buffer-string))
                         (format "%s\nformat --stdin-file-path=%ssrc/a.ts\n"
                                 (directory-file-name (file-truename root))
                                 root)))
          ;; Don't run a program from outside the project.
          (make-directory (expand-file-name "src/.git" root))
          (should (eq (funcall format) 'prettier))
          (write-region "{}" nil (expand-file-name "src/biome.json" root) nil 'quiet)
          (should-error (funcall format) :type 'user-error)
          (make-directory (expand-file-name "src/node_modules/.bin" root) t)
          (make-symbolic-link bin (expand-file-name "src/node_modules/.bin/biome" root))
          (should-error (funcall format) :type 'user-error))
      (delete-directory root t))))
