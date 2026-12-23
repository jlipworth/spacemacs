;;; markdown-mermaid-inline.el --- Inline Mermaid diagrams in Markdown  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Jonathan Lipworth <jonathan.lipworth@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;; Package-Requires: ((emacs "28.2"))
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; `markdown-mermaid-inline-mode' displays fenced Mermaid blocks as diagrams.
;; Moving point into a block reveals its source; leaving it shows the diagram
;; again, re-rendered if the source changed.  Only overlays are used, so the
;; buffer text is never modified.
;;
;; Diagrams are rendered asynchronously by mermaid-cli (mmdc) and cached on
;; disk under a hash of everything that affects the result.  Starting mmdc is by
;; far the largest cost, so buffers are only rendered once they are displayed,
;; and the diagrams on screen are rendered first.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup markdown-mermaid-inline nil
  "Display Mermaid diagrams inline in Markdown buffers."
  :group 'markdown)

(defcustom markdown-mermaid-inline-executable "mmdc"
  "Name or path of the mermaid-cli executable."
  :type 'string)

(defcustom markdown-mermaid-inline-arguments nil
  "List of additional arguments passed to mermaid-cli."
  :type '(repeat string))

(defcustom markdown-mermaid-inline-cache-directory
  (locate-user-emacs-file "markdown-mermaid-inline/")
  "Directory where rendered diagrams are cached."
  :type 'directory)

(defcustom markdown-mermaid-inline-cache-days 30
  "Delete cached diagrams rendered more than this many days ago.
This happens once per session.  If nil, never delete them."
  :type '(choice (integer :tag "Days") (const :tag "Never" nil)))

(defcustom markdown-mermaid-inline-scale 2
  "Pixel density of rendered diagrams.
Diagrams are displayed at their natural size whatever the value; higher values
are sharper on high-density displays."
  :type 'integer)

(defcustom markdown-mermaid-inline-max-processes
  (max 1 (min 4 (/ (num-processors) 2)))
  "Maximum number of concurrent mermaid-cli processes.
Each one starts a headless browser."
  :type 'integer)

(defcustom markdown-mermaid-inline-idle-delay 0.5
  "Idle seconds to wait after a change before looking for diagrams again."
  :type 'number)

(defvar markdown-mermaid-inline--queue nil
  "Pending jobs, oldest first.  Each is a list (KEY SOURCE THEME).")

(defvar markdown-mermaid-inline--running nil
  "Alist of diagram keys to their running process.")

(defvar markdown-mermaid-inline--failures (make-hash-table :test #'equal)
  "Map from diagram keys to error messages.")

(defvar markdown-mermaid-inline--pruned nil
  "Non-nil once old cached diagrams were deleted in this session.")

(defvar-local markdown-mermaid-inline--overlays nil)
(defvar-local markdown-mermaid-inline--revealed nil
  "The overlay whose source is currently shown because point is in it.")
(defvar-local markdown-mermaid-inline--dirty nil
  "Non-nil if the buffer changed since the last refresh.")
(defvar-local markdown-mermaid-inline--pending nil
  "Non-nil if a refresh is waiting for the buffer to be displayed.")
(defvar-local markdown-mermaid-inline--timer nil)
(defvar-local markdown-mermaid-inline--width nil
  "Width in pixels that the diagrams of the buffer were fitted to.")

(defvar markdown-mermaid-inline-mode)

;;; Finding blocks

(defun markdown-mermaid-inline--blocks ()
  "Return the closed Mermaid blocks of the buffer as (BEG END SOURCE) lists.
Every fence is paired, so that Mermaid fences quoted in other blocks are
ignored."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let ((case-fold-search nil)
            blocks)
        (while (re-search-forward
                "^\\([ \t]*\\)\\(```+\\|~~~+\\)[ \t]*\\([^`\n]*\\)$" nil t)
          (let* ((beg (match-beginning 0))
                 (indent (- (match-end 1) beg))
                 (fence (match-string-no-properties 2))
                 (mermaid (string-match-p "\\`{?\\.?mermaid\\(?:[ \t{}]\\|\\'\\)"
                                          (match-string-no-properties 3)))
                 (body (min (point-max) (1+ (match-end 0)))))
            (goto-char body)
            (if (not (re-search-forward
                      (format "^[ \t]*%s%c*[ \t]*$" fence (aref fence 0)) nil t))
                (goto-char (point-max))
              (when mermaid
                (let ((source (buffer-substring-no-properties
                               body (match-beginning 0))))
                  (unless (string-blank-p source)
                    (push (list beg (match-end 0)
                                (if (zerop indent)
                                    source
                                  (replace-regexp-in-string
                                   (format "^[ \t]\\{1,%d\\}" indent) "" source)))
                          blocks)))))))
        (nreverse blocks)))))

