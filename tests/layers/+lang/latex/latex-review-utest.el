;;; latex-review-utest.el --- LaTeX outline and reference tests -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'tex)
(require 'latex)
(require 'spacemacs-latex-review)
(require 'reftex-toc)

(defmacro latex-review-test--with-document (&rest body)
  "Run BODY with a multi-file document and a fresh RefTeX outline."
  (declare (indent 0))
  `(save-window-excursion
     (let* ((dir (make-temp-file "latex-review-" t))
            (master (expand-file-name "main.tex" dir))
            (chapter (expand-file-name "chapter.tex" dir))
            (old-toc (get-buffer "*toc*"))
            (reftex-save-parse-info nil)
            (reftex-auto-view-crossref nil)
            (reftex-toc-return-marker (make-marker))
            (reftex-last-toc-file nil)
            (reftex-last-toc-master nil))
       (when old-toc (with-current-buffer old-toc (rename-buffer " *old toc*" t)))
       (unwind-protect
           (progn
             (with-temp-file master
               (insert "\\documentclass{article}\n\\begin{document}\n"
                       "\\section{Intro}\\label{shared}\n"
                       "% \\label{unique}\n"
                       "\\input{chapter}\n\\end{document}\n"))
             (with-temp-file chapter
               (insert "\\section{Findings}\\label{shared}\n"
                       "\\subsection{More}\\label{unique}\n"))
             (switch-to-buffer (find-file-noselect master))
             (LaTeX-mode)
             (setq-local TeX-master t)
             (reftex-mode 1)
             ,@body)
         (dolist (buffer (list (get-buffer "*toc*") (get-file-buffer chapter)
                               (get-file-buffer master)))
           (when buffer
             (with-current-buffer buffer (set-buffer-modified-p nil))
             (kill-buffer buffer)))
         (when old-toc (with-current-buffer old-toc (rename-buffer "*toc*")))
         (delete-directory dir t)))))

(ert-deftest latex-review-outline-keeps-side-window-and-reuses-index ()
  (latex-review-test--with-document
    (let ((source (selected-window)))
      (spacemacs/latex-toggle-outline)
      (should (eq major-mode 'reftex-toc-mode))
      (should (eq (window-parameter nil 'window-side) 'left))
      (goto-char (point-min))
      (search-forward "Findings")
      (reftex-toc-goto-line)
      (should (equal buffer-file-name chapter))
      (should (get-buffer-window "*toc*"))
      (select-window source)
      (switch-to-buffer (get-file-buffer master))
      (cl-letf (((symbol-function 'reftex-do-parse)
                 (lambda (&rest _) (ert-fail "Unexpected reparse"))))
        (spacemacs/latex-toggle-outline)
        (should-not (get-buffer-window "*toc*"))
        (spacemacs/latex-toggle-outline)
        (should (get-buffer-window "*toc*")))
      (select-window source)
      (goto-char (point-min))
      (search-forward "Intro")
      (replace-match "New section")
      (let ((current-prefix-arg '(4))) (spacemacs/latex-toggle-outline))
      (should (string-match-p "New section" (buffer-string))))))

(ert-deftest latex-review-outline-switches-documents-and-preserves-other-windows ()
  (latex-review-test--with-document
    (let* ((source (selected-window))
           (other (split-window-below))
           (reftex-toc-keep-other-windows nil))
      (spacemacs/latex-toggle-outline)
      (should (string-match-p "Intro" (buffer-string)))
      (let ((sidebar (selected-window)))
        (select-window source)
        (switch-to-buffer (find-file-noselect chapter))
        (LaTeX-mode)
        (setq-local TeX-master t)
        (reftex-mode 1)
        (spacemacs/latex-toggle-outline)
        (should (eq sidebar (selected-window)))
        (should (string-match-p "Findings" (buffer-string)))
        (should-not (string-match-p "Intro" (buffer-string)))
        (reftex-toc-quit)
        (should (window-live-p other))
        (should (eq (window-buffer other) (get-file-buffer master)))))))

(ert-deftest latex-review-outline-cleans-up-after-failed-scan ()
  (latex-review-test--with-document
    (cl-letf (((symbol-function 'reftex-toc) (lambda () (user-error "Test"))))
      (should-error (spacemacs/latex-toggle-outline) :type 'user-error))
    (should-not (get-buffer "*toc*"))
    (with-current-buffer (get-buffer-create "*toc*") (insert "Unrelated"))
    (should-error (spacemacs/latex-toggle-outline) :type 'user-error)
    (should-error (spacemacs/latex-review-references) :type 'user-error)
    (should (equal (with-current-buffer "*toc*" (buffer-string)) "Unrelated"))))

(ert-deftest latex-review-duplicates-use-index-and-jump-to-selected-chapter ()
  (latex-review-test--with-document
    (reftex-access-scan-info)
    (cl-letf (((symbol-function 'reftex-do-parse)
               (lambda (&rest _) (ert-fail "Unexpected reparse")))
              ((symbol-function 'completing-read)
               (lambda (_prompt table &rest _)
                 (should (equal (sort (all-completions "" table) #'string<)
                                '("shared  chapter.tex" "shared  main.tex")))
                 "shared  chapter.tex")))
      (spacemacs/latex-review-references)
      (should (equal buffer-file-name chapter))
      (should (= (line-number-at-pos) 1)))))

(ert-deftest latex-review-duplicates-in-one-file-have-distinct-destinations ()
  (latex-review-test--with-document
    (with-temp-file chapter
      (insert "\\section{One}\\label{duplicate}\n"
              "% \\label{duplicate}\n"
              "\\section{Two}\\label{duplicate}\n"
              "\\begin{frame}[label=duplicate]{Three}\\end{frame}\n"))
    (reftex-access-scan-info)
    (dolist (jump '((2 . 3) (1 . 1) (3 . 4)))
      (switch-to-buffer (get-file-buffer master))
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt table &rest _)
                   (should (equal (sort (all-completions "" table) #'string<)
                                  '("duplicate  chapter.tex  #1"
                                    "duplicate  chapter.tex  #2"
                                    "duplicate  chapter.tex  #3")))
                   (format "duplicate  chapter.tex  #%d" (car jump)))))
        (spacemacs/latex-review-references t))
      (should (equal buffer-file-name chapter))
      (should (= (line-number-at-pos) (cdr jump)))
      (should (looking-at "duplicate[]}]")))))

(ert-deftest latex-review-groups-occurrences-by-both-label-and-file ()
  (let ((reftex-docstruct-symbol (make-symbol "document"))
        (default-directory temporary-file-directory)
        (one (expand-file-name "one.tex" temporary-file-directory))
        (two (expand-file-name "two.tex" temporary-file-directory)))
    (set reftex-docstruct-symbol
         `(("x" "s" "" ,one) ("y" "s" "" ,one) ("x" "s" "" ,two)
           ("x" "s" "" ,one) ("y" "s" "" ,two) ("y" "s" "" ,two t)))
    (let ((completing-read-function
           (lambda (_ table &rest _)
             (should (equal (sort (all-completions "" table) #'string<)
                            '("x  one.tex  #1" "x  one.tex  #2" "x  two.tex"
                              "y  one.tex" "y  two.tex")))
             "")))
      (spacemacs//latex-review-duplicate-labels))))

(ert-deftest latex-review-jump-uses-unsaved-source-without-opening-chapters ()
  (latex-review-test--with-document
    (goto-char (point-max))
    (insert "\\begin{frame}{Energy}\n\\frametitle{Trends}\n"
            "\\captionof{table}{Prices}\n\\todo{Check units}\n% FIXME sources\n"
            "% \\caption{Disabled}\nPlain TODO text\n\\\\caption{Escaped}\n"
            "\\begin{verbatim}\n\\caption{Example}\n\\end{verbatim}\n")
    (cl-letf (((symbol-function 'reftex-do-parse)
               (lambda (&rest _) (ert-fail "Unexpected indexing")))
              ((symbol-function 'completing-read)
               (lambda (_prompt table &rest _)
                 (let ((names (all-completions "" table)))
                   (should (= (length names) 5))
                   (should-not (get-file-buffer chapter))
                   (cl-find-if (lambda (s) (string-suffix-p "FIXME sources" s))
                               names)))))
      (spacemacs/latex-jump-to-item)
      (should (looking-at "FIXME sources"))
      (should (buffer-modified-p)))))

(ert-deftest latex-review-jump-prefers-live-chapters-to-cached-captions ()
  (latex-review-test--with-document
    (with-temp-file chapter
      (insert "\\begin{figure}\n\\caption{Chart}\\label{photo}\n\\end{figure}\n"
              "\\begin{table}\n\\caption{Totals}\\label{stats}\n\\end{table}\n"))
    (let ((reftex-keep-temporary-buffers nil)) (reftex-access-scan-info))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt table &rest _)
                 (should-not (get-file-buffer chapter))
                 (should (equal (sort (all-completions "" table) #'string<)
                                '("chapter.tex  Figure  photo  Chart"
                                  "chapter.tex  Table  stats  Totals")))
                 "chapter.tex  Table  stats  Totals")))
      (spacemacs/latex-jump-to-item))
    (should (equal buffer-file-name chapter))
    (should (= (line-number-at-pos) 5))
    (goto-char (point-max))
    (insert "% TODO verify totals\n")
    (switch-to-buffer (get-file-buffer master))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt table &rest _)
                 (let ((names (all-completions "" table)))
                   (should (= (length names) 3))
                   (should (member "chapter.tex:7:3  TODO verify totals" names))
                   "chapter.tex:7:3  TODO verify totals"))))
      (spacemacs/latex-jump-to-item))
    (should (equal buffer-file-name chapter))
    (should (looking-at "TODO verify totals"))))

