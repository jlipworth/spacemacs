;;; ocaml-alcotest-utest.el --- Focused Alcotest commands -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(ert-deftest ocaml-alcotest-keeps-arguments-literal-and-history-separate ()
  (let ((spacemacs--ocaml-dune-last-tests (make-hash-table :test #'equal))
        (spacemacs--ocaml-dune-last-execs (make-hash-table :test #'equal))
        (answers '("--help; [ab]+" " 0,2-4 "))
        (command '("exec" "--" "./test suite/check.exe" "test" "--color=never"
                   "--" "--help; [ab]+" "0,2-4")))
    (cl-letf (((symbol-function 'spacemacs//ocaml-dune-run-key) (lambda () '("w" "s")))
              ((symbol-function 'spacemacs//ocaml-dune-run) (lambda (_label &rest args) args))
              ((symbol-function 'spacemacs//ocaml-dune-read-test)
               (lambda (_) "test suite/check"))
              ((symbol-function 'read-string)
               (lambda (&rest _) (should answers) (pop answers))))
      (spacemacs/ocaml-dune-exec "./main.exe")
      (should (equal (call-interactively #'spacemacs/ocaml-dune-alcotest) command))
      (let ((current-prefix-arg '(4)))
        (should (equal (call-interactively #'spacemacs/ocaml-dune-alcotest)
                       '("exec" "--" "./test suite/check.exe" "list" "--color=never"))))
      (should-error (spacemacs/ocaml-dune-alcotest "check" " ") :type 'user-error)
      (should (equal (spacemacs/ocaml-dune-test-last) command))
      (should (equal (spacemacs/ocaml-dune-rerun) '("exec" "--" "./main.exe")))
      (should (equal (spacemacs/ocaml-dune-alcotest "check" "^math$" "")
                     '("exec" "--" "./check.exe" "test" "--color=never" "--" "^math$")))
      (spacemacs/ocaml-dune-test)
      (should (equal (spacemacs/ocaml-dune-test-last) '("runtest" "--force"))))))

;;; ocaml-alcotest-utest.el ends here
