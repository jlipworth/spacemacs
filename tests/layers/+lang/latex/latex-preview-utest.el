;;; latex-preview-utest.el --- Tests for automatic math previews -*- lexical-binding: t; -*-

(require 'ert)
(require 'cl-lib)
(require 'latex)

(load (expand-file-name
       "../../../../layers/+lang/latex/local/spacemacs-latex/spacemacs-latex-preview.el"
       (file-name-directory (or load-file-name buffer-file-name))) nil t)

(defmacro latex-preview-test--with-source (text &rest body)
  "Run BODY with TEXT in a disposable AUCTeX buffer."
  (declare (indent 1) (debug t))
  `(with-temp-buffer
     (setq buffer-file-name (expand-file-name "paper.tex" temporary-file-directory))
     (insert ,text)
     (LaTeX-mode)
     (setq-local TeX-master t)
     (goto-char (point-min))
     ,@body))

(defun latex-preview-test--math (&optional beg end)
  (let ((bounds (spacemacs//latex-preview-bounds
                 (or beg (point-min)) (or end (point-max)))))
    (when bounds (buffer-substring-no-properties (car bounds) (cdr bounds)))))

(ert-deftest latex-preview-matches-visible-complete-math ()
  (let ((math "$x$ and \\(y\\)\n\\[z\\]\n\\begin{align*}a&=b\\end{align*}"))
    (latex-preview-test--with-source
        (concat "\\newcommand{\\foo}{$ignored$}\n\\begin{document}\n"
                "% $comment$\n\\verb|$code$| and \\$1.00\n"
                "\\begin{verbatim}\n\\[skip\\]\n\\end{verbatim}\n"
                math "\n\\end{document}\n$trailer$")
      (let ((tick (buffer-chars-modified-tick)))
        (should (equal (latex-preview-test--math) math))
        (should (= (point) (point-min)))
        (should (= (buffer-chars-modified-tick) tick)))))
  (dolist (input '("$unfinished" "\\[unfinished" "\\begin{equation}unfinished"
                   "\\\\[1em]" "% \\(comment\\)\n" "Only prose."))
    (latex-preview-test--with-source input
      (should-not (latex-preview-test--math)))))

(ert-deftest latex-preview-respects-window-and-bounds-work ()
  (latex-preview-test--with-source "$clipped$ with $more$\n$visible$\n$below$"
    (let ((end (progn (search-forward "$visible$") (point))))
      (should (equal (latex-preview-test--math 4 end) "$visible$"))))
  (latex-preview-test--with-source (concat (make-string 9000 ?a) "\n$too-far$")
    (should-not (latex-preview-test--math))))

(ert-deftest latex-preview-works-with-magic-dollar-syntax ()
  (latex-preview-test--with-source "$a$ and \\[b\\]\n\\section{Next}\n$c$"
    ;; Reproduce early magic-latex-buffer activation without requiring it.
    (let ((magic (copy-syntax-table (syntax-table))))
      (modify-syntax-entry ?$ "\"" magic)
      (with-syntax-table magic
        (should (equal (latex-preview-test--math) "$a$ and \\[b\\]"))
        (should (eq (syntax-table) magic))))))

(ert-deftest latex-preview-preserves-folds-and-manual-previews ()
  (latex-preview-test--with-source "$a$ then $b$ then $c$"
    (let ((a (make-overlay 1 4)) (b (make-overlay 10 13)))
      (overlay-put a 'category 'TeX-fold)
      (dolist (state '(active inactive))
        (overlay-put b 'preview-state state)
        (should (equal (latex-preview-test--math) "$c$")))
      (overlay-put b 'preview-state 'disabled)
      (should (equal (latex-preview-test--math) "$b$ then $c$"))
      (delete-overlay a)
      (overlay-put b 'category 'TeX-fold)
      (should (equal (latex-preview-test--math) "$a$")))))

(ert-deftest latex-preview-limits-each-batch-and-skips-completed-work ()
  (latex-preview-test--with-source "$a$ $b$ \\[c\\] $d$"
    (let ((spacemacs--latex-preview-batch-size 2))
      (should (equal (latex-preview-test--math) "$a$ $b$"))
      (overlay-put (make-overlay 1 4) 'preview-state 'active)
      (overlay-put (make-overlay 5 8) 'preview-state 'inactive)
      (should (equal (latex-preview-test--math) "\\[c\\] $d$")))))

(ert-deftest latex-preview-rejects-unusable-renderers-before-arming ()
  (latex-preview-test--with-source "$x$"
    (setq-local preview-image-type 'png preview-gs-command "rungs")
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'image-type-available-p) (lambda (_) t))
              ((symbol-function 'executable-find) #'identity)
              ;; The TeX Live wrapper can exit zero without running gs.
              ((symbol-function 'call-process) (lambda (&rest _) 0)))
      (should-error (spacemacs/latex-auto-preview-mode 1) :type 'user-error)
      (should-not spacemacs/latex-auto-preview-mode)
      (should-not spacemacs--latex-preview-timer)
      (should-not (memq #'spacemacs//latex-preview-schedule after-change-functions))
      (cl-letf (((symbol-function 'call-process)
                 (lambda (program &rest _)
                   (should (equal program "rungs"))
                   (insert "gs-ok")
                   0)))
        (spacemacs//latex-preview-check))
      (setq-local TeX-process-asynchronous nil)
      (should-error (spacemacs//latex-preview-check) :type 'user-error))))

(ert-deftest latex-preview-dvips-repairs-only-the-direct-backend-marker ()
  (let ((preview-fast-conversion nil)
        (preview-ps-file '("preview.ps" . 1))
        (slot t))
    (cl-letf (((symbol-function 'preview-gs-dvips-process-setup)
               (lambda ()
                 (should preview-fast-conversion)
                 (list 'job 'log 'tempdir slot 'png))))
      (should (eq (nth 3 (spacemacs//latex-preview-dvips-setup)) preview-ps-file))
      (setq slot 'already-correct)
      (should (eq (nth 3 (spacemacs//latex-preview-dvips-setup)) slot))
      (should-not preview-fast-conversion))))

(ert-deftest latex-preview-toggle-coalesces-and-removes-local-hooks ()
  (latex-preview-test--with-source "$x$"
    (cl-letf (((symbol-function 'spacemacs//latex-preview-check) #'ignore))
      (should-not spacemacs--latex-preview-timer)
      (call-interactively #'spacemacs/latex-toggle-auto-preview)
      (let ((timer spacemacs--latex-preview-timer))
        (should (memq timer timer-idle-list))
        (dotimes (_ 20) (insert "a"))
        (spacemacs//latex-preview-schedule (selected-window) 1)
        (should (eq timer spacemacs--latex-preview-timer))
        (call-interactively #'spacemacs/latex-toggle-auto-preview)
        (should-not (memq timer timer-idle-list))
        (should-not spacemacs--latex-preview-timer)
        (should-not (memq #'spacemacs//latex-preview-schedule after-change-functions))
        (should-not (memq #'spacemacs//latex-preview-schedule window-scroll-functions)))
      (spacemacs/latex-auto-preview-mode 1)
      (let ((timer spacemacs--latex-preview-timer))
        (fundamental-mode)
        (should-not (memq timer timer-idle-list))))))

(ert-deftest latex-preview-suppresses-hidden-busy-and-duplicate-jobs ()
  (latex-preview-test--with-source "$x$"
    (let ((spacemacs/latex-auto-preview-mode t)
          (busy t) calls)
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'input-pending-p) #'ignore)
                ((symbol-function 'TeX-process) (lambda (_) busy))
                ((symbol-function 'window-end) (lambda (&rest _) (point-max)))
                ((symbol-function 'spacemacs//latex-preview-run)
                 (lambda (bounds) (push bounds calls) nil)))
        (spacemacs//latex-preview-idle (current-buffer))
        (should-not calls)
        (save-window-excursion
          (switch-to-buffer (current-buffer))
          (spacemacs//latex-preview-idle (current-buffer))
          (should-not calls)
          (setq busy nil)
          (dotimes (_ 5) (spacemacs//latex-preview-idle (current-buffer)))
          (should (equal calls '((1 . 4)))))))))

(ert-deftest latex-preview-continues-across-commands-only-after-success ()
  (latex-preview-test--with-source "$a$\\section{Next}$b$"
    (let ((spacemacs/latex-auto-preview-mode t)
          (spacemacs--latex-preview-process 'job)
          (preview-current-region '(1 . 4)))
      (should (equal (latex-preview-test--math) "$a$"))
      (spacemacs//latex-preview-finished 'job 1)
      (should-not spacemacs--latex-preview-timer)
      (overlay-put (make-overlay 1 4) 'preview-state 'active)
      (setq spacemacs--latex-preview-process 'job)
      (unwind-protect
          (progn
            (spacemacs//latex-preview-finished 'job 1)
            (should (timerp spacemacs--latex-preview-timer))
            (should (equal (latex-preview-test--math) "$b$")))
        (spacemacs//latex-preview-stop)))))

(ert-deftest latex-preview-isolates-the-region-and-cancels-only-its-job ()
  (latex-preview-test--with-source "$x$"
    (let* ((source (current-buffer))
           (log (generate-new-buffer " *preview test*"))
           (job (make-pipe-process :name "test-preview" :buffer log :noquery t))
           (other (make-pipe-process :name "test-master" :noquery t))
           (TeX-current-process-region-p nil)
           (TeX-command-buffer 'prior)
           callback)
      (unwind-protect
          (progn
            (setq-local TeX-command-buffer source)
            (set-process-sentinel job (lambda (&rest _)
                                        (setq callback TeX-current-process-region-p)))
            (cl-letf (((symbol-function 'preview-region)
                       (lambda (beg end)
                         (setq preview-current-region (cons beg end)
                               TeX-current-process-region-p t)
                         (setq-default TeX-command-buffer (current-buffer))
                         (set-buffer log)
                         (setq-local preview-gs-file '(TeX-active-master . "_region_"))
                         job)))
              (setq spacemacs--latex-preview-process
                    (spacemacs//latex-preview-run '(1 . 4))))
            (should (eq source (current-buffer)))
            (should (eq source (buffer-local-value 'TeX-command-buffer log)))
            (should (eq #'TeX-region-file (car (buffer-local-value 'preview-gs-file log))))
            (should (eq TeX-command-buffer source))
            (should (eq (default-value 'TeX-command-buffer) 'prior))
            (should-not TeX-current-process-region-p)
            (spacemacs//latex-preview-schedule 4 4 0)
            (should-not preview-abort-flag)
            (spacemacs//latex-preview-schedule 2 3 0)
            (should preview-abort-flag)
            (spacemacs//latex-preview-stop)
            (should callback)
            (should-not (process-live-p job))
            (should (process-live-p other)))
        (spacemacs//latex-preview-stop)
        (delete-process job)
        (delete-process other)
        (kill-buffer log)))))

(provide 'latex-preview-utest)
;;; latex-preview-utest.el ends here