(ert-deftest latex-review-texlab-diagnostics-are-cached-and-document-local ()
  (with-temp-buffer
    (setq buffer-file-name "/main.tex")
    (setq-local lsp-mode t)
    (let ((reftex-docstruct-symbol (make-symbol "document"))
          (cache (make-hash-table :test 'equal))
          items)
      (set reftex-docstruct-symbol '((bof "/main.tex") (bof "/chapter.tex")
                                     (bib "/one.bib" "/two.bib") (bib "/one.bib")))
      (cl-letf (((symbol-function 'lsp-find-workspace)
                 (lambda (id _file) (eq id 'texlab2)))
                ((symbol-function 'lsp-diagnostics)
                 (lambda (local) (should local) cache))
                ((symbol-function 'lsp-get) #'plist-get)
                ((symbol-function 'lsp-show-xrefs)
                 (lambda (xrefs _action refs) (should refs) (setq items xrefs)))
                ((symbol-function 'reftex-access-scan-info)
                 (lambda () (should (> (hash-table-count cache) 0)))))
        (spacemacs/latex-review-references)
        (should-not items)
        (dolist (pair '(("/main.tex" 10 11 3) ("/chapter.tex" 14 9)
                        ("/one.bib" 12) ("/two.bib" 13) ("/other.tex" 11)))
          (puthash (car pair)
                   (cons '(:source "chktex" :code 10
                           :range (:start (:line 7 :character 1)))
                         (mapcar (lambda (code)
                                   (list :source "texlab" :code code
                                         :range '(:start (:line 3 :character 9))))
                                 (cdr pair)))
                   cache))
        (spacemacs/latex-review-references)
        (should (equal (mapcar #'xref-item-summary items)
                       '("Undefined label" "Undefined citation" "Duplicate label"
                         "Unused label" "Unused bibliography entry"
                         "Duplicate bibliography key")))
        (let ((loc (xref-item-location (car items))))
          (should (equal (xref-file-location-file loc) "/main.tex"))
          (should (= (xref-file-location-line loc) 4))
          (should (= (xref-file-location-column loc) 9)))))))

;;; latex-review-utest.el ends here
