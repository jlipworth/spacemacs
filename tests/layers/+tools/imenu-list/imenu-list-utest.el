;;; imenu-list-utest.el --- Unit tests for the imenu-list layer  -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)

(load (expand-file-name
       "../../../../layers/+tools/imenu-list/funcs.el"
       (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(ert-deftest test-imenu-list-smart-focus-loads-imenu-list ()
  "The command works before anything else has loaded `imenu-list'."
  (let ((dir (make-temp-file "imenu-list-test" t))
        toggled)
    (unwind-protect
        (let ((load-path (cons dir load-path)))
          (should-not (boundp 'imenu-list-buffer-name))
          (with-temp-file (expand-file-name "imenu-list.el" dir)
            (insert ";;; -*- lexical-binding: t -*-\n"
                    "(defvar imenu-list-buffer-name \"*Ilist*\")\n"
                    "(provide 'imenu-list)\n"))
          (cl-letf (((symbol-function 'imenu-list-smart-toggle)
                     (lambda () (setq toggled t))))
            (spacemacs/imenu-list-smart-focus))
          (should toggled))
      (delete-directory dir t))))
