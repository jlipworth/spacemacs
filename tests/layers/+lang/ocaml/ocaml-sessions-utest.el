;;; ocaml-sessions-utest.el --- Offline UTop routing tests -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'ert-x)

(defvar utop-buffer-name)
(defvar utop-process)
(defvar utop-output)

(ert-deftest ocaml-session-root-tolerates-changing-directory-attributes ()
  (ert-with-temp-directory root
    (let ((dir (directory-file-name root)))
      ;; Simulate mutable timestamps during UTop or Dune startup.
      (cl-letf (((symbol-function 'file-equal-p) (lambda (_a _b) nil)))
        (should (spacemacs//ocaml-same-directory-p dir dir))
        (should (spacemacs//ocaml-same-directory-p root dir))
        (should-not (spacemacs//ocaml-same-directory-p dir (file-name-directory dir)))))))

(ert-deftest ocaml-utop-callback-ignores-retired-and-detached-processes ()
  (with-temp-buffer
    (let* ((owner (current-buffer))
           (proc (make-pipe-process :name "utop-test" :buffer owner :noquery t))
           (utop-buffer-name "*other*")
           (callback (lambda (received data)
                       (should (eq proc received))
                       (should (eq (current-buffer) owner))
                       (should (eq (get-buffer utop-buffer-name) owner))
                       (insert data))))
      (unwind-protect
          (with-temp-buffer
            (with-current-buffer owner (setq-local utop-process proc))
            (spacemacs//ocaml-utop-callback callback proc "live")
            (should (equal utop-buffer-name "*other*"))
            (with-current-buffer owner (setq-local utop-process nil))
            (spacemacs//ocaml-utop-callback callback proc "retired")
            (set-process-buffer proc nil)
            (spacemacs//ocaml-utop-callback callback proc "detached")
            (should (equal (buffer-string) ""))
            (should (equal (with-current-buffer owner (buffer-string)) "live")))
        (delete-process proc)))))

(ert-deftest ocaml-dune-utop-keeps-split-diagnostics-and-protocol-lines ()
  (with-temp-buffer
    (let ((proc (make-pipe-process :name "utop-test" :buffer (current-buffer) :noquery t))
          (utop-output "") messages protocol)
      (unwind-protect
          (cl-letf (((symbol-function 'utop-insert-output)
                     (lambda (line face)
                       (should (eq face 'utop-stderr))
                       (push line messages)))
                    ((symbol-function 'utop-process-output)
                     (lambda (_proc text) (push (concat utop-output text) protocol))))
            (spacemacs//ocaml-dune-utop-filter proc "a\nb\nwarning: prompt: fo")
            (should (equal messages '("b" "a")))
            (spacemacs//ocaml-dune-utop-filter proc "o\n\nprotocol-ver")
            (should (equal messages '("" "warning: prompt: foo" "b" "a")))
            (should-not protocol)
            (spacemacs//ocaml-dune-utop-filter proc "sion:2\nprompt:\nstdout:par")
            (should (eq (process-filter proc) #'spacemacs//ocaml-utop-output))
            (should (equal protocol '("protocol-version:2\nprompt:\nstdout:par"))))
        (delete-process proc)))))

;;; ocaml-sessions-utest.el ends here
