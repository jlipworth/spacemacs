;;; ocaml-navigation-utest.el --- OCaml navigation and editing guards -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(ert-deftest ocaml-extraction-guards-the-entire-replacement ()
  (with-temp-buffer
    (insert "let f x = x + 1")
    (should-error (spacemacs/ocaml-extract-region 11 16 "value") :type 'user-error)
    (setq-local merlin-mode t)
    (let ((original (buffer-string)) edit)
      (cl-letf (((symbol-function 'merlin-unmake-point) #'identity)
                ((symbol-function 'merlin-make-point) #'identity)
                ((symbol-function 'merlin-call)
                 (lambda (&rest _) edit)))
        (setq edit '((start . 1) (end . 16) (content . "let result = 42")))
        (should-error (spacemacs/ocaml-extract-region 11 11 "empty") :type 'user-error)
        (dolist (name '("" "_" "Upper" "two words"))
          (should-error (spacemacs/ocaml-extract-region 11 16 name) :type 'user-error))
        (dolist (reply '(nil ((start . 1) (end . 16) (content . ""))
                          ((start . 1) (end . 4) (content . "let value"))
                          ((start . 1) (end . 16) (content . "let value = *type-error*"))))
          (setq edit reply)
          (should-error (spacemacs/ocaml-extract-region 11 16 "value") :type 'user-error))
        (save-restriction
          (narrow-to-region 11 16)
          (setq edit '((start . 1) (end . 16) (content . "let value = 1")))
          (should-error (spacemacs/ocaml-extract-region 11 16 "value") :type 'user-error))
        (should (equal (buffer-string) original))))))
