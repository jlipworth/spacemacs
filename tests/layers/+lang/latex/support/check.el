;;; check.el --- Compile and test the private layer snapshot -*- lexical-binding: t; -*-

(require 'bytecomp)
(require 'ert)
(if (equal bench-profile "pdf")
    (load (expand-file-name "tests/layers/+readers/pdf/pdf-restore-utest.el" bench-root) nil t)
  (let ((byte-compile-error-on-warn t)
        ;; What a newer Emacs calls obsolete still has to work in Emacs 29.
        (byte-compile-warnings '(not obsolete))
        (local (expand-file-name "local/spacemacs-latex/" bench-layer)))
    (dolist (file (directory-files local t "\\.el\\'"))
      (unless (byte-compile-file file)
        (error "Compilation failed for %s" file))))
  (dolist (file (directory-files bench-tests t "-utest\\.el\\'"))
    (load file nil t)))
(ert-run-tests-batch-and-exit)

;;; check.el ends here
