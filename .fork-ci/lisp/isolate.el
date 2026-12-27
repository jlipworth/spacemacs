;;; isolate.el --- Keep an Emacs inside its disposable runtime -*- lexical-binding: t; -*-
;; Loaded before anything else, also in the Emacs processes of the Makefiles.

(require 'cl-lib)

(defun ci--load-without-installing (load)
  (cl-letf (((symbol-function 'configuration-layer//install-package)
             (lambda (_pkg name &rest _)
               (message "(Spacemacs) Error: CI: package %s is not installed" name)))
            ((symbol-function 'configuration-layer/retrieve-package-archives) #'ignore)
            ((symbol-function 'configuration-layer/delete-orphan-packages) #'ignore)
            ((symbol-function 'configuration-layer//delete-packages-shadowing-built-ins) #'ignore))
    (funcall load)))

(let ((runtime (file-name-as-directory (file-truename (getenv "CI_RUNTIME"))))
      (dir (file-name-as-directory (getenv "CI_EMACSD"))))
  (unless (string-prefix-p runtime (file-truename dir))
    (error "CI: %s is outside %s" dir runtime))
  (setq user-emacs-directory dir
        native-comp-jit-compilation nil
        ;; Mocking a primitive compiles a trampoline: share them.
        native-comp-enable-subr-trampolines (concat runtime "trampolines/"))
  ;; The trash of macOS is that of the user, whatever HOME is.
  (fmakunbound 'system-move-file-to-trash)
  (setq trash-directory (concat runtime "trash/"))
  (when (boundp 'native-comp-eln-load-path)
    (startup-redirect-eln-cache (expand-file-name "eln-cache/" dir)))
  ;; Only the install step may install or delete packages. Starting with a
  ;; package missing then fails instead of downloading something else. This wraps
  ;; the whole load, so tests of the functions themselves are not affected.
  (unless (getenv "CI_INSTALL")
    (with-eval-after-load 'core-configuration-layer
      (advice-add 'configuration-layer//load :around #'ci--load-without-installing)))
  (with-eval-after-load 'package
    (unless (string-prefix-p runtime (file-truename package-user-dir))
      (setq package-user-dir (expand-file-name "elpa/" dir)))))

;; Tell suites.py the result of each test. The printed ones can be torn apart by
;; the messages of the tests.
(defun ci--note-test-results (stats)
  (let ((coding-system-for-write 'utf-8))
    (cl-loop
     for test across (ert--stats-tests stats)
     for result across (ert--stats-test-results stats) do
     (write-region
      (format "{\"check\":\"%s\",\"detail\":\"%s\"}\n"
              (cond ((null result) "did not run")
                    ((ert-test-skipped-p result) "skipped")
                    ((ert-test-result-expected-p test result) "passed")
                    (t "failed"))
              (ert-test-name test))
      nil (getenv "CI_RESULTS") t 'silent)))
  stats)
(with-eval-after-load 'ert
  (advice-add 'ert-run-tests-batch :filter-return #'ci--note-test-results)
  ;; tests --each: run only this one.
  (when-let* ((test (getenv "CI_TEST")))
    (advice-add 'ert-run-tests-batch :filter-args (lambda (_) (list (intern test))))))
