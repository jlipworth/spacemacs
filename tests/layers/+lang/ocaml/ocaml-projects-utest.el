;;; ocaml-projects-utest.el --- OCaml project commands -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'compile)
(require 'ert-x)

(defvar dune-command)

(ert-deftest ocaml-dune-csexp-counts-bytes-and-keeps-atoms-as-text ()
  (should (equal (spacemacs//ocaml-dune-csexp
                  (encode-coding-string "((4:name5:café)(3:1230:3:( )))" 'utf-8-unix))
                 '(("name" "café") ("123" "" "( )"))))
  (dolist (input '("2:hi" "(5:hi)" "(1:x" "(1:a))" "(1:a)junk" "(1:x)(1:y)" "(x)"))
    (should-not (spacemacs//ocaml-dune-csexp input))))

(ert-deftest ocaml-dune-query-uses-the-buffer-environment-and-custom-command ()
  (ert-with-temp-directory root
    (with-temp-buffer
      (setq-local process-environment (cons "OPAMSWITCH=test" process-environment)
                  default-directory (expand-file-name "src/" root))
      (let ((dune-command "wrapper dune") (status 0))
        (cl-letf (((symbol-function 'spacemacs//ocaml-dune-root) (lambda () root))
                  ((symbol-function 'process-file)
                   (lambda (shell _in out _display switch command)
                     (should (consp out))
                     (should (equal shell shell-file-name))
                     (should (equal switch shell-command-switch))
                     (should (equal (getenv "OPAMSWITCH") "test"))
                     (should (equal default-directory root))
                     (should (equal command
                                    (concat "wrapper dune "
                                            (mapconcat #'shell-quote-argument
                                                       '("describe" "dir; x") " "))))
                     (princ "1:X" (car out))
                     status)))
          (should (equal (spacemacs//ocaml-dune-query "describe" "dir; x") "1:X"))
          (setq status 1)
          (should-not (spacemacs//ocaml-dune-query "describe" "dir; x")))))))

(ert-deftest ocaml-dune-exec-picker-and-rerun-respect-workspace-and-switch ()
  (let ((root (expand-file-name "one/" temporary-file-directory))
        (first "./two words/bin/name.exe")
        (process-environment (copy-sequence process-environment))
        (spacemacs--ocaml-dune-last-execs (make-hash-table :test #'equal)))
    (cl-letf (((symbol-function 'spacemacs//ocaml-dune-root) (lambda () root))
              ((symbol-function 'spacemacs//ocaml-dune-run) (lambda (_label &rest args) args))
              ((symbol-function 'spacemacs//ocaml-dune-targets) (lambda () (list first)))
              ((symbol-function 'completing-read)
               (lambda (_prompt choices &rest _) (car choices)))
              ((symbol-function 'read-string) (lambda (&rest _) "\"a; b\" last")))
      (setenv "OPAMSWITCH" "first")
      (let ((run (call-interactively #'spacemacs/ocaml-dune-exec-target)))
        (should (equal run (list "exec" "--" first "a; b" "last")))
        (setenv "OPAMSWITCH" "second")
        (should-error (spacemacs/ocaml-dune-rerun) :type 'user-error)
        (spacemacs/ocaml-dune-exec "./other.exe")
        (setenv "OPAMSWITCH" "first")
        (let ((prev root))
          (setq root (expand-file-name "../other/one/" root))
          (should-error (spacemacs/ocaml-dune-rerun) :type 'user-error)
          (setq root prev))
        (should (equal (spacemacs/ocaml-dune-rerun) run))
        (setq root nil)
        (should-error (spacemacs/ocaml-dune-rerun) :type 'user-error)))))

(ert-deftest ocaml-dune-new-preserves-existing-files ()
  (ert-with-temp-directory root
    (let ((default-directory root))
      (make-directory "taken")
      (with-temp-file "taken/dune-project" (insert "original"))
      (cl-letf (((symbol-function 'spacemacs//ocaml-dune-command)
                 (lambda () (ert-fail "Unexpected program lookup"))))
        (dolist (name '("taken" "taken/" "taken/dune-project" "bad name" "-arg" "1project"))
          (should-error (spacemacs/ocaml-dune-new name) :type 'user-error)))
      (with-temp-buffer
        (insert-file-contents "taken/dune-project")
        (should (equal (buffer-string) "original"))))))

(ert-deftest ocaml-dune-documentation-uses-a-single-local-success-hook ()
  (ert-with-temp-directory root
    (let (opened)
      (cl-letf (((symbol-function 'browse-url-of-file) (lambda (index) (push index opened))))
        (with-temp-buffer
          (setq-local default-directory root
                      process-environment (cons "DUNE_BUILD_DIR=out" process-environment))
          (let ((index (expand-file-name "out/default/_doc/_html/index.html")))
            (make-directory (file-name-directory index) t)
            (with-temp-file index (insert "index"))
            (cl-letf (((symbol-function 'spacemacs//ocaml-dune-run)
                       (lambda (label &rest args)
                         (should (eq label 'doc))
                         (should (equal args '("build" "@doc")))
                         (current-buffer))))
              (spacemacs/ocaml-dune-doc)
              (with-temp-buffer
                (should-not (memq #'spacemacs//ocaml-dune-finished compilation-finish-functions)))
              (run-hook-with-args 'compilation-finish-functions (current-buffer) "failed\n")
              (should-not opened)
              (spacemacs/ocaml-dune-doc)
              (dotimes (_ 2)
                (run-hook-with-args 'compilation-finish-functions (current-buffer) "finished\n"))
              (should (equal opened (list index))))))))))
