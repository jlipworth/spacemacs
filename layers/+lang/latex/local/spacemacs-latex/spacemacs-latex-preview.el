;;; spacemacs-latex-preview.el --- Preview visible LaTeX math on idle -*- lexical-binding: t; -*-

;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;; URL: https://github.com/syl20bnr/spacemacs
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Code:

(require 'font-latex)
(require 'preview)
(require 'seq)

(defvar spacemacs/latex-auto-preview-mode)
(defvar-local spacemacs--latex-preview-timer nil)
(defvar-local spacemacs--latex-preview-process nil)
(defvar-local spacemacs--latex-preview-last nil)

;; AUCTeX installs all overlays for a run in one synchronous sentinel.
(defconst spacemacs--latex-preview-batch-size 64)

(defun spacemacs//latex-preview-check-command (command)
  "Check the executable of an AUCTeX COMMAND, leaving custom functions alone."
  (when (stringp command)
    (let ((program (car (split-string-and-unquote command))))
      (unless (and program (executable-find program))
        (user-error "LaTeX auto preview needs %s" program)))))

(defun spacemacs//latex-preview-gs-p (program)
  "Check PROGRAM can actually execute PostScript.
Some TeX Live rungs wrappers exit successfully even when gs is absent."
  (and program
       (with-temp-buffer
         (and (ignore-errors
                (eq 0 (call-process program nil t nil "-q" "-dSAFER"
                                    "-dNODISPLAY" "-c" "(gs-ok) print quit")))
              (equal (buffer-string) "gs-ok")))))

(defun spacemacs//latex-preview-local-p ()
  "Return non-nil for local LaTeX documents and masters only."
  (and (derived-mode-p 'LaTeX-mode) buffer-file-name
       (not (file-remote-p buffer-file-name))
       (not (file-remote-p (expand-file-name (TeX-master-file t))))))

(defun spacemacs//latex-preview-check ()
  "Check the current AUCTeX renderer once, before installing hooks."
  (unless (spacemacs//latex-preview-local-p)
    (user-error "Auto preview requires a local AUCTeX LaTeX document"))
  (unless (and TeX-process-asynchronous (boundp 'preview-abort-flag))
    (user-error "Auto preview requires asynchronous AUCTeX with preview cancellation"))
  (let* ((pdf (and TeX-PDF-mode (not (TeX-PDF-from-DVI))))
         (direct (and (not pdf) (eq preview-image-type 'dvi*)))
         (type (if direct preview-dvi*-image-type
                 (cadr (assq preview-image-type preview-gs-image-type-alist)))))
    (unless (and type (display-graphic-p) (image-type-available-p type))
      (user-error "Auto preview requires a graphical display supporting %s" type))
    (spacemacs//latex-preview-check-command (TeX-command-expand "%l"))
    (unless (or direct (spacemacs//latex-preview-gs-p preview-gs-command))
      (user-error "Auto preview needs working Ghostscript (check preview-gs-command)"))
    (spacemacs//latex-preview-check-command
     (cond (pdf preview-pdf2dsc-command)
           (direct (pcase preview-dvi*-command
                     ('preview-dvisvgm-command "dvisvgm")
                     ('preview-dvipng-command "dvipng")
                     (command command)))
           (t preview-fast-dvips-command)))))

(defun spacemacs//latex-preview-dvips-setup ()
  "Use AUCTeX's single-file converter for automatic DVI previews.
Single-file mode registers its input with Ghostscript's access controls."
  (let* ((preview-fast-conversion t)
         (args (preview-gs-dvips-process-setup)))
    ;; AUCTeX 14.1.2 also passes the direct DVI backend's t sentinel to
    ;; dvips.  Ghostscript needs the actual PS file as argument four.
    (when (and preview-ps-file (eq (nth 3 args) t))
      (setf (nth 3 args) preview-ps-file))
    args))

(defun spacemacs//latex-preview-bounds (start end)
  "Return a run of complete, unrendered math between START and END."
  ;; Magic LaTeX can assign string syntax to dollars before font lock starts.
  ;; That would make AUCTeX skip the closing delimiter as verbatim text.
  (if (eq (char-syntax ?$) ?\")
      (with-syntax-table LaTeX-mode-syntax-table
        (spacemacs//latex-preview-math start end))
    (spacemacs//latex-preview-math start end)))

(defun spacemacs//latex-preview-math (start end)
  "Use AUCTeX's font lock matchers between START and END."
  (save-excursion
    (save-match-data
      ;; Limit work even when folding makes a huge region fit on screen.
      (setq end (min end (+ start 8192)))
      (goto-char start)
      ;; A clipped first line may start with a closing dollar sign.
      (unless (bolp) (setq start (or (search-forward "\n" end t) end)))
      (goto-char start)
      (when (re-search-forward TeX-header-end end t)
        (setq start (point)))
      (goto-char start)
      (when (re-search-forward TeX-trailer-start end t)
        (setq end (match-beginning 0)))
      (let ((case-fold-search nil)
            ;; Prevent the matchers from extending the scan or refontifying.
            (font-latex-multiline-boundary 0)
            (font-latex--updated-region-end end)
            (budget spacemacs--latex-preview-batch-size)
            matches first last)
        (dolist (matcher '(font-latex-match-dollar-math
                           font-latex-match-math-env
                           font-latex-match-math-envII))
          (goto-char start)
          (let ((left budget))
            (while (and (> left 0) (< (point) end) (funcall matcher end))
              (let ((beg (match-beginning 0)))
                ;; Dollar matching already excludes comments and verbatim.
                ;; Other matchers return an empty group 1 on incomplete input.
                (when (and (<= (point) end)
                           (or (eq matcher 'font-latex-match-dollar-math)
                               (and (< (match-beginning 1) (match-end 1))
                                    (not (save-excursion (nth 8 (syntax-ppss beg))))))
                           (not (invisible-p beg))
                           (not (seq-some #'spacemacs//latex-preview-protected-p
                                          (overlays-in beg (point)))))
                  (push (cons beg (point)) matches)
                  (setq left (1- left)))))))
        (catch 'done
          (dolist (pair (sort matches (lambda (a b) (< (car a) (car b)))))
            (let ((beg (car pair)) (finish (cdr pair)))
              (unless (and last (< beg last))
                ;; Do not cross a command, an open group, or a manual preview.
                (when (or (zerop budget)
                          (and last
                               (progn (goto-char last)
                                      (re-search-forward (rx (any "\\{}$%")) beg t))))
                  (throw 'done nil))
                (setq first (or first beg) last finish budget (1- budget))))))
        (and first (cons first last))))))

(defun spacemacs//latex-preview-protected-p (overlay)
  "Return non-nil for a fold or an intact preview OVERLAY."
  (or (eq (overlay-get overlay 'category) 'TeX-fold)
      (memq (overlay-get overlay 'preview-state) '(active inactive))))

(defun spacemacs//latex-preview-run (bounds)
  "Start AUCTeX on BOUNDS without changing the user's active build."
  (let ((preview-auto-cache-preamble nil)
        (preview-dumped-alist nil)
        (TeX-suppress-compilation-message t)
        (TeX-show-compilation nil)
        (TeX-current-process-region-p t)
        (save-silently t))
    (save-excursion
      (let* ((source (current-buffer))
             ;; TeX-run-command uses setq-default even in a chapter that
             ;; already has a local command buffer.
             (previous (default-value 'TeX-command-buffer))
             (process (unwind-protect (preview-region (car bounds) (cdr bounds))
                        (setq-default TeX-command-buffer previous)))
             (sentinel (process-sentinel process)))
        ;; AUCTeX consults the global last-command flag again when converting
        ;; and deleting its intermediate PDF/DVI.  Pin this job to the region
        ;; even if another buffer starts a master build in the meantime.
        (with-current-buffer (process-buffer process)
          (setq-local TeX-command-buffer source)
          (setq-local preview-gs-file (cons #'TeX-region-file (cdr preview-gs-file)))
          ;; Customize only the stock Ghostscript opener in this job.
          (let* ((creator (copy-tree (assq preview-image-type preview-image-creators)))
                 (open (assq 'open (cdr creator))))
            (when (equal open '(open preview-gs-open))
              (nconc open (list #'spacemacs//latex-preview-dvips-setup))
              (setq-local preview-image-creators
                          (cons creator preview-image-creators)))))
        (set-process-sentinel
         process (lambda (proc event)
                   (let ((TeX-current-process-region-p t))
                     (funcall sentinel proc event))
                   (when (and (buffer-live-p source)
                              (eq (process-status proc) 'exit))
                     (with-current-buffer source
                       (spacemacs//latex-preview-finished proc (car bounds))))))
        process))))

(defun spacemacs//latex-preview-finished (process start)
  "Continue after PROCESS placed an image at START or the source changed.
This allows separate runs across folds or commands without retrying errors."
  (when (eq process spacemacs--latex-preview-process)
    (setq spacemacs--latex-preview-process nil)
    (when (and spacemacs/latex-auto-preview-mode
               (or (and spacemacs--latex-preview-last
                        (/= (buffer-chars-modified-tick)
                            (car spacemacs--latex-preview-last)))
                   (and (not preview-current-region)
                        (<= (point-min) start (point-max))
                        (memq (get-char-property start 'preview-state)
                              '(active inactive)))))
      (setq spacemacs--latex-preview-last nil)
      (spacemacs//latex-preview-schedule))
    (setq preview-current-region nil)))

(defun spacemacs//latex-preview-idle (buffer)
  "Consider the visible portion of BUFFER once on idle."
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (setq spacemacs--latex-preview-timer nil)
      (when (and spacemacs/latex-auto-preview-mode
                 (eq buffer (window-buffer (selected-window)))
                 (display-graphic-p) (not (active-minibuffer-window))
                 (not (buffer-narrowed-p)) (not (input-pending-p))
                 TeX-process-asynchronous (spacemacs//latex-preview-local-p))
        (condition-case err
            (let ((key (list (buffer-chars-modified-tick) (window-start))))
              (unless (or (equal key spacemacs--latex-preview-last)
                          (TeX-process (TeX-region-file))
                          (TeX-process (TeX-master-file)))
                (setq spacemacs--latex-preview-last key)
                (let ((bounds (while-no-input
                                (spacemacs//latex-preview-bounds
                                 (window-start) (window-end nil t)))))
                  (when (consp bounds)
                    (setq spacemacs--latex-preview-process
                          (spacemacs//latex-preview-run bounds))))))
          (error
           (spacemacs/latex-auto-preview-mode -1)
           (message "LaTeX auto preview stopped. %s" (error-message-string err))))))))

(defun spacemacs//latex-preview-schedule (&optional beg &rest _)
  "Coalesce edits at BEG and scroll events into one idle callback."
  (when (and (integerp beg) preview-current-region
             (< beg (cdr preview-current-region))
             spacemacs--latex-preview-process
             (process-live-p spacemacs--latex-preview-process))
    (setq preview-abort-flag t))
  (unless spacemacs--latex-preview-timer
    (setq spacemacs--latex-preview-timer
          (run-with-idle-timer (time-add (or (current-idle-time) 0) 0.8)
                               nil #'spacemacs//latex-preview-idle
                               (current-buffer)))))

(defun spacemacs//latex-preview-stop ()
  "Cancel only this buffer's automatic preview work."
  (when spacemacs--latex-preview-timer
    (cancel-timer spacemacs--latex-preview-timer))
  (when (and spacemacs--latex-preview-process
             (process-live-p spacemacs--latex-preview-process))
    ;; Finish before the source buffer or its local variables disappear.
    (setq preview-abort-flag t)
    (delete-process spacemacs--latex-preview-process)
    (setq preview-abort-flag nil preview-current-region nil))
  (setq spacemacs--latex-preview-timer nil
        spacemacs--latex-preview-process nil
        spacemacs--latex-preview-last nil)
  (remove-hook 'after-change-functions #'spacemacs//latex-preview-schedule t)
  (remove-hook 'window-scroll-functions #'spacemacs//latex-preview-schedule t)
  (remove-hook 'change-major-mode-hook #'spacemacs//latex-preview-stop t)
  (remove-hook 'kill-buffer-hook #'spacemacs//latex-preview-stop t))

(define-minor-mode spacemacs/latex-auto-preview-mode
  "Run AUCTeX preview for visible math on idle in this trusted document.
Disabling cancels pending work and leaves existing previews intact."
  :lighter nil
  (if (not spacemacs/latex-auto-preview-mode)
      (spacemacs//latex-preview-stop)
    (condition-case err
        (spacemacs//latex-preview-check)
      (error (spacemacs//latex-preview-stop)
             (setq spacemacs/latex-auto-preview-mode nil)
             (signal (car err) (cdr err))))
    (add-hook 'after-change-functions #'spacemacs//latex-preview-schedule nil t)
    (add-hook 'window-scroll-functions #'spacemacs//latex-preview-schedule nil t)
    (add-hook 'change-major-mode-hook #'spacemacs//latex-preview-stop nil t)
    (add-hook 'kill-buffer-hook #'spacemacs//latex-preview-stop nil t)
    (spacemacs//latex-preview-schedule)))

;;;###autoload
(defalias 'spacemacs/latex-toggle-auto-preview #'spacemacs/latex-auto-preview-mode)

(provide 'spacemacs-latex-preview)
;;; spacemacs-latex-preview.el ends here
