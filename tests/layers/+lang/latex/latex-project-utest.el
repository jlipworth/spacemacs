;;; latex-project-utest.el --- TeX project tests -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'tex)
(require 'latex)
(require 'reftex)
(require 'spacemacs-latex-project)

(defmacro latex-project-test--with-chapter (text &rest body)
  "Evaluate BODY in a visiting AUCTeX buffer containing TEXT."
  (declare (indent 1))
  `(let* ((dir (make-temp-file "latex-project-" t))
          (master (expand-file-name "my paper.tex" dir))
          (chapter (expand-file-name "sections/chapter.tex" dir)))
     (unwind-protect
         (progn
           (make-directory (file-name-directory chapter))
           (with-temp-file master (insert "\\documentclass{article}\n"))
           (with-temp-file chapter (insert ,text))
           (with-temp-buffer
             (setq buffer-file-name chapter
                   default-directory (file-name-directory chapter))
             (insert-file-contents chapter)
             (set-buffer-modified-p nil)
             (LaTeX-mode)
             ,@body))
       (delete-directory dir t))))

(ert-deftest latex-project-nested-hints-are-opt-in-and-local ()
  (latex-project-test--with-chapter
      "% !TEX root = ../my paper.tex \n%!TeX TS-program = XeLaTeX\n\\section{S}\n"
    (should (equal chapter (spacemacs//latex-master-file)))
    (goto-char (point-max))
    (narrow-to-region (1- (point)) (point))
    (let ((pos (point)))
      (spacemacs//latex-apply-project-hints)
      (should (= pos (point)))
      (should (buffer-narrowed-p)))
    (should (equal master (spacemacs//latex-master-file)))
    (should (equal master (expand-file-name (TeX-master-file t))))
    (should (eq TeX-engine 'xetex))
    (should-not (buffer-modified-p))))

(ert-deftest latex-project-file-and-directory-locals-win-even-for-default-values ()
  (dolist (kind '(file directory))
    (latex-project-test--with-chapter
        (concat "% !TeX root = ../my paper.tex\n% !TeX program = xelatex\n"
                (when (eq kind 'file)
                  (concat "%%% Local Variables:\n%%% TeX-master: t\n"
                          "%%% TeX-engine: default\n%%% End:\n")))
      (when (eq kind 'directory)
        (with-temp-file (expand-file-name ".dir-locals.el" dir)
          (insert "((nil . ((TeX-master . t) (TeX-engine . default))))\n")))
      (add-hook 'hack-local-variables-hook #'spacemacs//latex-apply-project-hints nil t)
      (hack-local-variables)
      (should (local-variable-p 'TeX-master))
      (should (local-variable-p 'TeX-engine))
      (should (equal chapter (spacemacs//latex-master-file)))
      (should (eq TeX-engine 'default)))))

(ert-deftest latex-project-no-implicit-choice-for-conflicting-hints ()
  (latex-project-test--with-chapter
      (concat "% !TeX root = ../my paper.tex\n% !TeX root = chapter.tex\n"
              "% !TeX program = xelatex\n% !TeX program = lualatex\n")
    (spacemacs//latex-apply-project-hints)
    (should (eq TeX-master 'shared))
    (should-error (spacemacs//latex-master-file) :type 'user-error)
    (should (eq TeX-engine 'default))
    (spacemacs/latex-select-master master)
    (should (equal master (spacemacs//latex-master-file)))
    (spacemacs/latex-select-master chapter)
    (should (eq TeX-master t))
    (should-not (buffer-modified-p))))

(ert-deftest latex-project-missing-root-does-not-default-to-the-child ()
  (latex-project-test--with-chapter "% !TeX root = ../does-not-exist.tex\n"
    (spacemacs//latex-apply-project-hints)
    (should (eq TeX-master 'shared))
    (should-error (spacemacs//latex-master-file) :type 'user-error)
    (should-not (buffer-modified-p))))

(ert-deftest latex-project-selection-and-shared-master-override-hints ()
  (latex-project-test--with-chapter
      "% !TeX root = ../my paper.tex\n% !TeX program = xelatex\n"
    (setq-local TeX-master 'shared TeX-engine 'luatex)
    (spacemacs//latex-apply-project-hints)
    (should (eq TeX-master 'shared))
    (should (eq TeX-engine 'luatex))
    (spacemacs/latex-select-master chapter)
    (spacemacs//latex-apply-project-hints)
    (should (eq TeX-master t))
    (should-not (buffer-modified-p))))

(ert-deftest latex-project-unresolved-chapters-need-an-explicit-choice ()
  (dolist (value '(shared nil dwim))
    (latex-project-test--with-chapter "Chapter text\n"
      (setq-local TeX-master value)
      (let ((TeX-transient-master nil))
        (should-error (spacemacs//latex-master-file) :type 'user-error)
        (should (equal chapter (spacemacs//latex-master-file 'report)))
        (should (eq TeX-master value))
        (unless (eq value 'dwim)
          (let ((TeX-transient-master "../my paper"))
            (should (equal master (spacemacs//latex-master-file)))
            (should (eq TeX-master value))))
        (cl-letf (((symbol-function 'read-file-name) (lambda (&rest _) master)))
          (should (equal master (spacemacs//latex-master-file 'choose)))
          (should (equal master (spacemacs//latex-master-file)))
          (should-not (buffer-modified-p)))))))

(ert-deftest latex-project-hints-trim-and-deduplicate-header-values ()
  (with-temp-buffer
    (insert "%% !Tex RoOt\t=\t My Paper.tex \t\n% !TeX root=My Paper.tex\n"
            "% !TeX TS-PROGRAM =\tXeLaTeX  \n% !TeX program=xelatex\n"
            "\\section{Body}\n% !TeX root = ignored.tex\n")
    (should (equal (spacemacs//latex-project-hints)
                   '(("My Paper.tex") "xelatex")))))

(ert-deftest latex-project-hints-ignore-directives-cut-off-by-the-limit ()
  (let ((directive "% !TeX program = xelatex"))
    (latex-project-test--with-chapter
        (concat "%" (make-string (- 4096 2 (length directive)) ?x)
                "\n" directive " -extra\n")
      (should-not (cdr (spacemacs//latex-project-hints)))
      (spacemacs//latex-apply-project-hints)
      (should (eq TeX-engine 'default)))))

(ert-deftest latex-project-master-changes-release-only-the-old-reftex-association ()
  (latex-project-test--with-chapter "% !TeX root = ../my paper.tex\n"
    (let ((reftex-master-index-list nil))
      (reftex-tie-multifile-symbols)
      (let ((chapter-symbol reftex-docstruct-symbol))
        (should chapter-symbol)
        (spacemacs//latex-apply-project-hints)
        (should-not reftex-docstruct-symbol)
        (reftex-tie-multifile-symbols)
        (should-not (eq chapter-symbol reftex-docstruct-symbol))
        (spacemacs/latex-select-master master)
        (should reftex-docstruct-symbol)
        (spacemacs/latex-select-master chapter)
        (should-not reftex-docstruct-symbol)
        (reftex-tie-multifile-symbols)
        (should (eq chapter-symbol reftex-docstruct-symbol))))))

(ert-deftest latex-project-hints-bound-search-and-check-paths ()
  (latex-project-test--with-chapter
      (concat "% !TeX program = xelatex -shell-escape\n"
              (make-string 5000 ?\s) "\n% !TeX root = ../my paper.tex\n")
    (spacemacs//latex-apply-project-hints)
    (should (eq TeX-engine 'default))
    (should (eq TeX-master t))
    (should-not (spacemacs//latex-root-hint '("../missing.tex")))
    (should-error (spacemacs/latex-select-master "../missing.tex") :type 'user-error)
    (erase-buffer)
    (insert "\\begin{verbatim}\n% !TeX root = ../my paper.tex\n")
    (should-not (car (spacemacs//latex-project-hints)))
    (cl-letf (((symbol-function 'file-regular-p)
               (lambda (&rest _) (ert-fail "Unsafe path reached filesystem"))))
      (dolist (path (list master "/ssh:test:/out.tex" "~/file.tex" "-option/main.tex"
                          "//host/file.tex" "../-option.tex" "$(arg).tex" "bad;name.tex"))
        (should-not (spacemacs//latex-root-hint (list path)))))))

(defun latex-project-test--info ()
  "Return the project panel text and clean up its window and buffer."
  (save-window-excursion
    (unwind-protect
        (progn
          (spacemacs/latex-project-info)
          (with-current-buffer "*LaTeX project*"
            (should buffer-read-only)
            (buffer-string)))
      (when (get-buffer "*LaTeX project*")
        (kill-buffer "*LaTeX project*")))))

(ert-deftest latex-project-viewer-follows-auctex-predicate-order ()
  (latex-project-test--with-chapter "Chapter text\n"
    (setq-local TeX-view-program-selection
                '(((output-pdf engine-xetex) "XeTeX viewer")
                  ((output-pdf prefer) "Preferred")
                  (output-pdf "Fallback")
                  (output-dvi "DVI viewer"))
                TeX-view-predicate-list '((prefer t))
                TeX-engine 'default
                TeX-output-extension '("pdf"))
    (should (string-search "Preferred" (latex-project-test--info)))
    (setq-local TeX-engine 'xetex)
    (should (string-search "XeTeX viewer" (latex-project-test--info)))
    (setq-local TeX-output-extension '("dvi"))
    (should (string-search "DVI viewer" (latex-project-test--info)))))

(ert-deftest latex-project-check-has-no-build-side-effects ()
  (latex-project-test--with-chapter
      "% !TeX root = ../my paper.tex\n% !TeX program = lualatex\n"
    (spacemacs//latex-apply-project-hints)
    (setq-local TeX-output-dir "out"
                TeX-view-program-selection '((output-pdf "Test viewer")))
    (cl-letf (((symbol-function 'spacemacs//latex-build-command) (lambda () "LaTeXMk"))
              ((symbol-function 'TeX-command-expand)
               (lambda (&rest _) (ert-fail "Expanded a build command"))))
      (let ((info (latex-project-test--info)))
        (should (string-match-p "Build +LaTeXMk" info))
        (should (string-match-p "Engine +luatex" info))
        (should (string-match-p "Master +.*(root hint)" info))
        (should (string-match-p "Test viewer" info))
        (should (string-search (expand-file-name "out/my paper.pdf" dir) info))))
    (should-not (file-exists-p (expand-file-name "out" dir)))
    (should-not (buffer-modified-p))))

(ert-deftest latex-project-indirect-check-preserves-base-masters ()
  (latex-project-test--with-chapter "\\section{A}\n"
    (let ((clone (clone-indirect-buffer nil nil)))
      (unwind-protect
          (progn
            ;; AUCTeX normalizes this self-reference to t when queried.
            (setq-local TeX-master "chapter" TeX-engine 'xetex)
            (with-current-buffer clone
              (should (equal chapter (spacemacs//latex-master-file)))
              (should (string-match-p "Engine +xetex" (latex-project-test--info))))
            (should (equal TeX-master "chapter")))
        (kill-buffer clone)))))

(ert-deftest latex-project-check-explains-unusable-hints-and-missing-master ()
  (latex-project-test--with-chapter
      (concat "% !TeX root = ../missing.tex\n% !TeX program = xelatex\n"
              "% !TeX program = lualatex\n")
    (setq-local TeX-master "../missing")
    (let ((info (latex-project-test--info)))
      (should (string-search "missing or unreadable" info))
      (should (string-search "missing or unsupported" info))
      (should (string-search "conflicting" info))
      (should-not (string-search "Visit master" info)))
    (should (equal TeX-master "../missing"))
    (should-not (buffer-modified-p))))

;;; latex-project-utest.el ends here
