;;; toml-utest.el --- Unit tests for the TOML layer -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(defun toml-test--mode (name)
  "Return the major mode of a new file called NAME."
  (let* ((root (make-temp-file "toml-utest" t))
         (file (expand-file-name name root)))
    (make-directory (file-name-directory file) t)
    (let ((buffer (find-file-noselect file)))
      (unwind-protect
          (buffer-local-value 'major-mode buffer)
        (kill-buffer buffer)
        (delete-directory root t)))))

(ert-deftest toml-files-open-in-toml-mode ()
  (dolist (name '("a.toml" "Cargo.lock" ".cargo/config"))
    (should (equal (cons name (toml-test--mode name)) (cons name 'toml-mode))))
  (dolist (name '("config" "cargo/config" "a.lock"))
    (should-not (eq (toml-test--mode name) 'toml-mode))))

;;; toml-utest.el ends here
