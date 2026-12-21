;;; ocaml-coverage-ftest.el --- Dune coverage and benchmarks -*- lexical-binding: t; -*-

(require 'ert)

(ert-deftest ocaml-dune-bench-reruns-a-project-alias ()
  (dolist (map (list spacemacs-tuareg-mode-map spacemacs-dune-mode-map))
    (should (eq (lookup-key map (kbd "ce")) #'spacemacs/ocaml-dune-bench)))
  (let* ((root (ocaml-test--project))
         (default-directory (expand-file-name "test/" root)))
    (with-temp-file "dune"
      (insert "(rule (alias bench) (action (echo \"BENCHMARK-RAN\")))\n"))
    (dotimes (_ 2)
      (should (string-match-p "BENCHMARK-RAN"
                              (ocaml-test--compile (spacemacs/ocaml-dune-bench)))))))
