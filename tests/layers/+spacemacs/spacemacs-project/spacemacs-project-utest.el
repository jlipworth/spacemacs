;;; spacemacs-project-utest.el --- spacemacs-project tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(defmacro project-test--with-project (root &rest body)
  "Run BODY with ROOT bound to a new project containing src/a.el."
  (declare (indent 1))
  `(let ((,root (file-name-as-directory
                 (file-truename (make-temp-file "project-test-" t))))
         (kill-ring (list "before"))
         kill-ring-yank-pointer
         interprogram-cut-function
         interprogram-paste-function)
     (unwind-protect
         (progn
           (write-region "" nil (expand-file-name ".projectile" ,root))
           (make-directory (expand-file-name "src" ,root))
           (write-region "one\ntwo\nthree\n" nil
                         (expand-file-name "src/a.el" ,root))
           ,@body)
       (dolist (buffer (buffer-list))
         (when (string-prefix-p ,root (file-truename
                                       (buffer-local-value 'default-directory
                                                           buffer)))
           (kill-buffer buffer)))
       (delete-directory ,root t))))

(defun project-test--copy (command)
  "Call COMMAND, or that of a leader key, and return what it copied."
  (call-interactively (if (stringp command)
                          (lookup-key spacemacs-default-map command)
                        command))
  (substring-no-properties (car kill-ring)))

(ert-deftest spacemacs-project-copies-paths-relative-to-the-project ()
  (project-test--with-project root
    (with-current-buffer (find-file-noselect (expand-file-name "src/a.el" root))
      (goto-char (point-min))
      (forward-line 1)
      (forward-char 2)
      (should (equal (project-test--copy "fyY") "src/a.el"))
      (should (equal (project-test--copy "fyD") "src/"))
      (should (equal (project-test--copy "fyL") "src/a.el:2"))
      (let ((column-number-indicator-zero-based t))
        (should (equal (project-test--copy "fyC") "src/a.el:2:2")))
      (let ((column-number-indicator-zero-based nil))
        (should (equal (project-test--copy "fyC") "src/a.el:2:3"))))))

(ert-deftest spacemacs-project-copies-the-real-path-through-a-symlink ()
  (project-test--with-project root
    (let ((link (make-temp-name (expand-file-name "project-test-link-"
                                                  temporary-file-directory))))
      (make-symbolic-link root link)
      (unwind-protect
          (with-current-buffer
              (find-file-noselect (expand-file-name "src/a.el" link))
            (should (equal (project-test--copy
                            #'spacemacs/projectile-copy-file-path)
                           "src/a.el")))
        (delete-file link)))))

(ert-deftest spacemacs-project-copies-paths-in-buffers-without-a-file ()
  (project-test--with-project root
    (with-current-buffer (dired-noselect (expand-file-name "src" root))
      ;; The file under the cursor.
      (dired-goto-file (expand-file-name "src/a.el" root))
      (should (equal (project-test--copy #'spacemacs/projectile-copy-file-path)
                     "src/a.el"))
      (should (equal (project-test--copy
                      #'spacemacs/projectile-copy-directory-path)
                     "src/")))
    ;; Like Magit: a directory, but no file.
    (with-temp-buffer
      (setq default-directory root
            list-buffers-directory (expand-file-name "src/" root))
      (should (equal (project-test--copy
                      #'spacemacs/projectile-copy-directory-path)
                     "src/")))
    (with-temp-buffer
      (setq default-directory root)
      (setq kill-ring (list "before"))
      (dolist (command '(spacemacs/projectile-copy-file-path
                         spacemacs/projectile-copy-directory-path
                         spacemacs/projectile-copy-file-path-with-line
                         spacemacs/projectile-copy-file-path-with-line-column))
        (should (equal (project-test--copy command) "before"))))))

;; Another test sets Projectile up again.
(defconst project-test--on-at-startup (bound-and-true-p projectile-mode))

(ert-deftest spacemacs-project-projectile-is-on-and-keeps-to-the-cache ()
  (should project-test--on-at-startup)
  (dolist (file (list projectile-cache-file projectile-known-projects-file
                      projectile-frecency-file))
    (should (file-in-directory-p file spacemacs-cache-directory))))

(ert-deftest spacemacs-project-avoids-the-find-of-windows ()
  (dolist (case '(("C:/tools/find.exe" alien)
                  ("C:\\Windows/system32/find.exe" native)))
    (let ((projectile-indexing-method 'native)
          (projectile-generic-command "default"))
      (cl-letf (((symbol-function 'spacemacs/system-is-mswindows) #'always)
                ((symbol-function 'executable-find)
                 (lambda (&rest _) (car case)))
                ((symbol-function 'file-in-directory-p)
                 (lambda (file dir) (string-prefix-p dir file))))
        (spacemacs-project/init-projectile))
      (should (eq projectile-indexing-method (cadr case))))))
