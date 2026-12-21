;;; ocaml-coverage-ftest.el --- Dune coverage and benchmarks -*- lexical-binding: t; -*-

(require 'ert)

(ert-deftest ocaml-dune-bench-reruns-a-project-alias ()
  (dolist (map (list spacemacs-tuareg-mode-map spacemacs-dune-mode-map))
    (should (eq (lookup-key map (kbd "ce")) #'spacemacs/ocaml-dune-bench))
    (should (eq (lookup-key map (kbd "tc")) #'spacemacs/ocaml-dune-coverage))
    (should (eq (lookup-key map (kbd "tC")) #'spacemacs/ocaml-dune-coverage-open)))
  (let* ((root (ocaml-test--project))
         (default-directory (expand-file-name "test/" root)))
    (with-temp-file "dune"
      (insert "(rule (alias bench) (action (echo \"BENCHMARK-RAN\")))\n"))
    (dotimes (_ 2)
      (should (string-match-p "BENCHMARK-RAN"
                              (ocaml-test--compile (spacemacs/ocaml-dune-bench)))))))

(ert-deftest ocaml-dune-coverage-is-private-and-fresh ()
  (skip-unless (executable-find "bisect-ppx-report"))
  (let* ((root (ocaml-test--project))
         (default-directory (expand-file-name "test/" root))
         (process-environment (copy-sequence process-environment))
         (temporary-file-directory (make-temp-file "coverage ;$ " t))
         buffer index)
    (with-temp-file "../dune-project" (insert "(lang dune 2.7)\n"))
    (with-temp-file "../lib/dune"
      (insert "(library (name demo) (instrumentation (backend bisect_ppx)))\n"))
    (with-temp-file "../lib/demo.ml"
      (insert "let double x = if x = 0 then 0 else 2 * x\n"))
    (with-temp-file "check.ml" (insert "let () = assert (Demo.double 21 = 42)\n"))
    ;; A pre-existing report must neither contribute to the total nor be deleted.
    (with-temp-file "../old.coverage" (insert "bad data"))
    (setenv "BISECT_FILE" root)
    (unwind-protect
        (progn
          (setq buffer (spacemacs/ocaml-dune-coverage))
          (should-error (spacemacs/ocaml-dune-coverage-open) :type 'user-error)
          (should (string-match-p "lib/demo.ml" (ocaml-test--compile buffer)))
          (should (equal (getenv "BISECT_FILE") root))
          (cl-letf (((symbol-function 'browse-url-of-file) #'identity))
            (let ((process-environment (cons "OPAMSWITCH=other" process-environment)))
              (should-error (spacemacs/ocaml-dune-coverage-open) :type 'user-error))
            (setq index (spacemacs/ocaml-dune-coverage-open))
            (should (file-in-directory-p index temporary-file-directory))
            (should (file-readable-p index))
            (let ((page (spacemacs/ocaml-dune-coverage-open (expand-file-name "../lib/demo.ml"))))
              (should (string-suffix-p "/lib/demo.ml.html" page))
              ;; A source may be visited through another name for this workspace.
              (let ((alias (expand-file-name "alias" temporary-file-directory)))
                (when (ignore-errors (make-symbolic-link (directory-file-name root) alias) t)
                  (should (equal page (spacemacs/ocaml-dune-coverage-open
                                       (expand-file-name "lib/demo.ml" alias)))))))
            (should-error (spacemacs/ocaml-dune-coverage-open (expand-file-name "check.ml"))
                          :type 'user-error)
            (with-temp-file "check.ml"
              (insert "let () = assert (Demo.double 0 = 0)\n"))
            (with-current-buffer buffer (recompile))
            (should (string-match-p "lib/demo.ml" (ocaml-test--compile buffer)))
            (should-not (file-exists-p index))
            (setq index (spacemacs/ocaml-dune-coverage-open))
            (should (file-readable-p index))
            (with-temp-file "check.ml" (insert "let () = failwith \"broken\"\n"))
            (ocaml-test--compile (spacemacs/ocaml-dune-coverage) t)
            (should-not (file-exists-p index))
            (should-error (spacemacs/ocaml-dune-coverage-open) :type 'user-error))
          (should (file-exists-p "../old.coverage")))
      (when (buffer-live-p buffer) (kill-buffer buffer))
      (delete-directory temporary-file-directory t))))

;;; ocaml-coverage-ftest.el ends here
