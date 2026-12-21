;;; ocaml-projects-ftest.el --- Dune project workflows -*- lexical-binding: t; -*-

(require 'ert-x)
(require 'ucs-normalize)

(ert-deftest ocaml-dune-project-keys-work-in-source-and-dune-buffers ()
  (dolist (map (list spacemacs-tuareg-mode-map spacemacs-dune-mode-map))
    (dolist (entry '(("c." . spacemacs/ocaml-dune-rerun)
                     ("cd" . spacemacs/ocaml-dune-doc)
                     ("cn" . spacemacs/ocaml-dune-new)
                     ("cx" . spacemacs/ocaml-dune-exec)
                     ("cX" . spacemacs/ocaml-dune-exec-target)))
      (should (eq (lookup-key map (kbd (car entry))) (cdr entry))))))

(ert-deftest ocaml-dune-discovers-then-reruns-executables-with-literal-arguments ()
  (let* ((default-directory (ocaml-test--project))
         (dir "nested/two mots café")
         (exe (concat "./" dir "/one.exe"))
         (spacemacs--ocaml-dune-last-execs (make-hash-table :test #'equal)))
    (make-directory dir t)
    (with-temp-file (expand-file-name "dune" dir) (insert "(executables (names one two))\n"))
    (with-temp-file (expand-file-name "one.ml" dir)
      (insert "let () = Printf.printf \"ONE %s\\n\" Sys.argv.(1)\n"))
    (with-temp-file (expand-file-name "two.ml" dir) (insert "let () = print_endline \"TWO\"\n"))
    ;; A direct Dune probe keeps the test usable on releases without describe.
    (skip-unless (eq 0 (process-file "dune" nil nil nil "describe" "workspace"
                                     "--lang=0.1" "--format=csexp")))
    (let* ((default-directory (expand-file-name "lib/"))
           (entries (spacemacs//ocaml-dune-describe "workspace"))
           (targets (spacemacs//ocaml-dune-executables "exe" entries))
           ;; macOS can store filenames in decomposed form.  Pass the path
           ;; returned by Dune unchanged, as the executable picker does.
           (chosen (seq-find (lambda (path) (equal exe (ucs-normalize-NFC-string path)))
                             targets)))
      (should (member "./bin/main.exe" targets))
      (should chosen)
      (should (member (concat "./" dir "/two.exe")
                      (mapcar #'ucs-normalize-NFC-string targets)))
      (should (member "./bin/main.bc" (spacemacs//ocaml-dune-executables "bc" entries)))
      (should (string-match-p "ONE x; y"
                              (ocaml-test--compile
                               (spacemacs/ocaml-dune-exec-target chosen "\"x; y\"")))))
    (ocaml-test--compile (spacemacs/ocaml-dune-build))
    (should (string-match-p "ONE x; y" (ocaml-test--compile (spacemacs/ocaml-dune-rerun))))))

(ert-deftest ocaml-dune-run-picker-recognizes-byte-complete-executables ()
  (let ((default-directory (ocaml-test--project)))
    (skip-unless (version<= "3.6" (string-trim (spacemacs//ocaml-dune-query "--version"))))
    (with-temp-file "dune-project" (insert "(lang dune 3.6)\n"))
    (with-temp-file "bin/dune"
      (insert "(executable (name main) (libraries demo) (modes byte_complete))\n"))
    (skip-unless (spacemacs//ocaml-dune-query "describe" "targets" "--" "./bin/"))
    (let ((targets (spacemacs//ocaml-dune-targets)))
      (should-not (member "./bin/main.exe" targets))
      (should (member "./bin/main.bc.exe" targets))
      (should-not (member "./bin/main.bc" (spacemacs//ocaml-dune-targets t)))
      (should (string-search "42 done"
                             (ocaml-test--compile
                              (spacemacs/ocaml-dune-exec-target "./bin/main.bc.exe" "done")))))))

(ert-deftest ocaml-dune-creates-fresh-project-and-only-opens-successful-docs ()
  (skip-unless (eq 0 (process-file "dune" nil nil nil "init" "project" "--help=plain")))
  (let* ((parent (make-temp-file "new projects " t))
         (dir (expand-file-name "hello" parent))
         (project (expand-file-name "dune-project" dir))
         (index (expand-file-name "_build/default/_doc/_html/index.html" dir))
         opened)
    (save-window-excursion
      (unwind-protect
          (progn
            (spacemacs/ocaml-dune-new dir)
            (should (file-equal-p buffer-file-name project))
            (should (file-exists-p "bin/main.ml"))
            (should-error (spacemacs/ocaml-dune-new dir) :type 'user-error)
            (cl-letf (((symbol-function 'browse-url-of-file) (lambda (file) (push file opened))))
              (when (executable-find "odoc")
                (ocaml-test--compile (spacemacs/ocaml-dune-doc))
                (should (file-equal-p (car opened) index))
                (setq opened nil))
              ;; A failed rebuild must not open a stale report.
              (unless (file-regular-p index)
                (make-directory (file-name-directory index) t)
                (with-temp-file index (insert "old")))
              (with-temp-file "lib/dune" (insert "(library\n"))
              (ocaml-test--compile (spacemacs/ocaml-dune-doc) t)
              (should-not opened)))
        (when-let* ((buffer (get-file-buffer project))) (kill-buffer buffer))))))
