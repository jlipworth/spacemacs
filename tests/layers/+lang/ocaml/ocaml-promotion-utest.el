;;; ocaml-promotion-utest.el --- Promotion safety checks -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert-x)

(ert-deftest ocaml-dune-promotion-rechecks-the-file-switch-and-correction ()
  (ert-with-temp-directory root
    (let* ((default-directory (file-name-as-directory root))
           (key (list (file-truename default-directory) "tools"))
           (file (expand-file-name "example.ml"))
           (diff "-old\n+new\n")
           source change commands)
      (with-temp-file file (insert "old\n"))
      (unwind-protect
          (with-current-buffer (setq source (find-file-noselect file))
            (cl-letf (((symbol-function 'spacemacs//ocaml-dune-run-key) (lambda () key))
                      ((symbol-function 'spacemacs//ocaml-dune-query)
                       (lambda (&rest args)
                         (push args commands)
                         (when (equal (car args) "promotion") diff)))
                      ((symbol-function 'yes-or-no-p)
                       (lambda (_)
                         (with-current-buffer source (funcall change))
                         t)))
              (setq change (lambda () (setq key (list (car key) "other"))))
              (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
              (setq change (lambda () (setq diff "-old\n+stale\n")))
              (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
              (setq change (lambda () (insert "new edit")))
              (should-error (spacemacs/ocaml-dune-promote) :type 'user-error)
              (should (equal (buffer-string) "new editold\n"))
              (should (equal (delete-dups commands)
                             '(("promotion" "diff" "--" "example.ml"))))))
        (when (buffer-live-p source)
          (with-current-buffer source (set-buffer-modified-p nil))
          (kill-buffer source))))))

(ert-deftest ocaml-dune-path-keeps-the-spelling-seen-by-dune ()
  (skip-unless (eq system-type 'darwin))
  (ert-with-temp-directory root
    (let* ((file-name-coding-system 'utf-8-unix)
           (directory "caf\u0065\u0301 tests/")
           (file (concat directory "hôtel.ml")))
      (make-directory (expand-file-name directory root))
      (with-temp-file (expand-file-name file root))
      (should (equal file (spacemacs//ocaml-dune-relative-name
                           (expand-file-name "café tests/hôtel.ml" root) root)))
      (should (equal directory (spacemacs//ocaml-dune-relative-name
                                (expand-file-name "café tests/" root) root))))))

;;; ocaml-promotion-utest.el ends here
