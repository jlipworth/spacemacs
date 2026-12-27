;;; treemacs-utest.el --- Unit tests for the treemacs layer -*- lexical-binding: t; -*-

;; Run in an isolated `emacs -Q --batch'.  Treemacs itself is not needed.
(require 'cl-lib)
(require 'ert)

(defconst treemacs-test--layer-dir
  (expand-file-name "../../../../layers/+filetree/treemacs/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(require 'use-package)
(unless (fboundp 'spacemacs|spacebind)
  (defmacro spacemacs|spacebind (&rest _)))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name file treemacs-test--layer-dir) nil t))

(defvar ranger-override-dired)

(defun treemacs-test--toggle (package)
  "Evaluate the `:toggle' form of PACKAGE in `treemacs-packages'."
  (eval (plist-get (cdr (assq package treemacs-packages)) :toggle) t))

(ert-deftest treemacs-icons-dired-yields-to-dirvish ()
  (let ((treemacs-use-icons-dired t))
    (should (treemacs-test--toggle 'treemacs-icons-dired))
    (let ((ranger-override-dired 'ranger))
      (should (treemacs-test--toggle 'treemacs-icons-dired)))
    (let ((ranger-override-dired 'dirvish))
      (should-not (treemacs-test--toggle 'treemacs-icons-dired))))
  (let ((treemacs-use-icons-dired nil))
    (should-not (treemacs-test--toggle 'treemacs-icons-dired))))

(ert-deftest treemacs-persp-is-only-used-for-perspective-scope ()
  (let ((treemacs-use-scope-type 'Frames))
    (should-not (treemacs-test--toggle 'treemacs-persp)))
  (let ((treemacs-use-scope-type 'Perspectives))
    (should (treemacs-test--toggle 'treemacs-persp))))

(defun treemacs-test--project-toggle (first-result)
  "Run the project toggle, with FIRST-RESULT for the first attempt to add.
Return the arguments of all attempts and the last message."
  (let (calls messages)
    (cl-letf (((symbol-function 'treemacs-current-visibility) (lambda () 'none))
              ((symbol-function 'projectile-project-root) (lambda () "/w/app/"))
              ((symbol-function 'projectile-ensure-project) #'identity)
              ((symbol-function 'projectile-project-name) (lambda () "app"))
              ((symbol-function 'treemacs-current-workspace) (lambda () t))
              ((symbol-function 'treemacs-project->path) #'identity)
              ((symbol-function 'treemacs-select-window) #'ignore)
              ((symbol-function 'message)
               (lambda (&rest args) (push (apply #'format args) messages)))
              ((symbol-function 'treemacs-do-add-project-to-workspace)
               (lambda (&rest args)
                 (push args calls)
                 (if (cdr calls) '(success project) first-result))))
      (spacemacs/treemacs-project-toggle))
    (list (nreverse calls) (car messages))))

(ert-deftest treemacs-project-toggle-adds-projects-with-the-same-name ()
  (should (equal (treemacs-test--project-toggle '(success project))
                 '((("/w/app/" "app")) nil)))
  (should (equal (treemacs-test--project-toggle '(duplicate-project project))
                 '((("/w/app/" "app")) nil)))
  (should (equal (treemacs-test--project-toggle '(duplicate-name project))
                 '((("/w/app/" "app") ("/w/app/" "/w/app/")) nil))))

(ert-deftest treemacs-project-toggle-reports-a-nested-project ()
  (pcase-let ((`(,calls ,message)
               (treemacs-test--project-toggle '(includes-project "/w/app/sub"))))
    (should (= (length calls) 1))
    (should (string-match-p "/w/app/sub" message))))

(ert-deftest treemacs-collapse-dirs-survives-loading-treemacs ()
  (cl-letf (((symbol-function 'which-key-add-major-mode-key-based-replacements)
             #'ignore)
            (after-load-alist nil)
            (features features))
    (cl-progv '(treemacs-collapse-dirs) '(1)
      (treemacs/init-treemacs)
      (set 'treemacs-collapse-dirs 3)   ; what treemacs-async does
      (provide 'treemacs-async)
      (should (= (symbol-value 'treemacs-collapse-dirs) 1)))))

(ert-deftest treemacs-magit-loads-once-treemacs-and-magit-are-loaded ()
  (let ((after-load-alist nil)
        (features (cl-set-difference features '(treemacs magit treemacs-magit)))
        required)
    (cl-letf* ((require-function (symbol-function 'require))
               ((symbol-function 'require)
                (lambda (feature &rest args)
                  (if (eq feature 'treemacs-magit)
                      (push feature required)
                    (apply require-function feature args)))))
      (treemacs/init-treemacs-magit)
      (provide 'treemacs)
      (should-not required)
      (provide 'magit)
      (should required))))
