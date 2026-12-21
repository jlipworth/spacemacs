;;; ocaml-debug-ftest.el --- Run a Dune bytecode program under Tuareg -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert-x)

(defun ocaml-debug-test--expect (proc pattern &optional command &rest args)
  "Call COMMAND with ARGS and wait for PATTERN plus a fresh debugger prompt."
  (let ((start (with-current-buffer (process-buffer proc)
                 (save-excursion
                   (goto-char (process-mark proc))
                   (if command (line-beginning-position) (point-min))))))
    (when command (apply command args))
    (with-current-buffer (process-buffer proc)
      (with-timeout (10 (ert-fail (buffer-string)))
        (while (and (process-live-p proc)
                    (not (and (string-match-p pattern
                                              (buffer-substring-no-properties start (point-max)))
                              (string-match-p "^(ocd) *\\'" (buffer-string)))))
          (accept-process-output proc 0.05)))
      (ert-info ((buffer-string)) (should (process-live-p proc))))))

(ert-deftest ocaml-dune-debug-validates-targets ()
  (dolist (mode (list spacemacs-tuareg-mode-map spacemacs-dune-mode-map))
    (should (eq (lookup-key mode (kbd "dD")) #'spacemacs/ocaml-dune-debug)))
  (dolist (target '("bin/main.exe" "../other/main.bc" "/tmp/a.bc" "_build/default/bin/main.bc"))
    (should-error (spacemacs/ocaml-dune-debug target) :type 'user-error)))

(ert-deftest ocaml-dune-debug-builds-steps-and-ignores-failed-rebuilds ()
  (skip-unless (executable-find "ocamldebug"))
  (require 'ocamldebug)
  (ert-with-temp-directory root
    (let* ((default-directory (expand-file-name "a project/" root))
           (ocamldebug-current-buffer nil)
           (ocamldebug-command-name "ocamldebug")
           (name "*ocamldebug-probe.bc*")
           source library proc)
      (make-directory "two words" t)
      (make-directory "lib")
      (make-directory "native")
      (with-temp-file "dune-project" (insert "(lang dune 2.0)\n"))
      ;; A second executable has the same name but no bytecode target.
      (with-temp-file "native/dune" (insert "(executable (name probe) (modes exe))\n"))
      (with-temp-file "native/probe.ml" (insert "let () = ()\n"))
      (with-temp-file "lib/dune" (insert "(library (name demo))\n"))
      (with-temp-file "lib/arith.ml"
        (insert "let add a b =\n  let n = a + b in\n  n + 1\n"))
      (with-temp-file "two words/dune"
        (insert "(executable (name probe) (libraries demo) (modes byte))\n"))
      (with-temp-file "two words/probe.ml"
        (insert "(* café *)\nlet twice n = n * 2\n"
                "let () =\n  let x = twice 21 in\n  let value = Demo.Arith.add x 3 in\n"
                "  Printf.printf \"RESULT %d from %s:%s\\n\" value (Sys.getcwd ()) Sys.argv.(1)\n"))
      (unwind-protect
          (save-window-excursion
            (setq source (find-file-noselect "two words/probe.ml")
                  library (find-file-noselect "lib/arith.ml"))
            (switch-to-buffer source)
            (let ((targets (spacemacs//ocaml-dune-targets t)))
              (should (member "./two words/probe.bc" targets))
              ;; This command prints to stderr in Dune 3.24.
              (when (spacemacs//ocaml-dune-query "describe" "targets" "--" "native")
                (should-not (member "./native/probe.bc" targets))))
            (goto-char (point-min))
            (search-forward "let value")
            (let ((current-prefix-arg '(4)))
              (cl-letf (((symbol-function 'completing-read)
                         (lambda (_prompt choices &rest _)
                           (car (member "./two words/probe.bc" choices))))
                        ((symbol-function 'read-string) (lambda (&rest _) "\"two words\"")))
                (ocaml-test--compile (call-interactively #'spacemacs/ocaml-dune-debug))))
            (setq proc (get-buffer-process name))
            (should (process-live-p proc))
            (should-not (assoc "native/probe.ml"
                               (buffer-local-value 'spacemacs--ocaml-debug-modules
                                                   (process-buffer proc))))
            (ocaml-debug-test--expect proc "Breakpoint 1 at")
            (with-current-buffer source
              (should-error (spacemacs/ocaml-dune-debug "two words/probe.bc") :type 'user-error)
              (let ((process-environment (cons "OPAMSWITCH=other" process-environment)))
                (dolist (key '("db" "dc" "df" "dn" "dp" "ds" "dS" "dt" "du" "dU" "dr" "dl" "dq"))
                  (should-error (call-interactively
                                 (lookup-key spacemacs-tuareg-mode-map (kbd key)))
                                :type 'user-error)))
              (let ((default-directory (ocaml-test--project)))
                (should-error (spacemacs/ocaml-debug-run nil) :type 'user-error)))
            (with-current-buffer library
              (goto-char (point-min))
              (search-forward "let n")
              (ocaml-debug-test--expect proc "Breakpoint 2 at" #'spacemacs/ocaml-debug-break nil))
            (with-current-buffer name
              (ocaml-debug-test--expect proc "Breakpoint: 1" #'spacemacs/ocaml-debug-run nil)
              (should (file-equal-p (car ocamldebug-last-frame) (buffer-file-name source)))
              (with-current-buffer source
                (goto-char (point-min))
                (search-forward "let x")
                (ocaml-debug-test--expect proc "x: int = 42" #'spacemacs/ocaml-debug-print nil))
              (ocaml-debug-test--expect proc "Breakpoint: 2" #'spacemacs/ocaml-debug-run nil)
              (should (file-equal-p (car ocamldebug-last-frame) (buffer-file-name library)))
              (with-current-buffer library
                (goto-char (point-min))
                (search-forward "add a")
                (ocaml-debug-test--expect proc "a: int = 42" #'spacemacs/ocaml-debug-print nil))
              (ocaml-debug-test--expect proc "Dune__exe__Probe" #'spacemacs/ocaml-debug-backtrace nil)
              (ocaml-debug-test--expect proc "#1" #'spacemacs/ocaml-debug-up nil)
              (ocaml-debug-test--expect proc "#0" #'spacemacs/ocaml-debug-down nil)
              (ocaml-debug-test--expect proc "Time:" #'spacemacs/ocaml-debug-step nil)
              (ocaml-debug-test--expect proc "Breakpoint: 2" #'spacemacs/ocaml-debug-backstep nil)
              (ocaml-debug-test--expect proc "two words/probe.ml"
                                        #'spacemacs/ocaml-debug-breakpoints)
              (ocaml-debug-test--expect proc "Removed breakpoint 1"
                                        #'spacemacs/ocaml-debug-delete 1)
              (ocaml-debug-test--expect proc "Removed breakpoint 2"
                                        #'spacemacs/ocaml-debug-delete 2)
              (ocaml-debug-test--expect proc "Beginning of program" #'spacemacs/ocaml-debug-rewind)
              (ocaml-debug-test--expect proc "RESULT 46 from .*a project:two words"
                                        #'spacemacs/ocaml-debug-run nil)
              (spacemacs/ocaml-debug-quit)
              (with-timeout (10 (ert-fail (buffer-string)))
                (while (process-live-p proc) (accept-process-output proc 0.05))))
            ;; A failed build must not fire up the previous build product.
            (with-current-buffer source
              (with-temp-file "probe.ml" (insert "let x = No_such_module.value\n"))
              (ocaml-test--compile (spacemacs/ocaml-dune-debug "two words/probe.bc") t)
              (should-not (get-buffer-process name))))
        (when-let* ((debug-proc (get-buffer-process name)))
          (delete-process debug-proc))
        (dolist (buf (list (get-buffer name) source library))
          (when (buffer-live-p buf) (kill-buffer buf)))))))
