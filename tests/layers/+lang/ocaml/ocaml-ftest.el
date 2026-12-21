;;; ocaml-ftest.el --- OCaml subprocess tests -*- lexical-binding: t; -*-

(require 'compile)
(require 'dune)
(require 'ert)
(require 'tuareg)

(defun ocaml-test--project (&optional nested)
  "Create a Dune project, optionally NESTED in its own workspace."
  (let ((default-directory
         (file-name-as-directory (make-temp-file "ocaml project " t))))
    (when nested
      (with-temp-file "dune-workspace" (insert "(lang dune 2.0)\n"))
      (make-directory "nested")
      (setq default-directory (expand-file-name "nested/" default-directory)))
    (dolist (dir '("lib" "bin" "test")) (make-directory dir))
    (with-temp-file "dune-project" (insert "(lang dune 2.0)\n"))
    (with-temp-file "lib/dune" (insert "(library (name demo))\n"))
    (with-temp-file "lib/demo.ml" (insert "let answer = 42\n"))
    (with-temp-file "bin/dune" (insert "(executable (name main) (libraries demo))\n"))
    (with-temp-file "bin/main.ml"
      (insert "let () = Printf.printf \"%d %s\\n\" Demo.answer Sys.argv.(1)\n"))
    (with-temp-file "test/dune" (insert "(test (name check) (libraries demo))\n"))
    (with-temp-file "test/check.ml" (insert "let () = assert (Demo.answer = 42)\n"))
    default-directory))

(defun ocaml-test--compile (buffer &optional failure)
  "Wait for BUFFER's compilation, expecting success unless FAILURE."
  (with-current-buffer buffer
    (should (derived-mode-p 'compilation-mode))
    (let ((process (get-buffer-process buffer)))
      (with-timeout (30 (ert-fail (buffer-string)))
        ;; A process can exit before Emacs runs its compilation sentinel.
        ;; Wait for the finish hooks as well, including the debugger launch.
        (while (or (process-live-p process) (memq process compilation-in-progress))
          (accept-process-output nil 0.05)))
      (ert-info ((buffer-string))
        (should (eq (zerop (process-exit-status process)) (not failure)))))
    (buffer-string)))

(ert-deftest ocaml-dune-build-test-and-visit-error ()
  (let* ((root (ocaml-test--project))
         (default-directory (expand-file-name "test/" root)))
    (should (file-equal-p (spacemacs//ocaml-dune-root) root))
    (ocaml-test--compile (spacemacs/ocaml-dune-build))
    (ocaml-test--compile (spacemacs/ocaml-dune-test-directory))
    (with-temp-file "check.ml" (insert "let () =\n  Demo.missing ()\n"))
    (let ((errors (spacemacs/ocaml-dune-test)))
      (ocaml-test--compile errors t)
      (switch-to-buffer errors)
      (compilation-next-error-function 1 t)
      (should (file-equal-p buffer-file-name (expand-file-name "test/check.ml" root)))
      (should (= 2 (line-number-at-pos))))))

(ert-deftest ocaml-dune-directory-run-cannot-select-a-same-named-binary ()
  (let* ((root (ocaml-test--project))
         (default-directory root))
    (with-temp-file "dune" (insert "(test (name check))\n"))
    (with-temp-file "check.ml" (insert "let () = print_endline \"WRONG-TEST\"\n"))
    (make-directory "check")
    (with-temp-file "check/dune" (insert "(test (name extra))\n"))
    (with-temp-file "check/extra.ml" (insert "let () = failwith \"DIRECTORY-RAN\"\n"))
    (let ((default-directory (expand-file-name "check/" root)))
      (should (string-match-p "DIRECTORY-RAN"
                              (ocaml-test--compile (spacemacs/ocaml-dune-test-directory) t))))))

(ert-deftest ocaml-dune-sends-the-directory-spelling-used-on-disk ()
  (let* ((root (ocaml-test--project))
         (default-directory root))
    (rename-file "test" "café tests")
    (setq default-directory (expand-file-name "café tests/" root))
    (with-temp-file "check.ml" (insert "let () = print_endline \"REAL-RUN\"\n"))
    (should (string-match-p "REAL-RUN"
                            (ocaml-test--compile (spacemacs/ocaml-dune-test-directory t))))))

(ert-deftest ocaml-dune-visits-errors-in-quoted-paths-with-spaces ()
  (let* ((default-directory (ocaml-test--project))
         (source (expand-file-name "test suite/check.ml"))
         (rules compilation-error-regexp-alist))
    (rename-file "test" "test suite")
    (with-temp-file source (insert "let () =\n  Demo.missing ()\n"))
    (let ((buffer (spacemacs/ocaml-dune-build)))
      (dotimes (run 2)
        (when (= run 1)
          (should (eq buffer (with-current-buffer buffer (recompile)))))
        (ocaml-test--compile buffer t)
        (save-window-excursion
          (switch-to-buffer buffer)
          (compilation-next-error-function 1 t)
          (should (file-equal-p buffer-file-name source))
          (should (= 2 (line-number-at-pos))))))
    (should (equal rules compilation-error-regexp-alist))))
