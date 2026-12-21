;;; ocaml-utest.el --- Unit tests for the OCaml layer -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'compile)
(require 'ert)
(require 'ert-x)
(require 'use-package)

(load (expand-file-name "../../../../layers/+lang/ocaml/packages.el"
                        (file-name-directory load-file-name)) nil t)

(defvar dune-command)

(defun ocaml-test--wrapped-command (action &rest args)
  "Expected command for a custom Dune wrapper, quoting ARGS for the local shell."
  (concat "my-wrapper dune " action " " (mapconcat #'shell-quote-argument args " ")))

(ert-deftest ocaml-dune-commands-use-project-root-and-respect-custom-command ()
  (let* ((root (file-name-as-directory temporary-file-directory))
         (default-directory (expand-file-name "nested tests/" root))
         (dune-command "my-wrapper dune")
         (compile-command "make"))
    (cl-letf (((symbol-function 'spacemacs//ocaml-dune-root) (lambda () root))
              ((symbol-function 'save-some-buffers) #'ignore)
              ((symbol-function 'compilation-start)
               (lambda (cmd mode name)
                 (should (equal default-directory root))
                 (should (eq mode #'spacemacs//ocaml-dune-compilation-mode))
                 (should (string-prefix-p "*dune " (funcall name "compilation")))
                 cmd)))
      (should (equal (spacemacs/ocaml-dune-build) "my-wrapper dune build"))
      (should (equal (spacemacs/ocaml-dune-check-format)
                     (ocaml-test--wrapped-command "build" "@fmt")))
      (should (equal (spacemacs/ocaml-dune-index)
                     (ocaml-test--wrapped-command "build" "@ocaml-index")))
      (should (equal (spacemacs/ocaml-dune-test) "my-wrapper dune runtest"))
      (should (equal (spacemacs/ocaml-dune-test-directory)
                     (ocaml-test--wrapped-command "build" "--" "@nested tests/runtest")))
      (should (equal compile-command "make")))))

(ert-deftest ocaml-dune-rejects-missing-project ()
  (cl-letf (((symbol-function 'spacemacs//ocaml-dune-root) #'ignore)
            ((symbol-function 'compilation-start) (lambda (&rest _) (ert-fail "Unexpected compile"))))
    (should-error (spacemacs/ocaml-dune-build) :type 'user-error)))
