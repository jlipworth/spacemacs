;;; latex-table-utest.el --- Tests for LaTeX tables  -*- lexical-binding: t; -*-

(require 'ert)
(require 'spacemacs-latex-table)

(defmacro latex-table-test--with-tsv (text &rest body)
  "Paste TEXT as TSV without accessing the system clipboard, then run BODY."
  (declare (indent 1))
  `(with-temp-buffer
     (let ((kill-ring (list ,text))
           (interprogram-paste-function nil))
       (call-interactively #'spacemacs/latex-paste-table))
     (goto-char (point-min))
     (forward-line)
     ,@body))

(ert-deftest latex-table-paste-literal-clipboard ()
  (latex-table-test--with-tsv
      (propertize "R&D\t50%\r\ndata_1\t#${}~^\\\r\n" 'face 'bold)
    (should (equal (buffer-string)
                   (concat "\\begin{tabular}{ll}\n"
                           "R\\&D & 50\\% \\\\\n"
                           "data\\_1 & \\#\\$\\{\\}\\textasciitilde{}"
                           "\\textasciicircum{}\\textbackslash{} \\\\\n"
                           "\\end{tabular}")))
    (should-not (text-property-not-all (point-min) (point-max) 'face nil))))

(ert-deftest latex-table-paste-empty-cells ()
  (latex-table-test--with-tsv "\tβ\t\r1\t\t3\r"
    (should (equal (buffer-string)
                   "\\begin{tabular}{lll}\n & β &  \\\\\n1 &  & 3 \\\\\n\\end{tabular}"))))

(ert-deftest latex-table-paste-protects-row-command-arguments ()
  (latex-table-test--with-tsv "x\ttitle\ny\t[US]\nz\t*note"
    (spacemacs/latex-edit-table 'delete-column)
    (should (equal (buffer-string)
                   (concat "\\begin{tabular}{l}\ntitle \\\\\n"
                           "{[}US] \\\\\n{*}note \\\\\n\\end{tabular}")))))

(ert-deftest latex-table-paste-raw-region-and-undo ()
  (with-temp-buffer
    (insert "Before\n$x$\t\\emph{note}\nAfter")
    (let ((original (buffer-string))
          (transient-mark-mode t)
          (current-prefix-arg '(4)))
      (goto-char (point-min))
      (forward-line)
      (push-mark (line-beginning-position 2) t t)
      (buffer-enable-undo)
      (call-interactively #'spacemacs/latex-paste-table)
      (should (equal (buffer-string)
                     (concat "Before\n\\begin{tabular}{ll}\n"
                             "$x$ & \\emph{note} \\\\\n\\end{tabular}\nAfter")))
      (undo-boundary)
      (undo-only 1)
      (should (equal original (buffer-string))))))

(ert-deftest latex-table-preview-can-be-cancelled-without-modifying-source ()
  (with-temp-buffer
    (insert "Original")
    (let ((kill-ring '("A&B\t100%"))
          (interprogram-paste-function nil)
          (current-prefix-arg '(16)))
      (unwind-protect
          (cl-letf (((symbol-function 'y-or-n-p)
                     (lambda (&rest _)
                       (with-current-buffer "*LaTeX table preview*"
                         (should (string-search "A\\&B & 100\\%" (buffer-string))))
                       nil)))
            (should-error (call-interactively #'spacemacs/latex-paste-table)
                          :type 'user-error)
            (should (equal "Original" (buffer-string))))
        (when (get-buffer "*LaTeX table preview*")
          (kill-buffer "*LaTeX table preview*"))))))

(ert-deftest latex-table-paste-refuses-invalid-data ()
  (dolist (text '("" "\r\n" "x\ty\nz" "a\tb\n\nc\td" "ok\tbad\0cell"))
    (with-temp-buffer
      (let ((kill-ring (list text))
            (interprogram-paste-function nil))
        (should-error (spacemacs/latex-paste-table) :type 'user-error)
        (should-not (buffer-modified-p))))))

(ert-deftest latex-table-paste-bad-region-stays-intact ()
  (with-temp-buffer
    (insert "x\ty\nz")
    (let ((transient-mark-mode t) (tick (buffer-chars-modified-tick)))
      (push-mark (point-min) t t)
      (should-error (spacemacs/latex-paste-table) :type 'user-error)
      (should (= tick (buffer-chars-modified-tick)))
      (should (use-region-p)))))

(ert-deftest latex-table-edit-columns-updates-spec-and-rows ()
  (latex-table-test--with-tsv "R&D\t50%\tcat\ndata_1\té\tdog"
    (save-excursion
      (goto-char (point-min))
      (search-forward "lll")
      (replace-match "lcr"))
    (search-forward "50")
    (let ((original (buffer-string)))
      (spacemacs/latex-edit-table 'insert-column-right)
      (should (equal (buffer-string)
                     (concat "\\begin{tabular}{lclr}\nR\\&D & 50\\% &  & cat \\\\\n"
                             "data\\_1 & é &  & dog \\\\\n\\end{tabular}")))
      (search-forward " & ")
      (spacemacs/latex-edit-table 'delete-column)
      (should (equal (buffer-string) original)))
    (beginning-of-line)
    (spacemacs/latex-edit-table 'delete-column)
    (end-of-line)
    (spacemacs/latex-edit-table 'delete-column)
    (should (equal (buffer-string)
                   "\\begin{tabular}{c}\n50\\% \\\\\né \\\\\n\\end{tabular}"))
    (should-error (spacemacs/latex-edit-table 'delete-column) :type 'user-error)))

(ert-deftest latex-table-edit-navigation-preserves-text-and-boundaries ()
  (latex-table-test--with-tsv "A&B\t\nfirst\tlast"
    (let ((buffer-read-only t)
          (tick (buffer-chars-modified-tick)))
      (should-error (spacemacs/latex-edit-table 'previous-cell) :type 'user-error)
      (spacemacs/latex-edit-table 'next-cell)
      (should (looking-at-p (regexp-quote " \\\\")))
      (spacemacs/latex-edit-table 'next-cell)
      (should (looking-at-p "first"))
      (spacemacs/latex-edit-table 'next-cell)
      (should (looking-at-p "last"))
      (should-error (spacemacs/latex-edit-table 'next-cell) :type 'user-error)
      (should (looking-at-p "last"))
      (dotimes (_ 3) (spacemacs/latex-edit-table 'previous-cell))
      (should (looking-at-p (regexp-quote "A\\&B")))
      (should (= tick (buffer-chars-modified-tick))))))

(ert-deftest latex-table-edit-alignment-changes-only-the-current-spec ()
  (latex-table-test--with-tsv "one\ttwo\tthree"
    (search-forward "two")
    (let ((original (buffer-string)) (start (point)))
      (dolist (case '((align-right "lrl") (align-center "lcl") (align-left "lll")))
        (spacemacs/latex-edit-table (car case))
        (should (equal (buffer-string) (string-replace "lll" (cadr case) original)))
        (should (= start (point)))))))

(ert-deftest latex-table-revalidates-after-narrowing-and-same-length-edits ()
  (latex-table-test--with-tsv "a\tb\nc\td"
    (spacemacs/latex-edit-table 'next-cell)
    (save-restriction
      (narrow-to-region (point-min) (line-beginning-position 2))
      (should-error (spacemacs/latex-edit-table 'delete-column) :type 'user-error))
    (save-excursion
      (forward-line)
      (delete-char 1)
      (insert "%"))
    (let ((text (buffer-string)))
      (should-error (spacemacs/latex-edit-table 'insert-column-right) :type 'user-error)
      (should (equal text (buffer-string))))))

(ert-deftest latex-table-edit-rows-and-undo ()
  (latex-table-test--with-tsv "\tβ\t"
    (let ((original (buffer-string)))
      (should-error (spacemacs/latex-edit-table 'delete-row) :type 'user-error)
      (spacemacs/latex-edit-table 'insert-row-below)
      (forward-line)
      (should (looking-at-p (regexp-quote " &  &  \\\\")))
      (spacemacs/latex-edit-table 'delete-row)
      (should (equal original (buffer-string)))
      (forward-line -1)
      (buffer-enable-undo)
      (spacemacs/latex-edit-table 'insert-column-right)
      (undo-boundary)
      (undo-only 1)
      (should (equal original (buffer-string))))))

(ert-deftest latex-table-edit-refuses-complex-or-malformed-input ()
  (dolist (row '("\\multicolumn{2}{l}{Heading}" "\\multirow{2}{*}{X} & Y"
                 "\\hline" "x & $a$" "missing" "x & y & z" "x & % comment"
                 "x & [US]" "x & *note"))
    (with-temp-buffer
      (insert "\\begin{tabular}{ll}\na & b \\\\\n" row " \\\\\n\\end{tabular}")
      (goto-char (point-min))
      (forward-line)
      (let ((tick (buffer-chars-modified-tick)))
        (should-error (spacemacs/latex-edit-table 'insert-column-right) :type 'user-error)
        (should (= tick (buffer-chars-modified-tick)))))))

(ert-deftest latex-table-edit-rolls-back-if-spec-is-read-only ()
  (latex-table-test--with-tsv "one\ttwo\nthree\tfour"
    (let ((original (buffer-string)))
      (save-excursion
        (goto-char (point-min))
        (search-forward "{ll}")
        (put-text-property (match-beginning 0) (point) 'read-only t))
      (should-error (spacemacs/latex-edit-table 'delete-column) :type 'text-read-only)
      (should (equal original (buffer-string))))))

;;; latex-table-utest.el ends here