;;; Rendering

(defun markdown-mermaid-inline--theme ()
  "Return the Mermaid theme matching the current frame background."
  (if (eq (frame-parameter nil 'background-mode) 'dark) "dark" "default"))

(defun markdown-mermaid-inline--key (source theme)
  "Return the cache key of SOURCE rendered with THEME."
  (sha1 (encode-coding-string
         (prin1-to-string (list source theme markdown-mermaid-inline-scale
                                markdown-mermaid-inline-arguments))
         'utf-8)))

(defun markdown-mermaid-inline--file (key)
  "Return the image file for KEY."
  (expand-file-name (concat key ".png") markdown-mermaid-inline-cache-directory))

(defun markdown-mermaid-inline--prune ()
  "Delete old images from the cache, the first time this is called."
  (unless markdown-mermaid-inline--pruned
    (setq markdown-mermaid-inline--pruned t)
    (when (and markdown-mermaid-inline-cache-days
               (file-directory-p markdown-mermaid-inline-cache-directory))
      (let ((limit (time-subtract
                    nil (days-to-time markdown-mermaid-inline-cache-days))))
        (pcase-dolist (`(,file . ,attributes)
                       (directory-files-and-attributes
                        markdown-mermaid-inline-cache-directory t
                        "\\`[0-9a-f]\\{40\\}\\(?:\\.partial\\)?\\.png\\'" t))
          (when (time-less-p (file-attribute-modification-time attributes) limit)
            (ignore-errors (delete-file file))))))))

(defun markdown-mermaid-inline--busy-p ()
  "Return non-nil while diagrams are being rendered."
  (or markdown-mermaid-inline--queue markdown-mermaid-inline--running))

(defun markdown-mermaid-inline--buffers ()
  "Return the buffers where `markdown-mermaid-inline-mode' is enabled."
  (cl-remove-if-not
   (lambda (buffer) (buffer-local-value 'markdown-mermaid-inline-mode buffer))
   (buffer-list)))

(defun markdown-mermaid-inline--enqueue (key source theme)
  "Render SOURCE with THEME as KEY unless that is already under way."
  (unless (or (assoc key markdown-mermaid-inline--queue)
              (assoc key markdown-mermaid-inline--running))
    (setq markdown-mermaid-inline--queue
          (nconc markdown-mermaid-inline--queue (list (list key source theme))))))

(defun markdown-mermaid-inline--wanted-p (key)
  "Return non-nil if an enabled buffer still has a block for KEY."
  (cl-some (lambda (buffer)
             (cl-some (lambda (ov)
                        (equal key (overlay-get ov 'markdown-mermaid-inline-key)))
                      (buffer-local-value 'markdown-mermaid-inline--overlays buffer)))
           (markdown-mermaid-inline--buffers)))

(defun markdown-mermaid-inline--next-job ()
  "Remove and return the next job, preferring diagrams on screen."
  (let* ((window (selected-window))
         (start (window-start window))
         (visible
          (with-current-buffer (window-buffer window)
            ;; `window-end' may be outdated; the window height bounds it.
            (let ((end (save-excursion
                         (goto-char start)
                         (line-beginning-position (1+ (window-height window))))))
              (delq nil (mapcar (lambda (ov)
                                  (overlay-get ov 'markdown-mermaid-inline-key))
                                (overlays-in start end))))))
         (job (or (cl-find-if (lambda (job) (member (car job) visible))
                              markdown-mermaid-inline--queue)
                  (car markdown-mermaid-inline--queue))))
    (setq markdown-mermaid-inline--queue
          (delq job markdown-mermaid-inline--queue))
    job))

(defun markdown-mermaid-inline--process-queue ()
  "Start pending jobs, up to `markdown-mermaid-inline-max-processes'."
  (while (and markdown-mermaid-inline--queue
              (< (length markdown-mermaid-inline--running)
                 markdown-mermaid-inline-max-processes))
    (let ((job (markdown-mermaid-inline--next-job)))
      ;; Skip versions edited away, or buffers killed, while waiting.
      (when (markdown-mermaid-inline--wanted-p (car job))
        (apply #'markdown-mermaid-inline--start job)))))

(defun markdown-mermaid-inline--start (key source theme)
  "Start rendering SOURCE with THEME into the image file for KEY."
  (make-directory markdown-mermaid-inline-cache-directory t)
  (let* ((default-directory (file-name-as-directory
                             (expand-file-name
                              markdown-mermaid-inline-cache-directory)))
         (process-connection-type nil)
         ;; Rename when complete, so that a partial image is never cached.
         (partial (expand-file-name (concat key ".partial.png")))
         (buffer (generate-new-buffer " *markdown-mermaid-inline*" t)))
    (condition-case err
        (let ((process
               (make-process
                :name "markdown-mermaid-inline"
                :buffer buffer
                :noquery t
                :connection-type 'pipe
                :coding 'utf-8
                :command `(,markdown-mermaid-inline-executable
                           "-i" "-" "-o" ,partial "-t" ,theme
                           "-b" "transparent"
                           "-s" ,(number-to-string markdown-mermaid-inline-scale)
                           ,@markdown-mermaid-inline-arguments)
                :sentinel
                (lambda (process _event)
                  (unless (process-live-p process)
                    (markdown-mermaid-inline--finish process key partial))))))
          (push (cons key process) markdown-mermaid-inline--running)
          ;; The process may exit before reading all of its input.
          (ignore-errors
            (process-send-string process source)
            (process-send-eof process)))
      (file-error
       (kill-buffer buffer)
       (puthash key (error-message-string err)
                markdown-mermaid-inline--failures)))))

(defun markdown-mermaid-inline--finish (process key partial)
  "Record the result of PROCESS, which rendered KEY to the file PARTIAL."
  (setq markdown-mermaid-inline--running
        (assoc-delete-all key markdown-mermaid-inline--running))
  (if (and (eq (process-exit-status process) 0) (file-exists-p partial))
      (rename-file partial (markdown-mermaid-inline--file key) t)
    (puthash key
             (with-current-buffer (process-buffer process)
               (goto-char (point-min))
               (if (re-search-forward "^.*[Ee]rror.*$" nil t)
                   (match-string 0)
                 "mermaid-cli failed"))
             markdown-mermaid-inline--failures))
  (kill-buffer (process-buffer process))
  (dolist (buffer (markdown-mermaid-inline--buffers))
    (with-current-buffer buffer
      (dolist (ov markdown-mermaid-inline--overlays)
        (when (equal key (overlay-get ov 'markdown-mermaid-inline-key))
          (markdown-mermaid-inline--update-overlay ov)))))
  (markdown-mermaid-inline--process-queue))

;;; Display

(defun markdown-mermaid-inline--image (key)
  "Return the image for KEY, fitted to the window showing the buffer."
  (create-image (markdown-mermaid-inline--file key) 'png nil
                :scale (/ 1.0 markdown-mermaid-inline-scale)
                :max-width markdown-mermaid-inline--width
                ;; Not the window height, which changes with every popup.
                :max-height (* 3 (/ (frame-text-height) 4))))

(defun markdown-mermaid-inline--update-overlay (ov)
  "Make OV show its diagram, its error, or its source, as appropriate."
  (let* ((key (overlay-get ov 'markdown-mermaid-inline-key))
         (failure (gethash key markdown-mermaid-inline--failures))
         (image (and (not failure)
                     (not (eq ov markdown-mermaid-inline--revealed))
                     (file-exists-p (markdown-mermaid-inline--file key))
                     (markdown-mermaid-inline--image key))))
    (overlay-put ov 'display image)
    (overlay-put ov 'face (and image 'default))
    ;; Override the `invisible' property of fences hidden by
    ;; `markdown-hide-markup', which would otherwise swallow the image.
    (overlay-put ov 'invisible (and image (consp buffer-invisibility-spec)
                                    'markdown-mermaid-inline))
    (overlay-put ov 'after-string
                 (and failure
                      (propertize (concat "  " failure) 'face 'error)))))

(defun markdown-mermaid-inline--delete-overlays ()
  "Delete all the diagram overlays of the buffer."
  (mapc #'delete-overlay markdown-mermaid-inline--overlays)
  (setq markdown-mermaid-inline--overlays nil
        markdown-mermaid-inline--revealed nil))

(defun markdown-mermaid-inline--overlay-at (pos)
  "Return the diagram overlay touching POS, if any."
  (cl-find-if (lambda (ov)
                (and (overlay-buffer ov)
                     (<= (overlay-start ov) pos (overlay-end ov))))
              markdown-mermaid-inline--overlays))

(defun markdown-mermaid-inline--refresh ()
  "Synchronize the diagrams with the buffer text.
If the buffer is not displayed, wait until it is."
  (if-let ((window (get-buffer-window nil t)))
      (markdown-mermaid-inline--refresh-in window)
    (setq markdown-mermaid-inline--pending t)))

(defun markdown-mermaid-inline--refresh-in (window)
  "Synchronize the diagrams with the buffer text, as displayed in WINDOW."
  (setq markdown-mermaid-inline--dirty nil
        markdown-mermaid-inline--pending nil
        markdown-mermaid-inline--width (window-body-width window t))
  (markdown-mermaid-inline--delete-overlays)
  (let ((theme (markdown-mermaid-inline--theme))
        (pos (window-point window)))
    (pcase-dolist (`(,beg ,end ,source) (markdown-mermaid-inline--blocks))
      (let ((ov (make-overlay beg end))
            (key (markdown-mermaid-inline--key source theme)))
        (overlay-put ov 'markdown-mermaid-inline-key key)
        (overlay-put ov 'evaporate t)
        ;; Let folded headings hide diagrams.
        (overlay-put ov 'priority -1)
        (push ov markdown-mermaid-inline--overlays)
        (if (<= beg pos end)
            ;; Being edited: render once point leaves.
            (setq markdown-mermaid-inline--revealed ov
                  markdown-mermaid-inline--dirty t)
          (unless (or (gethash key markdown-mermaid-inline--failures)
                      (file-exists-p (markdown-mermaid-inline--file key)))
            (markdown-mermaid-inline--enqueue key source theme)))
        (markdown-mermaid-inline--update-overlay ov))))
  (markdown-mermaid-inline--process-queue))

;;; Hooks

(defun markdown-mermaid-inline--post-command ()
  "Reveal the block at point and restore the one point left."
  (let ((ov (markdown-mermaid-inline--overlay-at (point)))
        (left markdown-mermaid-inline--revealed))
    (unless (eq ov left)
      (if (and left markdown-mermaid-inline--dirty)
          (markdown-mermaid-inline--refresh)
        (setq markdown-mermaid-inline--revealed ov)
        (when (and left (overlay-buffer left))
          (markdown-mermaid-inline--update-overlay left))
        (when ov
          (markdown-mermaid-inline--update-overlay ov))))))

(defun markdown-mermaid-inline--schedule (&rest _)
  "Refresh the current buffer once Emacs is idle."
  (setq markdown-mermaid-inline--dirty t)
  (when (timerp markdown-mermaid-inline--timer)
    (cancel-timer markdown-mermaid-inline--timer))
  (setq markdown-mermaid-inline--timer
        (run-with-idle-timer
         markdown-mermaid-inline-idle-delay nil
         (lambda (buffer)
           (when (buffer-live-p buffer)
             (with-current-buffer buffer
               (setq markdown-mermaid-inline--timer nil)
               (when markdown-mermaid-inline-mode
                 (markdown-mermaid-inline--refresh)))))
         (current-buffer))))

(defun markdown-mermaid-inline--window-changed (window)
  "Update the diagrams if WINDOW has just displayed them or changed width."
  (with-current-buffer (window-buffer window)
    (cond
     ((not markdown-mermaid-inline-mode))
     (markdown-mermaid-inline--pending
      (markdown-mermaid-inline--refresh))
     ((not (eql markdown-mermaid-inline--width (window-body-width window t)))
      (markdown-mermaid-inline--schedule)))))

(defun markdown-mermaid-inline--theme-changed (&rest _)
  "Render diagrams again to match a new Emacs theme."
  (dolist (buffer (markdown-mermaid-inline--buffers))
    (with-current-buffer buffer
      (markdown-mermaid-inline--schedule))))

(defun markdown-mermaid-inline--disable ()
  "Turn off `markdown-mermaid-inline-mode'."
  (markdown-mermaid-inline-mode -1))

;;;###autoload
(define-minor-mode markdown-mermaid-inline-mode
  "Display Mermaid code blocks as diagrams.
The source of a block is shown while point is in it."
  :lighter nil
  (when (and markdown-mermaid-inline-mode
             (not (and (display-images-p)
                       (executable-find markdown-mermaid-inline-executable))))
    (setq markdown-mermaid-inline-mode nil)
    (user-error "Inline Mermaid diagrams need a graphical display and `%s'"
                markdown-mermaid-inline-executable))
  (if markdown-mermaid-inline-mode
      (progn
        (add-hook 'post-command-hook #'markdown-mermaid-inline--post-command nil t)
        (add-hook 'after-change-functions #'markdown-mermaid-inline--schedule nil t)
        (add-hook 'window-buffer-change-functions
                  #'markdown-mermaid-inline--window-changed nil t)
        (add-hook 'window-size-change-functions
                  #'markdown-mermaid-inline--window-changed nil t)
        (add-hook 'change-major-mode-hook #'markdown-mermaid-inline--disable nil t)
        (when (boundp 'enable-theme-functions)
          (add-hook 'enable-theme-functions #'markdown-mermaid-inline--theme-changed))
        ;; Toggling the mode retries failed diagrams.
        (clrhash markdown-mermaid-inline--failures)
        (markdown-mermaid-inline--prune)
        (markdown-mermaid-inline--refresh))
    (remove-hook 'post-command-hook #'markdown-mermaid-inline--post-command t)
    (remove-hook 'after-change-functions #'markdown-mermaid-inline--schedule t)
    (remove-hook 'window-buffer-change-functions
                 #'markdown-mermaid-inline--window-changed t)
    (remove-hook 'window-size-change-functions
                 #'markdown-mermaid-inline--window-changed t)
    (remove-hook 'change-major-mode-hook #'markdown-mermaid-inline--disable t)
    (when (timerp markdown-mermaid-inline--timer)
      (cancel-timer markdown-mermaid-inline--timer)
      (setq markdown-mermaid-inline--timer nil))
    (markdown-mermaid-inline--delete-overlays)))

(provide 'markdown-mermaid-inline)
;;; markdown-mermaid-inline.el ends here
