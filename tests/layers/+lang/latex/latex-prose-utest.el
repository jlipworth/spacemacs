;;; latex-prose-utest.el --- Tests for LaTeX proofreading  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'flyspell)
(require 'tex)
(require 'latex)

(declare-function latex/post-init-flycheck "ext:packages" ())
(declare-function spell-checking/add-flyspell-hook "ext:funcs" (hook))
(declare-function spacemacs/latex-check-prose "spacemacs-latex-prose" (beg end))

(defvar latex-packages)
(defvar syntax-checking-enable-by-default)
(defvar flycheck-global-modes)
(defvar spell-checking-enable-by-default)
(defvar flyspell-word)

(let ((root (expand-file-name "../../../../layers/"
                              (file-name-directory (or load-file-name buffer-file-name)))))
  (load (expand-file-name "+checkers/syntax-checking/funcs.el" root) nil t)
  (load (expand-file-name "+checkers/spell-checking/funcs.el" root) nil t)
  (load (expand-file-name "+lang/latex/local/spacemacs-latex/spacemacs-latex-prose.el"
                          root) nil t)
  ;; The checker registrations do not need Spacemacs' use-package keywords.
  (cl-letf (((symbol-function 'use-package) nil))
    (load (expand-file-name "+lang/latex/packages.el" root) nil t)))

(ert-deftest latex-prose-flycheck-registers-both-major-modes-when-enabled ()
  (dolist (syntax-checking-enable-by-default '(nil t))
    (let ((flycheck-global-modes '(other-mode)))
      (latex/post-init-flycheck)
      (should (memq 'other-mode flycheck-global-modes))
      (dolist (mode '(latex-mode LaTeX-mode))
        (should (eq (and (memq mode flycheck-global-modes) t)
                    syntax-checking-enable-by-default))))))

(ert-deftest latex-prose-inherits-flyspell-once-or-not-at-all ()
  (dolist (spell-checking-enable-by-default '(nil t))
    (let ((text-mode-hook nil)
          (TeX-mode-hook nil)
          (LaTeX-mode-hook nil)
          (starts 0))
      ;; Mirror spell-checking/init-flyspell without starting a dictionary.
      (spell-checking/add-flyspell-hook 'text-mode-hook)
      (when (and (memq 'flyspell latex-packages)
                 (fboundp 'latex/post-init-flyspell))
        (latex/post-init-flyspell))
      (cl-letf (((symbol-function 'flyspell-mode)
                 (lambda (&rest _) (cl-incf starts))))
        (with-temp-buffer
          (LaTeX-mode)
          (should (eq ispell-parser 'tex))
          (should (= starts (if spell-checking-enable-by-default 1 0))))))))

(defun latex-prose-test--all-unknown (_beg _end)
  "Exercise Flyspell's real word checks, treating every word as misspelled.
Include words outside the selection to exercise Flyspell's boundary cases."
  (let ((flyspell-mark-duplications-flag nil)
        (flyspell-duplicate-distance 0)
        candidate)
    (cl-letf (((symbol-function 'ispell-set-spellchecker-params) #'ignore)
              ((symbol-function 'flyspell-accept-buffer-local-defs) #'ignore)
              ((symbol-function 'flyspell-get-word) (lambda (&rest _) candidate)))
      (save-excursion
        (goto-char (point-min))
        (while (re-search-forward "[[:alpha:]]+" nil t)
          (setq candidate (list (match-string 0) (match-beginning 0) (point)))
          (flyspell-word nil t))))))

(defun latex-prose-test--marks ()
  "Return highlighted words in source order."
  (let (words)
    (save-excursion
      (goto-char (point-min))
      (while (re-search-forward "[[:alpha:]]+" nil t)
        (when (get-char-property (match-beginning 0) 'flyspell-overlay)
          (push (match-string-no-properties 0) words))))
    (nreverse words)))

(defmacro latex-prose-test--with-checker (checker &rest body)
  "Run BODY using CHECKER without requiring a spell checker executable."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t))
             ((symbol-function 'flyspell-region) ,checker))
     ,@body))

(ert-deftest latex-prose-skips-code-math-and-keys-but-keeps-prose ()
  (with-temp-buffer
    ;; With RefTeX loaded, listings registers its label environments
    ;; against the current document's master file.
    (setq buffer-file-name (expand-file-name "prose.tex" temporary-file-directory))
    (LaTeX-mode)
    (TeX-run-style-hooks "listings" "minted")
    (insert "normal $formula$ \\verb|literal|\n"
            "\\begin{verbatim}\nprogram\n\\end{verbatim}\n"
            "\\begin{lstlisting}\nlisting\n\\end{lstlisting}\n"
            "\\begin{minted}{python}\nscript\n\\end{minted}\n"
            "\\label{labelkey} \\cref{refkey} \\cite{simplekey} "
            "\\textcite[prenote][postnote]{firstkey,secondkey} "
            "\\parencites{thirdkey}{fourthkey} "
            "\\caption{captionword} \\footnote{footnoteword}")
    (latex-prose-test--with-checker #'latex-prose-test--all-unknown
      (call-interactively #'spacemacs/latex-check-prose))
    ;; AUCTeX considers the minted language argument outside its code body.
    (should (equal (latex-prose-test--marks)
                   '("normal" "python" "prenote" "postnote"
                     "captionword" "footnoteword")))))

(ert-deftest latex-prose-respects-selection-user-predicate-and-repeated-scans ()
  (with-temp-buffer
    (LaTeX-mode)
    (insert "before chosen hidden after")
    (goto-char (point-min))
    (search-forward "before")
    (push-mark (point) t t)
    (search-forward "hidden")
    (let* ((transient-mark-mode t)
           (filter (lambda () (not (equal (car flyspell-word) "hidden"))))
           (flyspell-generic-check-word-predicate filter))
      (latex-prose-test--with-checker #'latex-prose-test--all-unknown
        (dotimes (_ 2)
          (call-interactively #'spacemacs/latex-check-prose)
          (should (equal (latex-prose-test--marks) '("chosen")))
          (should (eq flyspell-generic-check-word-predicate filter))
          (should-not flyspell-mode))))))

(ert-deftest latex-prose-restores-the-user-predicate-after-failure ()
  (with-temp-buffer
    (LaTeX-mode)
    (let ((flyspell-generic-check-word-predicate #'ignore))
      (latex-prose-test--with-checker (lambda (&rest _) (error "Missing dictionary"))
        (should-error (spacemacs/latex-check-prose (point-min) (point-max)))
        (should (eq flyspell-generic-check-word-predicate #'ignore))))))

(ert-deftest latex-prose-missing-program-keeps-existing-highlights ()
  (with-temp-buffer
    (LaTeX-mode)
    (insert "before")
    (let ((ispell-program-name "missing-spelling-program")
          (exec-path nil))
      (overlay-put (make-overlay (point-min) (point-max)) 'flyspell-overlay t)
      (should-error (call-interactively #'spacemacs/latex-check-prose)
                    :type 'user-error)
      (should (equal (latex-prose-test--marks) '("before"))))))

(ert-deftest latex-prose-requires-auctex-before-invoking-the-checker ()
  (with-temp-buffer
    (cl-letf (((symbol-function 'flyspell-region)
               (lambda (&rest _) (ert-fail "Unexpected dictionary call"))))
      (should-error (call-interactively #'spacemacs/latex-check-prose)
                    :type 'user-error))))

;;; latex-prose-utest.el ends here
