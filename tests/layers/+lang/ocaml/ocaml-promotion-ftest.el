;;; ocaml-promotion-ftest.el --- Dune promotion with real diffs -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert-x)

(defmacro ocaml-promotion--fixture (&rest body)
  "Run BODY visiting a file with a pending Dune test-generated correction."
  (declare (indent 0) (debug t))
  `(ert-with-temp-directory root
     (let* ((default-directory (expand-file-name "nested/café tests/" root))
            (file (expand-file-name "fixture α.ml"))
            (other (expand-file-name "other.ml"))
            (original "let value = 0\n")
            (replacement "let value = 42\n")
            source)
       (make-directory default-directory t)
       (with-temp-file (expand-file-name "dune-workspace" root) (insert "(lang dune 3.0)\n"))
       (with-temp-file "dune-project" (insert "(lang dune 3.0)\n"))
       (dolist (f (list file other)) (with-temp-file f (insert original)))
       (with-temp-file "dune"
         (insert "(rule (target updated) (action (write-file %{target} \"let value = 42\\n\")))\n"
                 "(rule (alias runtest) (action (diff \"fixture α.ml\" updated)))\n"
                 "(rule (alias runtest) (action (diff other.ml updated)))\n"))
       (unwind-protect
           (save-window-excursion
             (switch-to-buffer (setq source (find-file-noselect file)))
             (skip-unless (spacemacs//ocaml-dune-query "promotion" "diff" "--help=plain"))
             ,@body)
         (when (buffer-live-p source)
           (with-current-buffer source (set-buffer-modified-p nil))
           (kill-buffer source))))))

(ert-deftest ocaml-dune-promotion-is-file-specific-and-runs-once ()
  ;; Merlin starts on the first change of a file.
  (skip-unless (executable-find "ocamlmerlin"))
  (ocaml-promotion--fixture
    (let ((confirmations 0)
          (accept t))
      (cl-letf (((symbol-function 'yes-or-no-p)
                 (lambda (prompt)
                   (should (string-match-p "fixture α.ml" prompt))
                   (should (string-match-p "-let value = 0" (buffer-string)))
                   (should (string-match-p "\\+let value = 42" (buffer-string)))
                   (cl-incf confirmations)
                   accept)))
        (let ((compilation (call-interactively (lookup-key spacemacs-tuareg-mode-map (kbd "tp")))))
          (ocaml-test--compile compilation t)
          (should (= 1 confirmations))
          (should (equal replacement (buffer-string)))
          (should-not (buffer-modified-p))
          (should (equal replacement (with-temp-buffer (insert-file-contents file) (buffer-string))))
          (should (equal original (with-temp-buffer (insert-file-contents other) (buffer-string))))
          (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
          ;; Recompile after restoring the original file. The one-shot hook
          ;; must not prompt again. The explicit promotion command still can.
          (erase-buffer)
          (insert original)
          (save-buffer)
          (with-current-buffer compilation (recompile))
          (ocaml-test--compile compilation t)
          (should (= 1 confirmations))
          (setq accept nil)
          (call-interactively (lookup-key spacemacs-tuareg-mode-map (kbd "tP")))
          (should (equal original (buffer-string)))
          (setq accept t)
          (spacemacs/ocaml-dune-promote)
          (should (= 3 confirmations))
          (should (equal replacement (buffer-string))))))))

(ert-deftest ocaml-dune-promotion-rejects-edits-and-stale-results ()
  (ocaml-promotion--fixture
    (let ((prompts 0))
      (cl-letf (((symbol-function 'yes-or-no-p)
                 (lambda (&rest _) (cl-incf prompts) nil)))
        (let ((compilation (spacemacs/ocaml-dune-runtest-and-promote)))
          (goto-char (point-max))
          (insert "(* in progress *)\n")
          (ocaml-test--compile compilation t)
          (should (string-match-p "in progress" (buffer-string)))
          (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
          (should-error (spacemacs/ocaml-dune-runtest-and-promote) :type 'user-error)
          (revert-buffer t t t))
        ;; A command-line error exits with 1 but leaves the old pending diff.
        (let ((dune-command "dune --invalid-flag"))
          (ocaml-test--compile (spacemacs/ocaml-dune-runtest-and-promote) t))
        (let ((compilation (spacemacs/ocaml-dune-runtest-and-promote)))
          (with-temp-file file (insert "let external = 1\n"))
          (ocaml-test--compile compilation t))
        (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
        (should (zerop prompts))
        (should (equal "let external = 1\n" (with-temp-buffer
                                             (insert-file-contents file)
                                             (buffer-string))))))))

;;; ocaml-promotion-ftest.el ends here
