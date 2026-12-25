;;; latex-cite-utest.el --- Tests for LaTeX citation insertion  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'tex)
(require 'latex)
(require 'spacemacs-latex-cite)
(require 'reftex-cite)

(declare-function bibtex/post-init-auctex "ext:packages")

(defun latex-cite-test--insert (sample &optional entries)
  "Insert ENTRIES at | in SAMPLE using RefTeX without the interactive picker."
  (with-temp-buffer
    (let ((LaTeX-mode-hook nil)) (LaTeX-mode))
    (insert sample)
    (goto-char (point-min))
    (search-forward "|")
    (delete-char -1)
    (cl-letf (((symbol-function 'reftex-offer-bib-menu)
               (lambda () (or entries '(("alpha" ("&key" . "alpha")))))))
      (call-interactively #'spacemacs/latex-insert-citation))
    (buffer-string)))

(ert-deftest latex-cite-respects-reftex-format-outside-key-list ()
  (let ((reftex-cite-format "\\autocite{%l}"))
    (dolist (sample '("\\emph{see |}" "\\cite{a} |" "\\citetext{see |}" "\\cite{a} {see |}"))
      (should (equal (latex-cite-test--insert sample)
                     (string-replace "|" "\\autocite{alpha}" sample))))))

(ert-deftest latex-cite-inserts-bare-keys-without-duplicate-commas ()
  (let ((case-fold-search nil)
        (reftex-cite-format 'natbib)
        (reftex-cite-key-separator ", "))
    (dolist (sample '(("\\cite{|}" . "\\cite{alpha}")
                      ("\\cite{a|}" . "\\cite{a, alpha}")
                      ("\\cite{a, |b}" . "\\cite{a, alpha, b}")
                      ("\\cite{a,\n  |}" . "\\cite{a,\n  alpha}")
                      ("\\cite{a, % note\n |}" . "\\cite{a, % note\n alpha}")
                      ("\\cite{a, |" . "\\cite{a, alpha")
                      ("\\citep*[see][p. 7]{ | }" . "\\citep*[see][p. 7]{ alpha }")
                      ("\\Citep{a, |}" . "\\Citep{a, alpha}")
                      ("\\parencite [see] {|}" . "\\parencite [see] {alpha}")
                      ("\\parencite [see] {|" . "\\parencite [see] {alpha")
                      ("\\parencites{a}[p. 3]{|}" . "\\parencites{a}[p. 3]{alpha}")
                      ("\\footcitetexts{a}{|}" . "\\footcitetexts{a}{alpha}")
                      ("\\volcite{1}{|}" . "\\volcite{1}{alpha}")
                      ("\\bibentry{|}" . "\\bibentry{alpha}")))
      (should (equal (latex-cite-test--insert (car sample)) (cdr sample))))))

(ert-deftest latex-cite-accepts-reftex-multiple-and-manual-keys ()
  (let ((reftex-cite-key-separator ","))
    (should (equal (latex-cite-test--insert
                    "\\nocite{|}" '(("a" ("&key" . "a")) ("b" ("&key" . "b"))))
                   "\\nocite{a,b}"))
    (should (equal (latex-cite-test--insert "\\textcite{a, |}" "unlisted")
                   "\\textcite{a, unlisted}"))))

(ert-deftest latex-cite-protects-optional-notes-and-existing-keys ()
  (dolist (sample '("\\citep[see |]{key}" "\\cite{doe:20|21}"))
    (should-error (latex-cite-test--insert sample) :type 'user-error)))

(unless (fboundp 'bibtex/post-init-auctex)
  (load (expand-file-name "../../../../layers/+lang/bibtex/packages.el"
                          (file-name-directory (or load-file-name buffer-file-name)))
        nil t))

(ert-deftest latex-cite-bibtex-defers-to-latex-bindings ()
  (dolist (latex-enabled '(nil t))
    (let (bindings)
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                 (lambda (layer) (and latex-enabled (eq layer 'latex))))
                ((symbol-function 'spacemacs/set-leader-keys-for-major-mode)
                 (lambda (&rest keys) (push keys bindings))))
        (bibtex/post-init-auctex))
      (should (equal bindings
                     (unless latex-enabled '((latex-mode "ic" org-ref-insert-link))))))))

;;; latex-cite-utest.el ends here
