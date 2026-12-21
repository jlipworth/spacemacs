;;; ocaml-packages-ftest.el --- Check opam projects in Spacemacs -*- lexical-binding: t; -*-

(require 'ert-x)

(ert-deftest ocaml-package-visit-and-check ()
  (ert-with-temp-directory workspace
    (let ((default-directory (file-name-as-directory workspace)))
      (make-directory "lib")
      (with-temp-file "demo.opam"
        (insert "opam-version: \"2.0\"\nsynopsis: \"An example package\"\n"
                "authors: \"Tester\"\nmaintainer: \"testing@example.invalid\"\n"
                "license: \"MIT\"\nhomepage: \"https://example.invalid\"\n"
                "bug-reports: \"https://example.invalid/issues\"\ndepends: [\"ocaml\"]\n"))
      (save-window-excursion
        (find-file "lib/main.ml")
        (call-interactively (lookup-key spacemacs-tuareg-mode-map (kbd "pv")))
        (should (derived-mode-p 'tuareg-opam-mode))
        (should (memq #'spacemacs//ocaml-dune-project project-find-functions))
        (should (file-equal-p "demo.opam" buffer-file-name))
        (should (eq (lookup-key spacemacs-tuareg-opam-mode-map (kbd "pd"))
                    #'spacemacs/ocaml-opam-plan))
        (when (executable-find "opam")
          (let ((log (ocaml-test--compile (spacemacs/ocaml-opam-lint))))
            (should (string-match-p "demo\\.opam" log))))))))
