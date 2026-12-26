;;; google-translate-utest.el --- Google translate language tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)
(require 'use-package)

(defvar google-translate-default-source-language nil)
(defvar google-translate-default-target-language nil)

(defun spacemacs/set-leader-keys (&rest _))

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-language/packages.el"
       (file-name-directory (or load-file-name buffer-file-name))))

;; Stand-ins with the semantics of google-translate-default-ui.el.
(defvar google-translate-test-asked nil)
(defun google-translate-read-source-language (&rest _)
  (push 'source google-translate-test-asked)
  "en")
(defun google-translate-read-target-language (&rest _)
  (push 'target google-translate-test-asked)
  "fr")
(defun google-translate-read-args (override-p _reverse-p)
  (list (or (and (not override-p) google-translate-default-source-language)
            (google-translate-read-source-language))
        (or (and (not override-p) google-translate-default-target-language)
            (google-translate-read-target-language))))
(provide 'google-translate-default-ui)

(spacemacs-language/init-google-translate)

(ert-deftest spacemacs-language-set-google-translate-languages-asks-for-both ()
  (let ((google-translate-default-source-language "auto")
        (google-translate-default-target-language "de")
        google-translate-test-asked)
    (call-interactively #'spacemacs/set-google-translate-languages)
    (should (equal '(target source) google-translate-test-asked))
    (should (equal "en" google-translate-default-source-language))
    (should (equal "fr" google-translate-default-target-language))))

(ert-deftest spacemacs-language-set-google-translate-target-language-again ()
  "The target language can be changed after it has been set once."
  (let ((google-translate-default-source-language "auto")
        (google-translate-default-target-language "de")
        google-translate-test-asked)
    (call-interactively #'spacemacs/set-google-translate-target-language)
    (should (equal '(target) google-translate-test-asked))
    (should (equal "auto" google-translate-default-source-language))
    (should (equal "fr" google-translate-default-target-language))))
