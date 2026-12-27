;;; ocaml-debug-utest.el --- Dune debugger tests -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert-x)

(ert-deftest ocaml-dune-debug-targets-respect-link-modes ()
  (let ((files '("./bin/main.bc" "./bin/other.bc" "./two words/check.bc"))
        (output "bin:\nmain.exe\nother.bc\n\ntwo\nwords:\ncheck.bc\n"))
    (cl-letf (((symbol-function 'spacemacs//ocaml-dune-executables)
               (lambda (ext) (should (equal ext "bc")) files))
              ((symbol-function 'spacemacs//ocaml-dune-query)
               (lambda (&rest args)
                 (should (equal args '("describe" "targets" "--" "./bin/" "./two words/")))
                 output)))
      (should (equal (spacemacs//ocaml-dune-targets t) (cdr files)))
      (setq output (string-replace "\n" "\r\n" output))
      (should (equal (spacemacs//ocaml-dune-targets t) (cdr files)))
      (setq output nil)
      ;; Older Dune releases may only report executable names.
      (should (equal (spacemacs//ocaml-dune-targets t) files)))))

(ert-deftest ocaml-dune-debug-targets-accept-one-directory ()
  (cl-letf (((symbol-function 'spacemacs//ocaml-dune-executables)
             (lambda (_) '("./foo.bc" "./bar.bc")))
            ((symbol-function 'spacemacs//ocaml-dune-query)
             (lambda (&rest _) "bar.exe\r\nfoo.bc\r\nfoo.exe\r\n")))
    (should (equal (spacemacs//ocaml-dune-targets t) '("./foo.bc")))))

(ert-deftest ocaml-dune-debug-rechecks-workspace-and-switch-after-build ()
  (let ((source (generate-new-buffer "debug.ml"))
        (key (list temporary-file-directory "first"))
        launches)
    (unwind-protect
        (cl-letf (((symbol-function 'spacemacs//ocaml-dune-run-key) (lambda () key))
                  ((symbol-function 'spacemacs//ocaml-dune-debug-launch)
                   (lambda (owner file args)
                     (should (equal owner key))
                     (push (list file args) launches))))
          (spacemacs//ocaml-dune-debug-start source key "./main.bc" '("one") nil)
          (spacemacs//ocaml-dune-debug-start source '("/elsewhere/" "second")
                                             "./other.bc" nil nil)
          (kill-buffer source)
          (spacemacs//ocaml-dune-debug-start source key "./dead.bc" nil nil)
          (should (equal launches '(("./main.bc" ("one"))))))
      (when (buffer-live-p source) (kill-buffer source)))))

(ert-deftest ocaml-dune-breakpoints-follow-a-symlinked-project ()
  (ert-with-temp-directory dir
    (let* ((dir (file-truename dir))
           (root (expand-file-name "real/" dir))
           (link (expand-file-name "link" dir))
           (debugger (generate-new-buffer "debugger"))
           sent)
      (make-directory (expand-file-name "bin" root) t)
      (with-temp-file (expand-file-name "bin/main.ml" root))
      ;; Dune reports a linked source under its name in the workspace.
      (with-temp-file (expand-file-name "shared.ml" dir))
      (condition-case nil
          (progn
            (make-symbolic-link root link)
            (make-symbolic-link "../../shared.ml" (expand-file-name "bin/shared.ml" root)))
        (file-error (ert-skip "Cannot create symbolic links")))
      (unwind-protect
          (cl-letf (((symbol-function 'spacemacs//ocaml-debug-session) (lambda () debugger))
                    ((symbol-function 'ocamldebug-call) (lambda (text) (push text sent))))
            (with-current-buffer debugger
              (setq default-directory root)
              (setq-local spacemacs--ocaml-debug-modules
                          '(("bin/main.ml" . "Dune__exe__Main")
                            ("bin/shared.ml" . "Dune__exe__Shared"))))
            (dolist (file (list (expand-file-name "bin/main.ml" root)
                                (expand-file-name "bin/main.ml" link)
                                (expand-file-name "bin/shared.ml" root)
                                (expand-file-name "bin/shared.ml" link)))
              (with-temp-buffer
                (setq buffer-file-name file)
                (unwind-protect (spacemacs/ocaml-debug-break nil)
                  (setq buffer-file-name nil))))
            (should (equal (nreverse sent)
                           '("break @ \"Dune__exe__Main\" # 0" "break @ \"Dune__exe__Main\" # 0"
                             "break @ \"Dune__exe__Shared\" # 0" "break @ \"Dune__exe__Shared\" # 0")))
            (with-temp-buffer
              (should-error (spacemacs/ocaml-debug-break nil) :type 'user-error)))
        (kill-buffer debugger)))))
