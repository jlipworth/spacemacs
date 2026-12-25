;;; latex-submit-utest.el --- Tests for local submission staging  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(defvar TeX-output-dir)

(load (expand-file-name
       "../../../../layers/+lang/latex/local/spacemacs-latex/spacemacs-latex-submit.el"
       (file-name-directory (or load-file-name buffer-file-name))) nil t)

(defmacro latex-submit-test--with-paper (&rest body)
  "Run BODY in a temporary manuscript with a separate build directory."
  (declare (indent 0) (debug t))
  `(let* ((sandbox (make-temp-file "latex submission " t))
          (default-directory (expand-file-name "paper/" sandbox))
          (master (expand-file-name "main.tex"))
          (TeX-output-dir "out"))
     (unwind-protect
         (progn
           (make-directory "out" t)
           (make-directory "chapters")
           (with-temp-file master (insert "Manuscript"))
           (with-temp-file "chapters/first part.tex" (insert "Chapter"))
           (with-temp-file "out/main.fls"
             (insert "PWD " (directory-file-name default-directory) "\n"
                     "INPUT ./main.tex\nINPUT " master "\n"
                     "INPUT ./chapters/first part.tex\n"))
           (cl-letf (((symbol-function 'spacemacs//latex-master-file) (lambda () master))
                     ((symbol-function 'read-directory-name) (lambda (&rest _) sandbox)))
             ,@body))
       (delete-directory sandbox t))))

(ert-deftest latex-submit-collects-recorded-files-and-bibliography-only ()
  (latex-submit-test--with-paper
    (dolist (file '("out/main.bbl" "main.pdf" "figure.pdf" "local.bst" "ref.bib"
                    "ref2.bib" "biber.bib" "other.bib" "generated.tex" "notes.tex"))
      (with-temp-file file (insert "File")))
    (write-region "INPUT main.pdf\nINPUT ./figure.pdf\nINPUT out/main.bbl\nINPUT generated.tex\nOUTPUT ./generated.tex\n"
                  nil "out/main.fls" t 'silent)
    (with-temp-file "out/main.aux"
      (insert "\\bibdata{ref,ref2.bib}\n\\bibstyle{local}\n"))
    (with-temp-file "out/main.bcf"
      (insert "<bcf:datasource type=\"file\">biber.bib</bcf:datasource>\n"))
    (let ((TeX-output-dir (expand-file-name "out")))
      (should (equal (mapcar #'car (spacemacs//latex-submit-manifest master))
                     '("biber.bib" "chapters/first part.tex" "figure.pdf" "local.bst"
                       "main.tex" "out/main.bbl" "ref.bib" "ref2.bib"))))
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (_)
                 (should buffer-read-only)
                 (should (search-forward "even uncited entries and notes" nil t))
                 (should (search-forward "out/main.bbl -> main.bbl" nil t))
                 t)))
      (let ((dir (call-interactively #'spacemacs/latex-stage-submission)))
        (should (file-regular-p (expand-file-name "main.bbl" dir)))
        (should (file-regular-p (expand-file-name "chapters/first part.tex" dir)))
        (should-not (file-exists-p (expand-file-name "out" dir)))
        (should (file-exists-p "out/main.bbl"))))))

(ert-deftest latex-submit-compiled-bibliography-omits-whole-databases ()
  (latex-submit-test--with-paper
    (with-temp-file "out/main.aux" (insert "\\bibdata{references}\n"))
    (with-temp-file "references.bib" (insert "Private research notes"))
    (should-error (spacemacs/latex-stage-submission t) :type 'user-error)
    (with-temp-file "out/main.bbl" (insert "Compiled bibliography"))
    (write-region "INPUT out/main.bbl\n" nil "out/main.fls" t 'silent)
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (_)
                 (should (search-forward "No .bib databases" nil t))
                 (should-not (search-forward "references.bib" nil t))
                 t)))
      (let* ((current-prefix-arg '(4))
             (dir (call-interactively #'spacemacs/latex-stage-submission)))
        (should (file-regular-p (expand-file-name "main.bbl" dir)))
        (should-not (file-exists-p (expand-file-name "references.bib" dir)))
        (should (file-regular-p "references.bib"))))))

(ert-deftest latex-submit-rebuilds-a-recorded-manuscript-without-the-database ()
  (skip-unless (and (executable-find "latexmk") (executable-find "pdflatex")
                    (executable-find "bibtex")))
  (latex-submit-test--with-paper
    (with-temp-file master
      (insert "\\documentclass{article}\n\\begin{document}\n"
              "\\input{chapters/first part.tex}\n\\cite{smith}\n"
              "\\bibliographystyle{plain}\n\\bibliography{references}\n\\end{document}\n"))
    (with-temp-file "references.bib"
      (insert "@misc{smith, author={Smith, Alex}, title={A short paper}, year={2026}}\n"
              "@misc{private, title={Private notes}}\n"))
    (with-temp-buffer
      (should (zerop (call-process "latexmk" nil t nil "-norc" "-pdf" "-no-shell-escape"
                                   "-interaction=nonstopmode" "-outdir=out" "main.tex"))))
    (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
      (let ((default-directory (file-name-as-directory (spacemacs/latex-stage-submission t))))
        (should (file-regular-p "main.bbl"))
        (should-not (file-exists-p "references.bib"))
        (with-temp-buffer
          (insert-file-contents "main.bbl")
          (should (search-forward "A short paper" nil t))
          (goto-char (point-min))
          (should-not (search-forward "Private notes" nil t)))
        (with-temp-buffer
          (should (zerop (call-process "pdflatex" nil t nil "-no-shell-escape" "-halt-on-error"
                                       "-interaction=nonstopmode" "main.tex"))))
        (should (file-regular-p "main.pdf"))))))

(ert-deftest latex-submit-refuses-unsafe-records-and-links ()
  (latex-submit-test--with-paper
    (dolist (file '("../external.tex" ".hidden.tex" "passwords.tex"
                    "credentials.bib" "secrets.pdf" "todo.org" "letter.tex"))
      (with-temp-file file (insert "Private")))
    (make-symbolic-link "../external.tex" "linked.tex")
    (make-symbolic-link ".." "other")
    (add-name-to-file "../external.tex" "hard.tex")
    (dolist (name '("../external.tex" ".hidden.tex" "passwords.tex" "secrets.pdf"
                    "todo.org" "linked.tex" "other/external.tex" "hard.tex"
                    "chapters/../letter.tex" "././letter.tex" "out//letter.tex"
                    "/ssh:server:/etc/data.tex" "C:\\outside.tex" "~/outside.tex"))
      (write-region (concat "INPUT " name "\n") nil "out/main.fls" t 'silent))
    (with-temp-file "out/main.aux" (insert "\\bibdata{credentials}\n"))
    (with-temp-file "out/main.bcf"
      (insert "<bcf:datasource>letter.tex</bcf:datasource>\n"))
    (should (equal (mapcar #'car (spacemacs//latex-submit-manifest master))
                   '("chapters/first part.tex" "main.tex")))
    (let ((TeX-output-dir "../paper/out"))
      (should-error (spacemacs//latex-submit-manifest master) :type 'user-error))
    (let ((TeX-output-dir "other/paper/out"))
      (should-error (spacemacs//latex-submit-manifest master) :type 'user-error))))

(ert-deftest latex-submit-requires-corresponding-build ()
  (latex-submit-test--with-paper
    (let ((TeX-output-dir nil))
      (should-error (spacemacs//latex-submit-manifest master) :type 'user-error)
      (make-symbolic-link "out/main.fls" "main.fls")
      (should-error (spacemacs//latex-submit-manifest master) :type 'user-error)
      (delete-file "main.fls")
      (copy-file "out/main.fls" "main.fls")
      (should (equal (mapcar #'car (spacemacs//latex-submit-manifest master))
                     '("chapters/first part.tex" "main.tex")))
      (make-symbolic-link "paper" "../linked")
      (should-error (spacemacs//latex-submit-manifest
                     (expand-file-name "../linked/main.tex"))
                    :type 'user-error))
    (with-temp-file "out/main.fls" (insert "INPUT chapters/first part.tex\n"))
    (should-error (spacemacs//latex-submit-manifest master) :type 'user-error)
    (with-temp-file "out/main.fls" (insert "PWD /elsewhere\nINPUT main.tex\n"))
    (should-error (spacemacs//latex-submit-manifest master) :type 'user-error)))

(ert-deftest latex-submit-cancel-and-recheck-before-copy ()
  (latex-submit-test--with-paper
    (cl-letf (((symbol-function 'yes-or-no-p) #'ignore))
      (should-not (spacemacs/latex-stage-submission))
      (should (equal (directory-files sandbox nil "^[^.]") '("paper"))))
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (_)
                 (make-symbolic-link master "chapters/first part.tex" t)
                 t)))
      (should-error (spacemacs/latex-stage-submission) :type 'user-error)
      (should-not (directory-files-recursively sandbox "first part.tex" nil
                                               (lambda (dir)
                                                 (not (string-suffix-p "paper" dir))))))))

;;; latex-submit-utest.el ends here
