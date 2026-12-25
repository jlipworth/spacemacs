;;; latex-format-utest.el --- LaTeX formatter tests -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(load (expand-file-name
       "../../../../layers/+lang/latex/local/spacemacs-latex/spacemacs-latex-format.el"
       (file-name-directory (or load-file-name buffer-file-name))) nil t)

(defvar latex-formatter)
(defvar lsp-managed-mode)
(defvar lsp-latex-latex-formatter)
(defvar spacemacs--latex-format-process)
(declare-function spacemacs/latex-format-buffer "spacemacs-latex-format")

(ert-deftest latex-format-honors-the-connected-lsp-client ()
  (with-temp-buffer
    (let ((latex-formatter 'auto)
          (lsp-managed-mode t)
          (lsp-latex-latex-formatter "latexindent")
          (available "latexindent"))
      (cl-letf (((symbol-function 'lsp-format-buffer) (lambda () 'lsp))
                ((symbol-function 'executable-find) (lambda (_) available)))
        (should (eq (spacemacs/latex-format-buffer) 'lsp))
        (setq available nil)
        (should-error (spacemacs/latex-format-buffer) :type 'user-error)
        (setq lsp-latex-latex-formatter "none")
        (should-error (spacemacs/latex-format-buffer) :type 'user-error)
        (setq latex-formatter 'lsp)
        (should (eq (spacemacs/latex-format-buffer) 'lsp))
        (setq lsp-managed-mode nil)
        (should-error (spacemacs/latex-format-buffer) :type 'user-error)))))

(ert-deftest latex-format-default-falls-back-without-changing-settings ()
  (with-temp-buffer
    (let ((latex-formatter 'auto)
          (lsp-managed-mode t)
          (lsp-latex-latex-formatter "texlab")
          (available '("tex-fmt" "latexindent")))
      (cl-letf (((symbol-function 'executable-find)
                 (lambda (name) (and (member name available) name)))
                ((symbol-function 'spacemacs//latex-format-external) #'identity))
        (should (equal (spacemacs/latex-format-buffer) "tex-fmt"))
        (setq available '("latexindent"))
        (should (equal (spacemacs/latex-format-buffer) "latexindent"))
        (setq latex-formatter 'tex-fmt)
        (should-error (spacemacs/latex-format-buffer) :type 'user-error)
        (should (equal lsp-latex-latex-formatter "texlab"))
        (setq available nil)
        (dolist (choice '(auto nil invalid))
          (setq latex-formatter choice)
          (should-error (spacemacs/latex-format-buffer) :type 'user-error))))))

(ert-deftest latex-format-local-requires-safe-working-directory ()
  (with-temp-buffer
    (let ((latex-formatter 'tex-fmt))
      (cl-letf (((symbol-function 'executable-find)
                 (lambda (_) (ert-fail "Unexpected PATH lookup"))))
        (dolist (default-directory (list nil (make-temp-name temporary-file-directory)))
          (should-error (spacemacs/latex-format-buffer) :type 'user-error))
        (cl-letf (((symbol-function 'file-remote-p) (lambda (_) t)))
          (should-error (spacemacs/latex-format-buffer) :type 'user-error))
        (setq buffer-read-only t)
        (should-error (spacemacs/latex-format-buffer) :type 'buffer-read-only)))))

(defmacro latex-format-test--with-tool (script &rest body)
  "Run BODY with a temporary format command implemented by SCRIPT."
  (declare (indent 1))
  `(progn
     (skip-unless (file-executable-p "/bin/sh"))
     (let* ((directory (make-temp-file "latex-format project " t))
            (default-directory (file-name-as-directory directory))
            (temporary-file-directory default-directory)
            (exec-path (list directory))
            (latex-formatter 'tex-fmt))
       (unwind-protect
           (progn
             (with-temp-file "tex-fmt" (insert "#!/bin/sh\n" ,script "\n"))
             (set-file-modes "tex-fmt" #o700)
             (with-temp-buffer
               (insert "original")
               (buffer-enable-undo)
               ,@body))
         (delete-directory directory t)))))

(defun latex-format-test--wait (process)
  "Drain PROCESS and check that the formatter deleted its snapshot."
  (let ((input (car (last (process-command process)))))
    (with-timeout (4 (ert-fail "Formatter hung"))
      (while (buffer-live-p (process-buffer process))
        (accept-process-output nil 0.01)))
    (should-not (file-exists-p input))
    (should-not (buffer-live-p (process-buffer process)))))

(ert-deftest latex-format-unsaved-text-uses-private-snapshot-and-one-undo ()
  (latex-format-test--with-tool
      "[ \"$1\" = --print ] || exit 1
       printf 'diagnostic' >&2
       printf 'café: '
       /bin/cat \"$2\""
    (insert " π")
    (narrow-to-region 1 5)
    (let ((write-region-annotate-functions
           (list (lambda (&rest _) (ert-fail "Ran source annotations")))))
      (latex-format-test--wait (spacemacs/latex-format-buffer)))
    (should (buffer-narrowed-p))
    (widen)
    (should (equal (buffer-string) "café: original π"))
    (undo-only 1)
    (should (equal (buffer-string) "original π"))))

(ert-deftest latex-format-removes-private-input-on-write-error ()
  (latex-format-test--with-tool "exit 0"
    (cl-letf (((symbol-function 'write-region)
               (lambda (&rest _) (signal 'file-error '("Write failed")))))
      (should-error (spacemacs/latex-format-buffer) :type 'file-error))
    (should-not (directory-files default-directory nil "^latex-format-"))
    (should-not spacemacs--latex-format-process)))

(ert-deftest latex-format-latexindent-keeps-logs-out-of-project ()
  (latex-format-test--with-tool
      (format "[ \"$1\" = -g=%s ] || exit 1\nprintf 'indented'" null-device)
    (rename-file "tex-fmt" "latexindent")
    (let ((latex-formatter 'latexindent))
      (latex-format-test--wait (spacemacs/latex-format-buffer))
      (should (equal (buffer-string) "indented")))))

(ert-deftest latex-format-keeps-point-on-full-replacement ()
  (latex-format-test--with-tool "printf 'formatted\\nmore text'"
    (narrow-to-region 2 8)
    (goto-char 4)
    (cl-letf (((symbol-function 'replace-buffer-contents)
               (lambda (output &rest _)
                 (erase-buffer)
                 (insert-buffer-substring output)
                 nil)))
      (latex-format-test--wait (spacemacs/latex-format-buffer))
      (should (= (point-min) 2))
      (should (= (point-max) 8))
      (should (= (point) 4)))))

(ert-deftest latex-format-discards-failed-or-empty-output ()
  (dolist (script '("printf 'partial'; exit 1" "exit 0" "printf '  '"))
    (latex-format-test--with-tool script
      (latex-format-test--wait (spacemacs/latex-format-buffer))
      (should (equal (buffer-string) "original"))
      (should-not spacemacs--latex-format-process))))

(ert-deftest latex-format-discards-stale-output ()
  (latex-format-test--with-tool "printf 'formatted'"
    (let ((proc (spacemacs/latex-format-buffer)))
      (insert " edit")
      (latex-format-test--wait proc)
      (should (equal (buffer-string) "original edit")))))

(ert-deftest latex-format-cleans-up-on-launch-error ()
  (latex-format-test--with-tool "exit 0"
    (cl-letf (((symbol-function 'make-process)
               (lambda (&rest _) (signal 'file-error '("Launch failed")))))
      (should-error (spacemacs/latex-format-buffer) :type 'file-error)
      (should-not (directory-files default-directory nil "^latex-format-"))
      (should-not spacemacs--latex-format-process)
      (should (equal (buffer-string) "original")))))

(ert-deftest latex-format-times-out-without-changing-source ()
  (latex-format-test--with-tool "read -r line"
    (let ((schedule (symbol-function 'run-at-time)))
      (latex-format-test--wait
       (cl-letf (((symbol-function 'run-at-time)
                  (lambda (_time &rest args) (apply schedule 0.01 args))))
         (spacemacs/latex-format-buffer))))
    (should-not spacemacs--latex-format-process)
    (should (equal (buffer-string) "original"))))

(ert-deftest latex-format-removes-private-input-on-exit-or-mode-change ()
  (latex-format-test--with-tool "read -r line"
    (let* ((kill-emacs-hook nil)
           (process (spacemacs/latex-format-buffer))
           (input (car (last (process-command process)))))
      (should (file-exists-p input))
      (run-hooks 'kill-emacs-hook)
      (should-not (file-exists-p input))
      (fundamental-mode)
      (latex-format-test--wait process)
      (should-not (process-live-p process))
      (should-not kill-emacs-hook))))

(ert-deftest latex-format-killing-buffer-stops-formatter ()
  (latex-format-test--with-tool "read -r line"
    ;; `with-temp-buffer' inhibits kill-buffer-hook.
    (let ((source (generate-new-buffer " *latex-format-source*")))
      (unwind-protect
          (with-current-buffer source
            (let ((proc (spacemacs/latex-format-buffer)))
              (should-error (spacemacs/latex-format-buffer) :type 'user-error)
              (kill-buffer source)
              (should-not (process-live-p proc))
              (latex-format-test--wait proc)))
        (when (buffer-live-p source) (kill-buffer source))))))

;;; latex-format-utest.el ends here
