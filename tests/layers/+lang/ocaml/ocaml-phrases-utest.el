;;; ocaml-phrases-utest.el --- Optional syntax tree support -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(ert-deftest ocaml-phrase-parser-is-optional-and-lazy ()
  (require 'treesit nil t)
  (with-temp-buffer
    (insert "let a = 1\nlet b = a\n")
    (setq buffer-file-name "example.ml")
    (let ((ocaml-enable-tree-sitter nil) calls)
      (cl-letf (((symbol-function 'treesit-ready-p)
                 (lambda (language quiet)
                   (should quiet)
                   (push language calls)
                   nil))
                ((symbol-function 'tuareg-beginning-of-defun)
                 (lambda (arg) (push arg calls)))
                ((symbol-function 'tuareg-discover-phrase) (lambda () '(1 10 11))))
        (spacemacs/ocaml-next-phrase)
        (spacemacs/ocaml-previous-phrase)
        (should (equal calls '(1 -1)))
        (setq ocaml-enable-tree-sitter t calls nil)
        (save-restriction
          (narrow-to-region 1 10)
          (should-not (spacemacs//ocaml-treesit-root)))
        (dolist (file '("scan.mll" "parser.mly" "init.topml" nil))
          (setq buffer-file-name file)
          (should-not (spacemacs//ocaml-treesit-root)))
        (should-not calls)
        (setq buffer-file-name "example.ml")
        (spacemacs/ocaml-mark-phrase)
        (should (equal (buffer-substring (region-beginning) (region-end)) "let a = 1"))
        (setq buffer-file-name "example.mli")
        (should-not (spacemacs//ocaml-treesit-root))
        (when (featurep 'treesit) (should (equal calls '(ocaml-interface ocaml))))))))

;;; ocaml-phrases-utest.el ends here
