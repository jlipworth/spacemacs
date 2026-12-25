;;; latex-math-utest.el --- LaTeX math input tests  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'spacemacs-latex-math)

(ert-deftest latex-math-symbol-search-inserts-macros-with-auctex-delimiters ()
  (with-temp-buffer
    (LaTeX-mode)
    (let ((TeX-electric-math '("\\(" . "\\)"))
          (completion-styles '(basic))
          (completing-read-function
           (lambda (_prompt choices _predicate require-match &rest _)
             (should require-match)
             (let ((row (car (rassoc "alpha" choices))))
               (should (string-prefix-p "\\alpha " row))
               (should (member row (completion-all-completions "α" choices nil 1)))
               row))))
      (spacemacs/latex-insert-symbol t)
      (should (equal (buffer-string) "\\(\\alpha\\)")))))

(ert-deftest latex-math-symbols-deduplicate-and-respect-custom-entries ()
  (let* ((spacemacs--latex-math-symbol-cache nil)
         (choices (spacemacs//latex-math-symbols)))
    (should (eq choices (spacemacs//latex-math-symbols)))
    (should (= 1 (cl-count "alpha" choices :key #'cdr :test #'equal)))
    (when (featurep 'math-symbol-lists)
      (should (string-match-p "⩽.*amssymb" (car (rassoc "leqslant" choices)))))
    (let ((LaTeX-math-list '((nil "myop" ("My" "Operators") ?★)
                             (nil ignore "Callable"))))
      (should (string-match-p "★.*My Operators"
                              (car (rassoc "myop" (spacemacs//latex-math-symbols)))))
      (should-not (rassoc 'ignore (spacemacs//latex-math-symbols))))))

(ert-deftest latex-math-empty-selection-leaves-text-alone ()
  (with-temp-buffer
    (insert "x")
    (let ((completing-read-function (lambda (&rest _) "")))
      (should-error (spacemacs/latex-insert-symbol) :type 'user-error)
      (should (equal "x" (buffer-string))))))

(ert-deftest latex-math-tab-navigates-at-narrowed-buffer-boundaries ()
  (skip-unless (require 'cdlatex nil t))
  (dolist (case '(("{}" 1 2) ("a]" 1 2) ("ab)" 2 3) ("}" 0 1)
                  ("a\n" 0 1) (" " 0 1) ("abc  " 3 5)))
    (with-temp-buffer
      (LaTeX-mode)
      (insert "prefix" (car case) "suffix")
      (narrow-to-region 7 (- (point-max) 6))
      (goto-char (+ (point-min) (nth 1 case)))
      (spacemacs/latex-math-tab)
      (should (equal (buffer-string) (car case)))
      (should (= (- (point) (point-min)) (nth 2 case))))))

(ert-deftest latex-math-tab-propagates-unrelated-errors ()
  (with-temp-buffer
    (cl-letf (((symbol-function 'cdlatex-tab)
               (lambda () (signal 'search-failed '("command")))))
      (should-error (spacemacs/latex-math-tab) :type 'search-failed))))

(ert-deftest latex-math-cdlatex-commands-work-without-minor-mode ()
  (skip-unless (require 'cdlatex nil t))
  (with-temp-buffer
    (LaTeX-mode)
    (LaTeX-math-mode 1)
    (let ((tab (key-binding (kbd "TAB")))
          (prefix (key-binding (kbd "`"))))
      (insert "$fr$")
      (backward-char)
      (call-interactively 'spacemacs/latex-math-tab)
      (cl-letf (((symbol-function 'sit-for) #'ignore))
        (let ((unread-command-events '(?a ?~)))
          (call-interactively 'cdlatex-math-symbol)
          (call-interactively 'cdlatex-math-modify)))
      (call-interactively 'spacemacs/latex-math-tab)
      (insert "b")
      (should (equal (buffer-string) "$\\frac{\\tilde{\\alpha}}{b}$"))
      (should-not (bound-and-true-p cdlatex-mode))
      (should (eq tab (key-binding (kbd "TAB"))))
      (should (eq prefix (key-binding (kbd "`")))))))

;;; latex-math-utest.el ends here
