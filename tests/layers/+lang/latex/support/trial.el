;;; trial.el --- One isolated LaTeX benchmark process -*- lexical-binding: t; -*-

(require 'json)

(defmacro bench-us (&rest body)
  "Return elapsed microseconds for BODY."
  (let ((start (make-symbol "start")))
    `(let ((,start (current-time)))
       ,@body
       (* 1e6 (float-time (time-subtract (current-time) ,start))))))

(defun bench-samples (n batch thunk)
  (funcall thunk)
  (garbage-collect)
  ;; Small batches keep prefix lookup above the timer's resolution.
  (cl-loop repeat n collect (/ (bench-us (dotimes (_ batch) (funcall thunk))) batch)))

(with-temp-file "references.bib"
  (dotimes (i 5000)
    (insert (format "@article{smith%05d, author={Smith, Pat}, title={Article %d}, year={2026}}\n"
                    i i))))

(with-temp-file "paper.tex"
  (insert "\\documentclass{article}\n\\begin{document}\n")
  (dotimes (i 1000)
    (insert (format "\\section{Results %d}\\label{sec:%04d}\n" i i)
            "A line of text with $\\alpha_i$ and a citation \\cite{smith}.\n"
            "\\begin{equation}\nx_i = y_i + 1\n\\end{equation}\n"))
  (insert "A short editing line\n"
          "\\begin{equation}\n" (make-string 90 ?x) "\n\\end{equation}\n"
          "See \\ref{sec:03} and \\cite{smith0120}.\n"
          "\\bibliography{references}\n\\end{document}\n"))

(let* ((inhibit-message t)
       (before (progn (garbage-collect) features))
       (setup (bench-us (bench-setup)))
       (open (bench-us (set-buffer (find-file-noselect "paper.tex"))))
       (loaded (sort (mapcar #'symbol-name (cl-set-difference features before)) #'string<))
       (monitored (seq-filter (lambda (s)
                                (string-match-p
                                 (rx bos (or "spacemacs-latex" "auctex-latexmk" "preview" "company-"
                                             "lsp-" "magic-latex" "math-symbol")) s))
                              loaded))
       times)
  (cl-assert (and (derived-mode-p 'latex-mode) evil-tex-mode reftex-mode company-mode
                  (memq 'company-reftex-labels company-backends)
                  (eq auto-fill-function 'latex//autofill)))
  (when latex-enable-magic (cl-assert (and magic-latex-buffer TeX-fold-mode)))
  (setq-local fill-column 72)
  (goto-char (point-max))
  (search-backward "A short editing line")
  (end-of-line)
  (push (cons 'space (bench-samples 50 20 (lambda ()
                                             (self-insert-command 1 ?\s)
                                             (delete-char -1)))) times)
  (let ((start (point)) (text (make-string 64 ?x)))
    (insert " " text)
    (funcall auto-fill-function)
    (cl-assert (> (line-beginning-position) start))
    (delete-region start (point))
    (push (cons 'wrap (bench-samples 12 1 (lambda ()
                                           (insert " " text)
                                           (funcall auto-fill-function)
                                           (delete-region start (point))))) times))
  (forward-line 2)
  (end-of-line)
  (cl-assert (= (current-column) 90))
  (push (cons 'nofill (bench-samples 50 10 auto-fill-function)) times)
  (cl-assert (= (current-column) 90))
  (search-forward "\\ref{sec:03")
  (cl-assert (equal (company-reftex-labels 'prefix) "sec:03"))
  (push (cons 'prefix (bench-samples 50 100 (lambda () (company-reftex-labels 'prefix)))) times)
  (let (first)
    (push (list 'first-labels (bench-us (setq first (company-reftex-labels 'candidates "sec:03"))))
          times)
    (cl-assert (= 100 (length first))))
  (push (cons 'labels (bench-samples 20 1 (lambda ()
                                          (company-reftex-labels 'candidates "sec:03")))) times)
  (search-forward "\\cite{smith0120")
  (cl-assert (equal (company-reftex-citations 'prefix) "smith0120"))
  (push (cons 'cite-prefix (bench-samples 40 50 (lambda ()
                                                  (company-reftex-citations 'prefix)))) times)
  (let (first)
    (push (list 'first-cites
                (bench-us (setq first (company-reftex-citations 'candidates "smith0120"))))
          times)
    (cl-assert (= 10 (length first))))
  (push (cons 'cites (bench-samples 20 1 (lambda ()
                                         (company-reftex-citations 'candidates "smith0120")))) times)
  (when (equal bench-profile "company")
    (save-excursion
      (search-backward "A short editing line")
      (end-of-line)
      (let ((company-backend (seq-find (lambda (backend)
                                         (and (consp backend) (memq 'company-auctex-macros backend)))
                                       company-backends)))
        (cl-assert company-backend)
        (cl-assert (null (company-call-backend 'prefix)))
        (push (cons 'prose-prefix (bench-samples 20 1 (lambda ()
                                                        (company-call-backend 'prefix)))) times)
        (insert " \\alp")
        ;; Company versions differ in how grouped prefixes are packaged.
        (let ((prefix (company-call-backend 'prefix)))
          (cl-assert (member (if (consp prefix) (car prefix) prefix) '("\\alp" "alp"))))
        (cl-assert (equal "alp" (company-auctex-macros 'prefix)))
        (push (cons 'command-prefix (bench-samples 20 10 (lambda ()
                                                           (company-call-backend 'prefix)))) times)
        (delete-char -5))))
  ;; Include the opt-in parser only after collecting the default-path metrics.
  (when (require 'spacemacs-latex-project nil t)
    (save-excursion
      (goto-char (point-min))
      (insert "% !TeX root = main.tex\n% !TeX program = xelatex\n")
      (cl-assert (equal (spacemacs//latex-project-hints) '(("main.tex") "xelatex")))
      (push (cons 'hints (bench-samples 50 20 #'spacemacs//latex-project-hints)) times)
      (delete-region (point-min) (point))))
  (princ (json-encode
          `((emacs . ,emacs-version) (bytes . ,(buffer-size)) (build . ,latex-build-command)
            (loaded . ,(vconcat loaded)) (monitored . ,(vconcat monitored))
            (times (setup ,setup) (open ,open) (cold ,(+ setup open)) ,@(nreverse times))))))
;;; trial.el ends here
