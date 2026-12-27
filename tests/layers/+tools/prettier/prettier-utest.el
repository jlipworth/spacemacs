;;; prettier-utest.el --- Unit tests for the prettier layer -*- lexical-binding: t; -*-

;; Needs a batch Emacs started with -Q, with `prettier-js' on `load-path'.
;; Neither prettier nor diff is run.
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "../../../../layers/+tools/prettier/" file)
                          (file-name-directory (or load-file-name buffer-file-name)))
        nil t))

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

(ert-deftest prettier-finds-a-biome-installed-above-the-configuration ()
  (let* ((root (file-name-as-directory (make-temp-file "prettier-utest" t)))
         (package (file-name-as-directory (expand-file-name "packages/a" root)))
         (bin (expand-file-name "node_modules/.bin/biome" root))
         (prettier-use-project-biome t)
         call)
    (unwind-protect
        (progn
          (make-directory package t)
          (make-directory (expand-file-name ".git" root))
          (make-directory (file-name-directory bin) t)
          (write-region "" nil bin nil 'quiet)
          (set-file-modes bin #o700)
          (write-region "{}" nil (expand-file-name ".biome.jsonc" package) nil 'quiet)
          (cl-letf (((symbol-function 'call-process)
                     (lambda (program &rest _)
                       (setq call (list program default-directory))
                       0)))
            (with-temp-buffer
              (setq buffer-file-name (expand-file-name "a.ts" package))
              (spacemacs//prettier-or-biome
               (lambda (&rest _) (error "Prettier ran")) nil "out" nil)
              (setq buffer-file-name nil)))
          (should (equal call (list bin package)))
          ;; A buffer without a file is left to prettier.
          (with-temp-buffer
            (let ((default-directory package))
              (should (eq (spacemacs//prettier-or-biome
                           (lambda (&rest _) 'prettier) nil "out" nil)
                          'prettier))))
          ;; So is a remote file, without looking for Biome over the network.
          (with-temp-buffer
            (setq buffer-file-name "/ssh:host.invalid:/a/a.ts")
            (unwind-protect
                (cl-letf (((symbol-function 'locate-dominating-file)
                           (lambda (&rest _) (error "Searched a remote directory"))))
                  (should (eq (spacemacs//prettier-or-biome
                               (lambda (&rest _) 'prettier) nil "out" nil)
                              'prettier)))
              (setq buffer-file-name nil))))
      (delete-directory root t))))

(ert-deftest prettier-format-key-loads-the-package-and-uses-biome ()
  "`SPC m = =' of a mode which another layer added formats with Biome."
  (let* ((root (file-name-as-directory (make-temp-file "prettier-utest" t)))
         (bin (expand-file-name "node_modules/.bin/biome" root))
         (prettier-use-project-biome t)
         (spacemacs--prettier-modes '(js-mode typescript-ts-mode))
         bindings)
    (cl-letf (((symbol-function 'spacemacs/set-leader-keys-for-major-mode)
               (lambda (mode key command) (push (list mode key command) bindings))))
      (prettier/init-prettier-js))
    (should (equal (reverse bindings)
                   '((js-mode "==" prettier-js)
                     (typescript-ts-mode "==" prettier-js))))
    (should-not (featurep 'prettier-js))
    (unwind-protect
        (progn
          (write-region "{}" nil (expand-file-name "biome.json" root) nil 'quiet)
          (make-directory (file-name-directory bin) t)
          (write-region "" nil bin nil 'quiet)
          (set-file-modes bin #o700)
          (cl-letf (((symbol-function 'executable-find) (lambda (program &rest _) program))
                    ;; Biome writes the formatted text to its output file.
                    ((symbol-function 'call-process)
                     (lambda (program in destination &rest _)
                       (should (equal program bin))
                       (should (equal (with-temp-buffer
                                        (insert-file-contents in)
                                        (buffer-string))
                                      "let a   =   1\n"))
                       (write-region "let a = 1;\n" nil (cadr (car destination)) nil 'quiet)
                       0))
                    ;; diff -n: replace line 1.
                    ((symbol-function 'call-process-region)
                     (lambda (_start _end _program _delete buffer &rest _)
                       (with-current-buffer buffer
                         (insert "d1 1\na1 1\nlet a = 1;\n"))
                       1)))
            (with-temp-buffer
              (setq buffer-file-name (expand-file-name "a.js" root))
              (insert "let a   =   1\n")
              (let ((inhibit-message t))
                (call-interactively (nth 2 (car bindings))))
              (should (equal (buffer-string) "let a = 1;\n"))
              (set-buffer-modified-p nil)
              (setq buffer-file-name nil))))
      (delete-directory root t))))
