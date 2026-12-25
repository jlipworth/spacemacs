;;; latex-build-utest.el --- Tests for continuous LaTeX builds -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(load (expand-file-name
       "../../../../layers/+lang/latex/local/spacemacs-latex/spacemacs-latex-build.el"
       (file-name-directory (or load-file-name buffer-file-name))) nil t)

(defmacro latex-build-test--with-paper (&rest body)
  "Run BODY in a disposable chapter, with no real project or user config."
  (declare (indent 0) (debug t))
  `(let* ((dir (make-temp-file "latex watch " t))
          (master (expand-file-name "main file.tex" dir))
          (chapter (expand-file-name "Test Chapter/results.tex" dir))
          (spacemacs--latex-builds nil)
          (logs nil))
     (unwind-protect
         (progn
           (make-directory (file-name-directory chapter))
           (with-temp-file master
             (insert "\\documentclass{article}\n\\begin{document}\n"
                     "\\input{Test Chapter/results}\n\\end{document}\n"))
           (with-temp-file chapter (insert "First.\\typeout{FIRST-CHAPTER}\n"))
           (with-temp-buffer
             (setq default-directory (file-name-directory chapter)
                   buffer-file-name chapter)
             (setq-local TeX-engine 'default TeX-output-dir "build results"
                         TeX-source-correlate-mode t TeX-PDF-mode t
                         TeX-PDF-from-DVI nil)
             (cl-letf (((symbol-function 'spacemacs//latex-master-file)
                        (lambda () master))
                       ((symbol-function 'display-buffer)
                        (lambda (buf &rest _) (push buf logs))))
               ,@body)))
       (dolist (entry spacemacs--latex-builds)
         (spacemacs//latex-stop-watcher (cdr entry)))
       (dolist (log logs) (when (buffer-live-p log) (kill-buffer log)))
       (delete-directory dir t))))

(defmacro latex-build-test--with-pipe (&rest body)
  "Use real process hooks and sentinels without a TeX installation."
  (declare (indent 0) (debug t))
  `(latex-build-test--with-paper
     (cl-letf (((symbol-function 'executable-find) (lambda (_) "latexmk"))
               ((symbol-function 'make-process)
                (lambda (&rest args)
                  (make-pipe-process :name "test-latexmk" :noquery t
                                     :buffer (plist-get args :buffer)
                                     :filter (plist-get args :filter)))))
       ,@body)))

(ert-deftest latex-build-shares-master-and-releases-hooks ()
  (latex-build-test--with-pipe
    (let* ((hooks (copy-sequence kill-buffer-hook))
           (job (call-interactively #'spacemacs/latex-toggle-continuous-build))
           (log (process-buffer job)))
      (should (equal (file-name-as-directory dir)
                     (buffer-local-value 'default-directory log)))
      (should (equal default-directory (file-name-directory chapter)))
      (with-temp-buffer
        (setq buffer-file-name master)
        (should (eq job (spacemacs//latex-continuous-process)))
        (spacemacs/latex-toggle-continuous-build t)
        (should (equal logs (list log log)))
        (should (= 1 (length spacemacs--latex-builds)))
        (spacemacs/latex-toggle-continuous-build))
      (should-not (process-live-p job))
      (should-not (buffer-live-p log))
      (should-not spacemacs--latex-builds)
      (should (equal hooks kill-buffer-hook))
      (should-error (spacemacs/latex-toggle-continuous-build t) :type 'user-error))))

(ert-deftest latex-build-stops-on-owner-or-log-teardown ()
  (latex-build-test--with-pipe
    (dolist (hook '(after-set-visited-file-name-hook change-major-mode-hook
                    kill-buffer-hook))
      (let* ((job (spacemacs/latex-toggle-continuous-build))
             (log (process-buffer job)))
        (run-hooks hook)
        (should-not (process-live-p job))
        (should-not (buffer-live-p log))
        (should-not spacemacs--latex-builds)))
    (let* ((job (spacemacs/latex-toggle-continuous-build))
           (log (process-buffer job)))
      (spacemacs//latex-watch-output job (concat (make-string 200000 ?x) "end"))
      (with-current-buffer log
        (should buffer-read-only)
        (should (eq t buffer-undo-list))
        (should (<= (buffer-size) 131072))
        (should (string-suffix-p "end" (buffer-string))))
      (kill-buffer log)
      (should-not (process-live-p job))
      (should-not spacemacs--latex-builds))))

(ert-deftest latex-build-unexpected-exit-and-native-fallback ()
  (latex-build-test--with-pipe
    (let* ((job (spacemacs/latex-toggle-continuous-build))
           (log (process-buffer job)))
      (delete-process job)
      (should (buffer-live-p log))
      (should-not spacemacs--latex-builds)
      (let ((next (spacemacs/latex-toggle-continuous-build)))
        (kill-buffer log)
        (should (eq next (spacemacs//latex-continuous-process)))
        (spacemacs/latex-stop-build)
        (should-not (process-live-p next))))
    (cl-letf (((symbol-function 'TeX-kill-job) (lambda () 'native)))
      (should (eq 'native (spacemacs/latex-stop-build))))))

(ert-deftest latex-build-keeps-independent-papers-separate ()
  (latex-build-test--with-pipe
    (let* ((other (expand-file-name "Test Chapter/main file.tex" dir))
           (job (spacemacs/latex-toggle-continuous-build)))
      (with-temp-file other (insert "Other paper"))
      (setq master other)
      (let ((second (spacemacs/latex-toggle-continuous-build)))
        (should (= 2 (length spacemacs--latex-builds)))
        (should (eq second (spacemacs//latex-continuous-process)))
        (spacemacs/latex-stop-build)
        (should-not (process-live-p second))
        (should (process-live-p job))
        (cl-letf (((symbol-function 'TeX-process-buffer)
                   (lambda (_) (process-buffer job))))
          (should-error (spacemacs/latex-toggle-continuous-build) :type 'user-error))
        (should (= 1 (length spacemacs--latex-builds)))))))

(ert-deftest latex-build-engine-arguments-and-guards ()
  (latex-build-test--with-pipe
    (dolist (pair '((default . "-pdf") (xetex . "-xelatex") (luatex . "-lualatex")))
      (setq-local TeX-engine (car pair))
      (let ((argv (spacemacs//latex-watch-command "-main file.tex")))
        (should (member (cdr pair) argv))
        (should (member "-outdir=build results" argv))
        (should (member "-synctex=1" argv))
        (should (equal (car (last argv)) "./-main file.tex"))))
    (setq-local TeX-PDF-mode nil)
    (cl-letf (((symbol-function 'TeX-command-expand)
               (lambda (s) (if (equal s "%(latexmk-out)") " -dvilua -ps" s))))
      (should (equal (spacemacs//latex-watch-engine) '("-dvilua" "-ps"))))
    (setq-local TeX-PDF-mode t)
    (setq-local TeX-engine 'custom)
    (should-error (spacemacs/latex-toggle-continuous-build) :type 'user-error)
    (setq-local TeX-engine 'default lsp-mode t lsp-latex-build-on-save t)
    (should-error (spacemacs/latex-toggle-continuous-build) :type 'user-error)
    (setq-local lsp-latex-build-on-save nil)
    (cl-letf (((symbol-function 'executable-find) #'ignore))
      (should-error (spacemacs/latex-toggle-continuous-build) :type 'user-error))
    (cl-letf (((symbol-function 'make-process) (lambda (&rest _) (error "Launch failed"))))
      (should-error (spacemacs/latex-toggle-continuous-build))
      (should-not (get-buffer (format "*latexmk: %s*" (abbreviate-file-name master)))))
    (cl-letf (((symbol-function 'display-buffer) (lambda (&rest _) (error "No window"))))
      (should-error (spacemacs/latex-toggle-continuous-build))
      (should-not spacemacs--latex-builds))
    (setq master "/ssh:example.invalid:/paper.tex")
    (should-error (spacemacs/latex-toggle-continuous-build) :type 'user-error)
    (should-not spacemacs--latex-builds)))

(ert-deftest latex-build-texlab-needs-live-capability ()
  (with-temp-buffer
    (let ((cancelled 0) connected supported)
      (cl-letf (((symbol-function 'lsp-workspaces) (lambda () connected))
                ((symbol-function 'lsp-can-execute-command?)
                 (lambda (cmd) (and (equal cmd "texlab.cancelBuild") supported)))
                ((symbol-function 'lsp-latex-cancel-build)
                 (lambda () (cl-incf cancelled))))
        (setq-local lsp-mode t)
        (should-error (spacemacs/latex-cancel-texlab-build) :type 'user-error)
        (setq connected t)
        (should-error (spacemacs/latex-cancel-texlab-build) :type 'user-error)
        (setq supported 0)
        (call-interactively #'spacemacs/latex-cancel-texlab-build)
        (should (= 1 cancelled))))))

(defun latex-build-test--wait (job marker)
  "Wait for JOB to reach MARKER and return to watching files."
  (let ((limit (+ (float-time) 12)) done)
    (while (and (not done) (process-live-p job) (< (float-time) limit))
      (accept-process-output job 0.1)
      (setq done
            (with-current-buffer (process-buffer job)
              (save-excursion
                (goto-char (point-min))
                (and (search-forward marker nil t)
                     (search-forward "Watching for updated files" nil t))))))
    (should done)))

(ert-deftest latex-build-real-latexmk-watches-a-saved-chapter ()
  (skip-unless (and (executable-find "latexmk") (executable-find "pdflatex")))
  (latex-build-test--with-paper
    (let* ((job (spacemacs/latex-toggle-continuous-build))
           (pdf (expand-file-name "build results/main file.pdf" dir)))
      (latex-build-test--wait job "FIRST-CHAPTER")
      (should (file-regular-p pdf))
      (should-not (file-exists-p "main file.pdf"))
      (with-temp-file chapter (insert "Revision.\\typeout{REBUILT-CHAPTER}\n"))
      (latex-build-test--wait job "REBUILT-CHAPTER")
      (should (file-regular-p pdf))
      (spacemacs/latex-stop-build)
      (should-not (process-live-p job))
      (should-not spacemacs--latex-builds))))

;;; latex-build-utest.el ends here
