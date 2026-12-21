;;; ocaml-alcotest-ftest.el --- Alcotest subprocess tests -*- lexical-binding: t; -*-

(require 'ert)

(ert-deftest ocaml-alcotest-keys-in-tuareg-and-dune ()
  (dolist (map (list spacemacs-tuareg-mode-map spacemacs-dune-mode-map))
    (should (eq (lookup-key map (kbd "tT")) #'spacemacs/ocaml-dune-alcotest))))

(ert-deftest ocaml-alcotest-select-and-repeat-cases ()
  (skip-unless (and (executable-find "ocamlfind")
                    (eq 0 (process-file "ocamlfind" nil nil nil "query" "alcotest"))))
  (let* ((default-directory (ocaml-test--project))
         (spacemacs--ocaml-dune-last-tests (make-hash-table :test #'equal))
         (target "test suite/check")
         (group "^a 'group'; \\[odd\\]$"))
    (skip-unless (version<= "3.22" (string-trim
                                    (spacemacs//ocaml-dune-query "--version"))))
    (rename-file "test" "test suite")
    (with-temp-file "test suite/dune"
      (insert "(test (name check) (libraries alcotest))\n"))
    (with-temp-file "test suite/check.ml"
      (insert "open Alcotest
let case name = test_case name `Quick (fun () ->
  let oc = open_out_gen [Open_creat; Open_append; Open_wronly] 0o600 \"seen\" in
  output_string oc name; close_out oc;
  if name = \"B\" then fail \"expected-failure\")
let () = run \"demo\" [
  \"a 'group'; [odd]\", [case \"A\"; case \"B\"; case \"C\"; case \"D\"];
  \"other\", [case \"E\"]]
"))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt options &rest _)
                 (should (member target options))
                 target)))
      (should (equal target (spacemacs//ocaml-dune-read-test "Alcotest: "))))
    (ocaml-test--compile (spacemacs/ocaml-dune-alcotest target group "0,2-3"))
    (should (string-match-p "other" (ocaml-test--compile
                                     (spacemacs/ocaml-dune-alcotest target))))
    (let ((default-directory (expand-file-name "lib/")))
      (ocaml-test--compile (spacemacs/ocaml-dune-test-last)))
    (ocaml-test--compile (spacemacs/ocaml-dune-alcotest target group "1") t)
    (ocaml-test--compile (spacemacs/ocaml-dune-test-last) t)
    ;; The records prove which cases ran, independently of the reporter format.
    (should (equal "ACDACDBB" (with-temp-buffer
                                (insert-file-contents "seen")
                                (buffer-string))))))

;;; ocaml-alcotest-ftest.el ends here
