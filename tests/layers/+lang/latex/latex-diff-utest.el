;;; latex-diff-utest.el --- Tests for LaTeX revision review -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(load (expand-file-name
       "../../../../layers/+lang/latex/local/spacemacs-latex/spacemacs-latex-diff.el"
       (file-name-directory (or load-file-name buffer-file-name))) nil t)

(defun latex-diff-test--files (&rest records)
  "Parse Git ls-tree RECORDS as raw UTF-8 bytes."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (dolist (entry records)
      (insert (encode-coding-string entry 'utf-8-unix) "\0"))
    (spacemacs//latex-diff-files)))

(ert-deftest latex-diff-reads-regular-sources-only ()
  (should (equal (latex-diff-test--files
                  "100644 blob 1111\t-main file.tex"
                  "100755 blob 2222\tsections/été.ltx"
                  "100644 blob 3333\tmain.bbl"
                  "120000 blob 4444\tlinked.tex"
                  "160000 commit 5555\tother.tex"
                  "100644 blob 6666\tphoto.pdf")
                 '(("3333" . "main.bbl") ("2222" . "sections/été.ltx")
                   ("1111" . "-main file.tex")))))

(ert-deftest latex-diff-refuses-unsafe-snapshot-paths ()
  (dolist (path '("../e.tex" "a/../../e.tex" "./e.tex" "dir//e.tex" "/e.tex"
                  "~/e.tex" "C:/e.tex" "a\\e.tex" "/ssh:host:/e.tex" "a\ne.tex"))
    (should-error (latex-diff-test--files (concat "100644 blob 1111\t" path)))))

(ert-deftest latex-diff-writes-verbatim-and-checks-blob-boundaries ()
  (let* ((root (make-temp-file "latex-diff-test-" t))
         (stage (expand-file-name "revision" root))
         (file "sec/one.tex")
         (blob (cons "abcd" file))
         (text (encode-coding-string "Été\r\n" 'utf-8-unix)))
    (unwind-protect
        (with-temp-buffer
          (set-buffer-multibyte nil)
          (insert "abcd blob 100\n" text)
          (goto-char (point-min))
          (should-error (spacemacs//latex-diff-write stage blob))
          (should-not (file-exists-p (expand-file-name file stage)))
          (erase-buffer)
          (insert (format "abcd blob %d\n" (length text)) text "\n")
          (goto-char (point-min))
          (should-error (spacemacs//latex-diff-write stage '("abcd" . "../outside.tex")))
          (should-not (file-exists-p (expand-file-name "outside.tex" root)))
          (spacemacs//latex-diff-write stage blob)
          (goto-char (point-min))
          (should-error (spacemacs//latex-diff-write stage blob))
          (erase-buffer)
          (insert-file-contents-literally (expand-file-name file stage))
          (should (equal (buffer-string) text)))
      (delete-directory root t))))

(ert-deftest latex-diff-rejects-remote-projects-invalid-options-and-missing-tools ()
  (let ((master "/ssh:host:/paper.tex"))
    (cl-letf (((symbol-function 'spacemacs//latex-master-file) (lambda () master)))
      (should-error (spacemacs/latex-diff-revisions "HEAD^" "HEAD") :type 'user-error)
      (setq master (expand-file-name "paper.tex" temporary-file-directory))
      (cl-letf (((symbol-function 'executable-find)
                 (lambda (&rest _) (ert-fail "Unexpected tool lookup"))))
        (dolist (ref '("-h" "--help" "" "HEAD\nHEAD" "HEAD\0"))
          (should-error (spacemacs/latex-diff-revisions "HEAD" ref) :type 'user-error)))
      (cl-letf (((symbol-function 'executable-find)
                 (lambda (name) (and (equal name "git") "git"))))
        (should-error (spacemacs/latex-diff-revisions "HEAD^" "HEAD") :type 'user-error))
      (let ((exec-path '(nil ".")))
        (cl-letf (((symbol-function 'executable-find)
                   (lambda (_name) (should-not exec-path) nil)))
          (should-error (spacemacs/latex-diff-revisions "HEAD^" "HEAD") :type 'user-error))))))

(defmacro latex-diff-test--with-git (&rest body)
  "Run BODY in a throwaway Git repository with no inherited Git settings."
  (declare (indent 0) (debug t))
  `(let* ((git (or (executable-find "git") (ert-skip "Git is required")))
          (temporary-file-directory (file-name-as-directory (make-temp-file "latex git " t)))
          (default-directory (expand-file-name "repo/" temporary-file-directory))
          (master (expand-file-name "paper dir/-main file.tex"))
          (process-environment
           (append '("GIT_CONFIG_NOSYSTEM=1") (list (concat "GIT_CONFIG_GLOBAL=" null-device))
                   (cl-remove-if (lambda (s) (string-prefix-p "GIT_" s)) process-environment)))
          result)
     (unwind-protect
         (cl-labels ((run-git (&rest args)
                       (should (zerop (apply #'call-process git nil nil nil
                                             "-c" "user.name=Test" "-c" "user.email=t@example.org"
                                             "-c" "core.hooksPath=/dev/null" args)))))
           (make-directory (file-name-directory master) t)
           (run-git "init" "-q")
           (cl-letf (((symbol-function 'spacemacs//latex-master-file) (lambda () master))
                     ((symbol-function 'display-buffer) #'ignore))
             ,@body)
           (should-not (directory-files temporary-file-directory nil "^latex-diff-")))
       (when (buffer-live-p result) (kill-buffer result))
       (delete-directory temporary-file-directory t))))

(defun latex-diff-test--wait (buffer)
  "Wait up to ten seconds for BUFFER to finish comparison."
  (with-current-buffer buffer
    (let ((limit (+ (float-time) 10)))
      (while (and (string-prefix-p "Comparing" header-line-format) (< (float-time) limit))
        (accept-process-output nil 0.01))
      (should-not (string-prefix-p "Comparing" header-line-format)))))

(ert-deftest latex-diff-cleans-up-cancelled-and-failed-reviews ()
  (latex-diff-test--with-git
    ;; Neither run should get as far as invoking latexdiff.
    (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) git)))
      (setq result (spacemacs/latex-diff-revisions "HEAD^" "HEAD"))
      (kill-buffer result)
      (should-not (directory-files temporary-file-directory nil "^latex-diff-"))
      (setq result (spacemacs/latex-diff-revisions "bad; echo x" "HEAD"))
      (latex-diff-test--wait result)
      (with-current-buffer result
        (should (string-match-p "failed" header-line-format))
        (should (string-match-p "git.*failed" (buffer-string)))))))

(ert-deftest latex-diff-compares-committed-includes-without-checkout ()
  (skip-unless (or (executable-find "latexdiff") (executable-find "latexdiff-so")))
  (latex-diff-test--with-git
    (with-temp-file master
      (insert "\\documentclass{article}\n\\begin{document}\n"
              "\\input{chapter}\n\\end{document}\n"))
    (with-temp-file ".gitattributes" (insert "*.tex filter=review export-ignore\n"))
    (dolist (word '("before" "after"))
      (with-temp-file "paper dir/chapter.tex" (insert "The " word " text.\n"))
      (run-git "add" ".")
      (run-git "commit" "-qm" word))
    ;; A checkout would fail and an archive would omit all TeX sources.
    (run-git "config" "filter.review.smudge" "false")
    (run-git "config" "filter.review.required" "true")
    (with-temp-file "paper dir/chapter.tex" (insert "dirty"))
    (setq result (spacemacs/latex-diff-revisions "HEAD^" "HEAD"))
    (latex-diff-test--wait result)
    (with-current-buffer result
      (should buffer-read-only)
      (should-not buffer-file-name)
      (should (search-forward "\\DIFdel{before" nil t))
      (should (search-forward "\\DIFadd{after" nil t))
      (should-not (string-match-p "dirty" (buffer-string))))
    (with-temp-buffer
      (insert-file-contents "paper dir/chapter.tex")
      (should (equal (buffer-string) "dirty")))))

(ert-deftest latex-diff-requires-trust-before-pdf-review ()
  (let (asked)
    (cl-letf (((symbol-function 'spacemacs//latex-master-file)
               (lambda () (expand-file-name "paper.tex" temporary-file-directory)))
              ((symbol-function 'yes-or-no-p) (lambda (_) (setq asked t) nil))
              ((symbol-function 'executable-find) (lambda (&rest _) (ert-fail "Tool lookup"))))
      (should-error (spacemacs/latex-diff-revisions "HEAD^" "HEAD" t) :type 'user-error)
      (should asked))))

(ert-deftest latex-diff-failed-pdf-setup-keeps-one-copy-of-the-markup ()
  (skip-unless (or (executable-find "latexdiff") (executable-find "latexdiff-so")))
  (latex-diff-test--with-git
    (dolist (word '("before" "after"))
      (with-temp-file master
        (insert "\\documentclass{article}\n\\begin{document}\nCafé " word ".\n\\end{document}\n"))
      (run-git "add" ".")
      (run-git "commit" "-qm" word))
    (let ((find (symbol-function 'executable-find))
          (temp (symbol-function 'make-temp-file)))
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t))
                ((symbol-function 'executable-find)
                 (lambda (name &rest args)
                   (if (equal name "pdflatex") git (apply find name args))))
                ((symbol-function 'make-temp-file)
                 (lambda (prefix &rest args)
                   (if (string-suffix-p "/review-" prefix)
                       (error "Cannot create PDF directory")
                     (apply temp prefix args)))))
        (setq result (spacemacs/latex-diff-revisions "HEAD^" "HEAD" t))
        (latex-diff-test--wait result)))
    (with-current-buffer result
      (should (string-match-p "failed" header-line-format))
      (should (search-forward "Cannot create PDF directory" nil t))
      (should (= 1 (count-matches (regexp-quote "\\DIFadd{after"))))
      (should (search-forward "Café" nil t)))))

(ert-deftest latex-diff-saves-exact-pdf-bytes-without-overwrite ()
  (let* ((dir (make-temp-file "latex pdf " t))
         (pdf (expand-file-name "input.pdf" dir))
         (saved (expand-file-name "saved.pdf" dir))
         (bytes (concat "%PDF-1.5\n" (unibyte-string 0 13 10 128 255)))
         (coding-system-for-write 'no-conversion))
    (unwind-protect
        (with-temp-buffer
          (special-mode)
          (write-region bytes nil pdf nil 'silent)
          (spacemacs//latex-diff-attach-pdf pdf)
          (delete-file pdf)
          (funcall (local-key-binding (kbd "C-c C-w")) saved)
          (should-error (funcall (local-key-binding "w") saved) :type 'file-already-exists)
          (with-temp-buffer
            (set-buffer-multibyte nil)
            (insert-file-contents-literally saved)
            (should (equal bytes (buffer-string)))))
      (delete-directory dir t))))

(ert-deftest latex-diff-pdf-renders-committed-class-and-binary-graphic ()
  (skip-unless (and (executable-find "pdflatex")
                    (or (executable-find "latexdiff") (executable-find "latexdiff-so"))))
  (latex-diff-test--with-git
    (with-temp-file "paper dir/localpaper.cls"
      (insert "\\ProvidesClass{localpaper}\n\\LoadClass{article}\n\\RequirePackage{graphicx}\n"
              "\\ifnum\\pdfshellescape>0 \\errmessage{Shell escape enabled}\\fi\n"))
    (let ((coding-system-for-write 'no-conversion))
      (write-region
       (base64-decode-string
        (concat "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAA"
                "DElEQVR4nGNQSGgAAAGkAQG5hcRHAAAAAElFTkSuQmCC"))
       nil "paper dir/pixel.png" nil 'silent))
    (dolist (word '("before" "after"))
      (with-temp-file master
        (insert "\\documentclass{localpaper}\n\\begin{document}\nThe " word " text.\n"
                "\\includegraphics{pixel.png}\n\\end{document}\n"))
      (run-git "add" ".")
      (run-git "commit" "-qm" word))
    (with-temp-file "paper dir/pixel.png" (insert "dirty"))
    (let ((saved (expand-file-name "review.pdf" temporary-file-directory))
          (files (directory-files "paper dir")))
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t)))
        (setq result (spacemacs/latex-diff-revisions "HEAD^" "HEAD" t)))
      (latex-diff-test--wait result)
      (with-current-buffer result
        (should (string-match-p "w saves PDF" header-line-format))
        (should (search-forward "\\DIFadd{after" nil t))
        (funcall (local-key-binding "w") saved))
      (should (equal files (directory-files "paper dir")))
      (with-temp-buffer
        (set-buffer-multibyte nil)
        (insert-file-contents-literally saved)
        (should (looking-at "%PDF-"))
        (should (search-forward "%%EOF" nil t))))))

;;; latex-diff-utest.el ends here
