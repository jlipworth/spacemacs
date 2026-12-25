;;; latex-template-utest.el --- LaTeX starter tests  -*- lexical-binding: t; -*-

(require 'ert)
(require 'spacemacs-latex-template)

(ert-deftest latex-template-builtins-put-point-in-the-body ()
  (dolist (template '(("article" . "\\maketitle\n\nBody\n\\end{document}")
                      ("letter" . "\\opening{Dear Recipient,}\n\nBody\n\n\\closing")
                      ("beamer" . "\\begin{frame}{Frame title}\nBody\n\\end{frame}")
                      ("chapter" . "\\chapter{Chapter title}\n\nBody\n")))
    (with-temp-buffer
      (spacemacs/latex-insert-template (car template))
      (insert "Body")
      (should (string-search (cdr template) (buffer-string)))
      (if (equal (car template) "chapter")
          (should-not (string-search "\\documentclass" (buffer-string)))
        (should (string-prefix-p (format "\\documentclass{%s}" (car template))
                                 (buffer-string)))
        (should (string-suffix-p "\\end{document}\n" (buffer-string)))))))

(ert-deftest latex-template-picker-uses-literal-overrides-and-a-single-undo ()
  (with-temp-buffer
    (insert "xy")
    (goto-char 2)
    (buffer-enable-undo)
    (let ((latex-user-templates '(("article" "α$0" "`(error)`")))
          (completing-read-function
           (lambda (_prompt choices _pred match &rest _)
             (should match)
             (should (member "beamer" choices))
             (should (= 1 (seq-count (lambda (s) (equal "article" s)) choices)))
             "article")))
      (call-interactively #'spacemacs/latex-insert-template))
    (should (equal (buffer-string) "xα$0`(error)`y"))
    (should (= (point) 5))
    (undo-boundary)
    (undo-only 1)
    (should (equal (buffer-string) "xy"))
    (should (= (point) 2))))

(ert-deftest latex-template-accepts-literal-prefix-and-rejects-invalid-input ()
  (with-temp-buffer
    (let ((latex-user-templates '(("plain" "Example")
                                  ("invalid" "Before" (error "Unexpected")))))
      (spacemacs/latex-insert-template "plain")
      (should (= (point) (point-max)))
      (dolist (name '("missing" "invalid"))
        (should-error (spacemacs/latex-insert-template name) :type 'user-error))
      (should (equal "Example" (buffer-string))))))

;;; latex-template-utest.el ends here
