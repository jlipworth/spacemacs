;;; latex-count-utest.el --- Tests for asynchronous TeXcount  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'spacemacs-latex-count)

(defmacro latex-count-test--with-paper (&rest body)
  "Run BODY in an unsaved chapter of a temporary two-file manuscript."
  (declare (indent 0) (debug t))
  `(let* ((dir (make-temp-file "latex count " t))
          (master (expand-file-name "-main paper.tex" dir))
          (chapter (expand-file-name "parts/test chapter.tex" dir)))
     (unwind-protect
         (progn
           (make-directory (file-name-directory chapter))
           (with-temp-file master
             (insert "\\section{Introduction}\nThese three words.\n"
                     "%TC:ignore\nNot part of the count.\n%TC:endignore\n"
                     "\\input{parts/test chapter}\n"))
           (with-temp-file chapter
             (insert "\\section{Results}\nTwo more. $x$\n"))
           (with-temp-buffer
             (setq default-directory (file-name-directory chapter)
                   buffer-file-name chapter)
             (insert "These four unsaved words.\n\\input{nonexistent}\n")
             (cl-letf (((symbol-function 'spacemacs//latex-master-file)
                        (lambda () master))
                       ((symbol-function 'display-buffer) #'ignore))
               ,@body)))
       (dolist (buf (buffer-list))
         (when (string-prefix-p (concat "*TeXcount: " dir "/") (buffer-name buf))
           (kill-buffer buf)))
       (delete-directory dir t))))

(defun latex-count-test--output (process)
  "Wait at most five seconds for PROCESS and return its results."
  (let ((limit (+ (float-time) 5)))
    (with-current-buffer (process-buffer process)
      (while (and spacemacs--latex-count-process (< (float-time) limit))
        (accept-process-output process 0.05))
      (should-not (process-live-p process))
      (should-not spacemacs--latex-count-process)
      (should-not (memq (process-get process 'timeout) timer-list))
      (when-let ((snapshot (process-get process 'snapshot)))
        (should-not (file-exists-p snapshot)))
      (should buffer-read-only)
      (buffer-string))))

(ert-deftest latex-count-saved-manuscript-and-sections ()
  (skip-unless (executable-find "texcount"))
  (latex-count-test--with-paper
    (let* ((job (call-interactively #'spacemacs/latex-count-words))
           (report (latex-count-test--output job)))
      (should (equal (car (last (process-command job))) "./-main paper.tex"))
      (should (string-prefix-p "5 words in text" report))
      (should (string-match-p "unsaved edits excluded" report))
      (should (string-match-p "Words in headers: 2" report))
      (should (string-match-p "Number of math inlines: 1" report))
      (should (buffer-modified-p)))
    (let* ((current-prefix-arg '(4))
           (completing-read-function (lambda (&rest _) "sections"))
           (report (latex-count-test--output
                    (call-interactively #'spacemacs/latex-count-words))))
      (should (string-prefix-p "5 words in text" report))
      (should (string-match-p "Section: Introduction" report))
      (should (string-match-p "Section: Results" report)))))

(ert-deftest latex-count-literal-master-with-glob-characters ()
  (skip-unless (executable-find "texcount"))
  (latex-count-test--with-paper
    (let ((new (expand-file-name "paper [final].tex" dir)))
      (rename-file master new)
      (setq master new))
    (with-temp-file (expand-file-name "paper f.tex" dir)
      (insert "Wrong file."))
    (should (string-prefix-p "5 words in text"
                             (latex-count-test--output
                              (spacemacs/latex-count-words))))))

(ert-deftest latex-count-file-and-region-use-live-text ()
  (skip-unless (executable-find "texcount"))
  (latex-count-test--with-paper
    (let ((transient-mark-mode t))
      (goto-char (point-min))
      (push-mark (point) t t)
      (forward-word 2)
      (narrow-to-region (region-beginning) (region-end))
      (should (string-prefix-p "2 words in text"
                               (latex-count-test--output
                                (spacemacs/latex-count-words 'region))))
      (should (string-prefix-p "4 words in text"
                               (latex-count-test--output
                                (spacemacs/latex-count-words 'file))))
      (should (buffer-narrowed-p))
      (should (buffer-modified-p))
      (should (equal (buffer-string) "These four"))
      (with-temp-buffer
        (insert-file-contents chapter)
        (should-not (search-forward "unsaved" nil t))))))

(ert-deftest latex-count-rejects-invalid-inputs-before-spawning ()
  (latex-count-test--with-paper
    (cl-letf (((symbol-function 'make-process) (lambda (&rest _) (ert-fail "Spawned")))
              ((symbol-function 'executable-find) (lambda (_) "/bin/false")))
      (should-error (spacemacs/latex-count-words 'bad) :type 'user-error)
      (should-error (spacemacs/latex-count-words 'region) :type 'user-error)
      (delete-file master)
      (should-error (spacemacs/latex-count-words) :type 'user-error)
      (cl-letf (((symbol-function 'executable-find) #'ignore))
        (should-error (spacemacs/latex-count-words 'file) :type 'user-error)))))

(ert-deftest latex-count-flags-partial-counts-on-successful-exit ()
  (skip-unless (executable-find "texcount"))
  (latex-count-test--with-paper
    (delete-file chapter)
    (let ((report (latex-count-test--output (spacemacs/latex-count-words))))
      (should (string-prefix-p "Incomplete count" report))
      (should (string-match-p "test chapter" report)))))

(ert-deftest latex-count-cleans-up-when-process-start-fails ()
  (latex-count-test--with-paper
    (let (snapshot)
      (cl-letf (((symbol-function 'executable-find) (lambda (_) "texcount"))
                ((symbol-function 'make-process)
                 (lambda (&rest options)
                   (setq snapshot (car (last (plist-get options :command))))
                   (should (file-regular-p snapshot))
                   (signal 'file-error '("Simulated failure")))))
        (should-error (spacemacs/latex-count-words 'file) :type 'file-error)
        (should-not (file-exists-p snapshot))))))

(ert-deftest latex-count-live-text-needs-no-project-or-save-hooks ()
  (skip-unless (executable-find "texcount"))
  (latex-count-test--with-paper
    (cl-letf (((symbol-function 'spacemacs//latex-master-file)
               (lambda () (ert-fail "Looked up a master"))))
      (let ((before-save-hook (list (lambda () (ert-fail "Saved source"))))
            (write-region-annotate-functions
             (list (lambda (&rest _) (ert-fail "Ran source annotations")))))
        (erase-buffer)
        (insert "Crème.")
        (let ((job (spacemacs/latex-count-words 'file)))
          (insert " Later edits.")
          (should (string-prefix-p "1 word in text" (latex-count-test--output job)))
          (should (buffer-modified-p)))))))

(ert-deftest latex-count-removes-private-input-on-exit-or-mode-change ()
  (skip-unless (file-executable-p "/bin/sh"))
  (latex-count-test--with-paper
    (let ((tool (expand-file-name "texcount" dir))
          (exec-path (cons dir exec-path))
          (kill-emacs-hook nil))
      (with-temp-file tool (insert "#!/bin/sh\nread -r line\n"))
      (set-file-modes tool #o700)
      (let* ((job (spacemacs/latex-count-words 'file))
             (snapshot (process-get job 'snapshot)))
        (should (file-exists-p snapshot))
        (run-hooks 'kill-emacs-hook)
        (should-not (file-exists-p snapshot))
        (with-current-buffer (process-buffer job) (fundamental-mode))
        (should-not (process-live-p job))
        (should-not kill-emacs-hook)))))

(ert-deftest latex-count-replaces-only-its-pending-job-and-keeps-stderr ()
  (skip-unless (file-executable-p "/bin/sh"))
  (latex-count-test--with-paper
    (let ((tool (expand-file-name "texcount" dir))
          (exec-path (cons dir exec-path)))
      (with-temp-file tool
        (insert "#!/bin/sh\n"
                "if test \"$2\" != -merge; then read -r line; fi\n"
                "echo 'Synthetic diagnostic' >&2\nexit 3\n"))
      (set-file-modes tool #o700)
      (let* ((old (spacemacs/latex-count-words))
             (new (spacemacs/latex-count-words 'sections))
             (report (latex-count-test--output new)))
        (should-not (process-live-p old))
        (should-not (memq (process-get old 'timeout) timer-list))
        (should (string-prefix-p "TeXcount failed (exit 3)" report))
        (should (string-match-p "Synthetic diagnostic" report))
        (should-not (string-match-p "Manuscript" report)))
      (let* ((job (spacemacs/latex-count-words 'file))
             (snapshot (process-get job 'snapshot)))
        (should (file-exists-p snapshot))
        (kill-buffer (process-buffer job))
        (should-not (file-exists-p snapshot))
        (should-not (process-live-p job))
        (should-not (memq (process-get job 'timeout) timer-list)))
      (let ((job (spacemacs/latex-count-words 'file)))
        (spacemacs//latex-count-check job 0)
        (should (string-prefix-p "TeXcount timed out" (latex-count-test--output job))))
      (let ((job (spacemacs/latex-count-words 'file)))
        (cl-letf (((symbol-function 'process-attributes)
                   (lambda (_) '((rss . 600000)))))
          (spacemacs//latex-count-check job (+ (float-time) 60)))
        (should (string-prefix-p "TeXcount exceeded" (latex-count-test--output job)))))))

;;; latex-count-utest.el ends here
