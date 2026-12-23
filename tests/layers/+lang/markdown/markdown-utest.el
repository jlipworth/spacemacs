;;; markdown-utest.el --- Unit tests for the Markdown layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with ELPA packages on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst markdown-test--repo-root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defconst markdown-test--layer-dir
  (expand-file-name "layers/+lang/markdown/" markdown-test--repo-root))

(defun markdown-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "markdown-utest-" nil ".el"))
        (state (make-temp-file "markdown-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (defvar load-hints nil)
                (setq load-path (cons ,(expand-file-name "core" markdown-test--repo-root)
                                      ',load-path)
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      package-user-dir ,(expand-file-name "elpa" state)
                      package-gnupghome-dir ,(expand-file-name "gnupg" state)
                      native-comp-jit-compilation nil)
                (when (fboundp 'startup-redirect-eln-cache)
                  (startup-redirect-eln-cache ,(expand-file-name "eln-cache" state)))
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                (setq use-package-expand-minimally t)
                ,form)
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))

(defun markdown-test--run-mermaid (form)
  "Run FORM in isolation with `markdown-mermaid-inline' and a fake mmdc.
The fake appends a line to `log' per run, fails on sources containing
\"BAD\", and otherwise copies its input to the output file."
  (markdown-test--run-isolated
   `(progn
      (add-to-list 'load-path
                   ,(expand-file-name "local/markdown-mermaid-inline"
                                      markdown-test--layer-dir))
      (require 'markdown-mermaid-inline)
      (let* ((script (expand-file-name "mmdc" user-emacs-directory))
             (log (expand-file-name "log" user-emacs-directory)))
        (with-temp-file script
          (insert "#!/bin/sh\n"
                  "while [ $# -gt 0 ]; do [ \"$1\" = -o ] && out=$2; shift; done\n"
                  "src=$(cat)\n"
                  "echo run >> '" log "'\n"
                  "case \"$src\" in *BAD*) echo 'Error: Parse error on line 1' >&2; exit 1;; esac\n"
                  "printf '%s' \"$src\" > \"$out\"\n"))
        (set-file-modes script #o755)
        (setq markdown-mermaid-inline-executable script
              markdown-mermaid-inline-cache-directory
              (expand-file-name "mermaid/" user-emacs-directory))
        (cl-flet ((runs () (if (file-exists-p log)
                               (with-temp-buffer
                                 (insert-file-contents log)
                                 (count-lines (point-min) (point-max)))
                             0))
                  (settle () (let ((deadline (+ (float-time) 10)))
                               (while (and (markdown-mermaid-inline--busy-p)
                                           (< (float-time) deadline))
                                 (accept-process-output nil 0.02))))
                  (shown () (mapcar (lambda (ov) (and (overlay-get ov 'display) t))
                                    (sort (copy-sequence markdown-mermaid-inline--overlays)
                                          (lambda (a b) (< (overlay-start a)
                                                           (overlay-start b))))))
                  (move (pos) (goto-char pos) (run-hooks 'post-command-hook)))
          (cl-letf (((symbol-function 'display-images-p) #'always)
                    ((symbol-function 'create-image)
                     (lambda (file &rest _) (list 'image :file file))))
            (with-temp-buffer
              (set-window-buffer nil (current-buffer))
              ,form)))))))

(ert-deftest markdown-mermaid-inline-finds-only-real-mermaid-blocks ()
  (markdown-test--run-mermaid
   '(progn
      (insert "```mermaid\ngraph LR\n```\n"
              "````markdown\n```mermaid\nnested\n```\n````\n"
              "```python\nx = 1\n```\n"
              "- item\n  ~~~ mermaid\n  mindmap\n    root\n  ~~~\n"
              "```mermaidish\nno\n```\n"
              "```mermaid\nunclosed\n")
      (should (equal (mapcar #'caddr (markdown-mermaid-inline--blocks))
                     '("graph LR\n" "mindmap\n  root\n"))))))

(ert-deftest markdown-mermaid-inline-reveals-source-at-point ()
  (markdown-test--run-mermaid
   '(let ((text "intro\n\n```mermaid\ngraph LR\n```\n\nend\n"))
      (insert text)
      (goto-char (point-min))
      (markdown-mermaid-inline-mode 1)
      ;; Source stays visible until the asynchronous render finishes.
      (should (equal (shown) '(nil)))
      (settle)
      (should (equal (shown) '(t)))
      (search-forward "graph")
      (move (point))
      (should (equal (shown) '(nil)))
      ;; Leaving unchanged source shows the image without another run.
      (move (point-max))
      (should (equal (shown) '(t)))
      (should (= (runs) 1))
      ;; Leaving edited source renders the new version.
      (search-backward "LR")
      (move (point))
      (insert "TD %% ")
      (move (point-max))
      (settle)
      (should (equal (shown) '(t)))
      (should (= (runs) 2))
      ;; Disabling leaves no overlays, hooks or text changes behind.
      (markdown-mermaid-inline-mode -1)
      (should-not markdown-mermaid-inline--overlays)
      (should-not (overlays-in (point-min) (point-max)))
      (should-not (memq 'markdown-mermaid-inline--post-command post-command-hook))
      (should (equal (buffer-string)
                     (replace-regexp-in-string "LR" "TD %% LR" text)))
      ;; Re-enabling is served from the cache.
      (markdown-mermaid-inline-mode 1)
      (should (equal (shown) '(t)))
      (should (= (runs) 2)))))

(ert-deftest markdown-mermaid-inline-keeps-source-on-error ()
  (markdown-test--run-mermaid
   '(progn
      (insert "\n```mermaid\nBAD\n```\n\n```mermaid\ngraph LR\n```\n\n```mermaid\ngraph LR\n```\n")
      (goto-char (point-min))
      (markdown-mermaid-inline-mode 1)
      (settle)
      (should (equal (shown) '(nil t t)))
      (should (string-match-p
               "Parse error"
               (mapconcat (lambda (ov) (or (overlay-get ov 'after-string) ""))
                          markdown-mermaid-inline--overlays "")))
      ;; Identical diagrams share one run; failures are not retried in a loop.
      (markdown-mermaid-inline--refresh)
      (settle)
      (should (= (runs) 2)))))

;; Starting mmdc dominates the cost, so guard when and in which order it runs.
(ert-deftest markdown-mermaid-inline-renders-displayed-buffers-first-on-screen ()
  (markdown-test--run-mermaid
   '(let ((main (current-buffer))
          (hidden (generate-new-buffer "hidden.md")))
      ;; A buffer that is not displayed does not start any process.
      (with-current-buffer hidden
        (insert "\n```mermaid\nhidden\n```\n")
        (goto-char (point-min))
        (markdown-mermaid-inline-mode 1)
        (should-not (markdown-mermaid-inline--busy-p)))
      ;; Showing it does.
      (set-window-buffer nil hidden)
      (markdown-mermaid-inline--window-changed (selected-window))
      (settle)
      (with-current-buffer hidden (should (equal (shown) '(t))))
      (should (= (runs) 1))
      ;; Popups that only change the window height must not refresh anything.
      (with-current-buffer hidden
        (markdown-mermaid-inline--window-changed (selected-window))
        (should-not markdown-mermaid-inline--timer))
      ;; The diagram on screen is rendered before earlier ones.
      (set-window-buffer nil main)
      (dotimes (i 5)
        (insert (format "```mermaid\ndiagram %d\n```\n%s" i (make-string 100 ?\n))))
      (search-backward "diagram 3")
      (forward-line -3)
      (set-window-start nil (point))
      (set-window-point nil (point))
      (let ((markdown-mermaid-inline-max-processes 1)
            started)
        (cl-letf (((symbol-function 'markdown-mermaid-inline--start)
                   (lambda (key source _theme)
                     (push (cons key t) markdown-mermaid-inline--running)
                     (setq started source))))
          (markdown-mermaid-inline-mode 1)
          (should (equal started "diagram 3\n"))
          (should (= (length markdown-mermaid-inline--queue) 4)))))))

(ert-deftest markdown-mermaid-inline-prunes-old-cached-images-once ()
  (markdown-test--run-mermaid
   '(let* ((dir markdown-mermaid-inline-cache-directory)
           (old (expand-file-name (concat (make-string 40 ?a) ".png") dir))
           (partial (expand-file-name (concat (make-string 40 ?b) ".partial.png") dir))
           (recent (expand-file-name (concat (make-string 40 ?c) ".png") dir))
           (foreign (expand-file-name "holiday.png" dir))
           (age (time-subtract nil (days-to-time 31))))
      (make-directory dir t)
      (dolist (file (list old partial recent foreign))
        (write-region "" nil file nil 'quiet))
      (dolist (file (list old partial foreign))
        (set-file-times file age))
      (markdown-mermaid-inline-mode 1)
      (should-not (file-exists-p old))
      (should-not (file-exists-p partial))
      (should (file-exists-p recent))
      ;; Never delete files this package did not create.
      (should (file-exists-p foreign))
      ;; Once per session, so that displayed images are never deleted.
      (set-file-times recent age)
      (markdown-mermaid-inline-mode -1)
      (markdown-mermaid-inline-mode 1)
      (should (file-exists-p recent)))))

(ert-deftest markdown-mermaid-inline-follows-theme-even-when-hidden ()
  (markdown-test--run-mermaid
   '(let ((theme "default") (main (current-buffer)))
      (cl-letf (((symbol-function 'markdown-mermaid-inline--theme)
                 (lambda () theme)))
        (insert "```mermaid\none\n```\n\n```mermaid\ntwo\n```\n")
        ;; Point is in the first block, so its source is revealed.
        (set-window-point nil (point-min))
        (goto-char (point-min))
        (markdown-mermaid-inline-mode 1)
        (settle)
        (should (equal (shown) '(nil t)))
        (let ((before (overlay-get (car markdown-mermaid-inline--overlays) 'display)))
          (set-window-buffer nil (get-buffer-create "other"))
          (setq theme "dark")
          (markdown-mermaid-inline--refresh)
          (should-not (markdown-mermaid-inline--busy-p))
          (set-window-buffer nil main)
          (markdown-mermaid-inline--window-changed (selected-window))
          (settle)
          (should (equal (shown) '(nil t)))
          (should-not (equal before (overlay-get (car markdown-mermaid-inline--overlays)
                                                 'display))))))))

(ert-deftest markdown-mermaid-inline-is-opt-in-and-deferred ()
  (markdown-test--run-isolated
   `(progn
      (load ,(expand-file-name "config.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" markdown-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" markdown-test--layer-dir) nil t)
      (defvar spacemacs-cache-directory user-emacs-directory)
      (add-to-list 'load-path
                   ,(expand-file-name "local/markdown-mermaid-inline"
                                      markdown-test--layer-dir))
      (defvar markdown-mode-hook nil)
      (defvar test-keys nil)
      (defun spacemacs/set-leader-keys-for-major-mode (mode key def) (push (list mode key def) test-keys))
      (markdown/init-markdown-mermaid-inline)
      (should-not markdown-mode-hook)
      (dolist (mode '(markdown-mode gfm-mode))
        (should (member (list mode "TM" 'markdown-mermaid-inline-mode) test-keys)))
      (should (autoloadp (symbol-function 'markdown-mermaid-inline-mode)))
      (setq markdown-enable-inline-mermaid t)
      (markdown/init-markdown-mermaid-inline)
      (should (memq 'spacemacs//markdown-maybe-enable-inline-mermaid
                    markdown-mode-hook))
      ;; A terminal or a missing mmdc must not break opening Markdown files.
      (cl-letf (((symbol-function 'display-graphic-p) #'ignore))
        (spacemacs//markdown-maybe-enable-inline-mermaid))
      (cl-letf (((symbol-function 'display-graphic-p) #'always)
                ((symbol-function 'executable-find) #'ignore))
        (with-temp-buffer
          (insert "```mermaid\ngraph LR\n```\n")
          (spacemacs//markdown-maybe-enable-inline-mermaid)
          (should-not (bound-and-true-p markdown-mermaid-inline-mode)))))))
