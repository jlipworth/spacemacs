;;; ocaml-merlin-itest.el --- Merlin with Company and Flycheck -*- lexical-binding: t; -*-

(require 'ert-x)

(ert-deftest ocaml-merlin-completes-with-snippets-and-updates-diagnostics ()
  (should (executable-find "ocamlmerlin"))
  (ert-with-temp-directory root
    (let ((default-directory root))
      (with-temp-file "dune-project" (insert "(lang dune 2.0)\n"))
      (with-temp-file "dune" (insert "(library (name demo))\n"))
      (with-temp-file "demo.ml" (insert "let double_for_example n = n * 2\n"))
      (should (zerop (call-process "dune" nil nil nil "build")))
      (save-window-excursion
        (let ((source (find-file-noselect "demo.ml")))
          (unwind-protect
              (progn
                (switch-to-buffer source)
                (should (bound-and-true-p merlin-mode))
                (should (bound-and-true-p company-mode))
                ;; The first buffer matters. Autoloading merlin-company
                ;; used to shadow the backend group containing snippets.
                (require 'yasnippet)
                (yas-minor-mode 1)
                (yas-define-snippets 'tuareg-mode
                                     '(("double_for_snip" "let double n = 2 * n" "Double")))
                (goto-char (point-max))
                (insert "let f = double_for_")
                (let ((company-frontends nil))
                  (unwind-protect
                      (progn
                        (company-manual-begin)
                        (should (member "double_for_example" company-candidates))
                        (should (member "double_for_snip" company-candidates)))
                    (company-abort)))
                (should (bound-and-true-p flycheck-mode))
                (should-not merlin-error-after-save)
                (should (eq (flycheck-get-checker-for-buffer) 'ocaml-merlin))
                (erase-buffer)
                (insert "let answer : int = \"oops\"\n")
                (flycheck-buffer)
                (with-timeout (5 (ert-fail "Expected a Merlin type error"))
                  (while (or (flycheck-running-p) (null flycheck-current-errors))
                    (accept-process-output nil 0.05)))
                (let ((err (car flycheck-current-errors)))
                  (should (eq 'ocaml-merlin (flycheck-error-checker err)))
                  (should (= 1 (flycheck-error-line err))))
                (erase-buffer)
                (insert "let answer = 42\n")
                (flycheck-buffer)
                (with-timeout (5 (ert-fail "Expected the type error to disappear"))
                  (while (or (flycheck-running-p) flycheck-current-errors)
                    (accept-process-output nil 0.05))))
            (with-current-buffer source (set-buffer-modified-p nil))
            (kill-buffer source)))))))

(ert-deftest ocaml-projectile-recognizes-the-outer-dune-workspace ()
  (ert-with-temp-directory root
    (let ((default-directory (file-name-as-directory root)))
      (make-directory "nested/lib" t)
      (with-temp-file "dune-workspace" (insert "(lang dune 3.0)\n"))
      (with-temp-file "nested/dune-project" (insert "(lang dune 3.0)\n"))
      (with-temp-buffer
        (setq buffer-file-name (expand-file-name "nested/lib/test.ml")
              default-directory (file-name-directory buffer-file-name))
        (normal-mode)
        ;; Projectile can load on the first project command, after mode setup.
        (should (file-equal-p root (projectile-project-root)))
        (spacemacs//ocaml-setup-project)
        (dolist (marker '("dune-project" "dune-workspace"))
          (should (= 1 (cl-count marker projectile-project-root-files :test #'equal))))))))

;;; ocaml-merlin-itest.el ends here
