;;; spacemacs-latex-build.el --- On-demand continuous LaTeX builds -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software: you can redistribute it and/or modify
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
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Let latexmk watch the saved dependencies.  Keep its long-lived job
;; separate from AUCTeX's finite commands and the user's diagnostics.

;;; Code:

(require 'subr-x)

(declare-function spacemacs//latex-master-file "spacemacs-latex-project" (&optional unresolved))
(declare-function TeX-command-expand "ext:tex" (command &optional list))
(declare-function TeX-process-buffer "ext:tex" (name))
(declare-function TeX-process-environment "ext:tex" ())
(declare-function TeX-kill-job "ext:tex" ())
(declare-function lsp-workspaces "ext:lsp-mode" ())
(declare-function lsp-can-execute-command? "ext:lsp-mode" (command-name))
(declare-function lsp-latex-cancel-build "ext:lsp-latex" ())
(defvar TeX-engine)
(defvar TeX-output-dir)

(defvar spacemacs--latex-builds nil
  "Alist of master file truenames and their live latexmk watchers.")

(defun spacemacs//latex-continuous-process (&optional master)
  "Return the live watcher for MASTER or the current document, if any."
  (when spacemacs--latex-builds
    (let* ((file (or master (spacemacs//latex-master-file)))
           (job (unless (file-remote-p file)
                  (cdr (assoc (file-truename file) spacemacs--latex-builds)))))
      (when (process-live-p job) job))))

(defun spacemacs//latex-watch-engine ()
  "Choose a distinct latexmk rule per engine, deferring DVI chains to AUCTeX."
  (cond
   ;; Using -pdf with an overridden pdflatex can reuse a stale PDF when
   ;; switching engines without editing the source.
   ((eq TeX-engine 'xetex) '("-xelatex"))
   ((not (memq TeX-engine '(default luatex)))
    (user-error "Unsupported continuous build engine: %s" TeX-engine))
   ((or (and (boundp 'TeX-PDF-mode) (not TeX-PDF-mode))
        (bound-and-true-p TeX-PDF-from-DVI))
    (let ((flags (TeX-command-expand "%(latexmk-out)")))
      (when (equal flags "%(latexmk-out)")
        (user-error "Update AUCTeX for continuous DVI builds"))
      (split-string-and-unquote flags)))
   ((eq TeX-engine 'luatex) '("-lualatex"))
   (t '("-pdf"))))

(defun spacemacs//latex-watch-command (master)
  "Build the latexmk argument list for MASTER in its own directory."
  (when (and TeX-output-dir (file-remote-p TeX-output-dir))
    (user-error "Continuous builds need a local output directory"))
  (append (list (or (executable-find "latexmk")
                    (user-error "Install latexmk for continuous builds"))
                "-pvc" "-view=none" "-interaction=nonstopmode" "-file-line-error")
          (spacemacs//latex-watch-engine)
          (when (bound-and-true-p TeX-source-correlate-mode) '("-synctex=1"))
          (when TeX-output-dir (list (concat "-outdir=" TeX-output-dir)))
          (list (concat "./" (file-name-nondirectory master)))))

(defun spacemacs//latex-watch-output (job text)
  "Append TEXT to JOB's log, periodically dropping old output."
  (when (buffer-live-p (process-buffer job))
    (internal-default-process-filter job text)
    (with-current-buffer (process-buffer job)
      (when (> (buffer-size) 131072)
        (save-restriction
          (widen)
          (let ((inhibit-read-only t))
            (delete-region (point-min) (- (point-max) 65536))))))))

(defun spacemacs//latex-stop-watcher (job)
  "Stop JOB and release its log, including when closing the log itself."
  (when (process-live-p job)
    (let ((log (process-buffer job)))
      (set-process-buffer job nil)
      (delete-process job)
      (when (and (buffer-live-p log) (not (eq log (current-buffer))))
        (kill-buffer log)))))

(defun spacemacs//latex-start-watcher (master)
  "Watch MASTER from its own directory until the initiating buffer closes."
  (unless (and (file-regular-p master) (file-readable-p master))
    (user-error "Save the master before starting a continuous build"))
  (when (or (bound-and-true-p auctex-cont-latexmk-mode)
            (and (bound-and-true-p lsp-mode)
                 (bound-and-true-p lsp-latex-build-on-save)))
    (user-error "Disable the existing automatic build before starting latexmk"))
  (when (and (fboundp 'TeX-process-buffer)
             (let ((buf (TeX-process-buffer (file-name-sans-extension master))))
               (and buf (get-buffer-process buf))))
    (user-error "Finish the AUCTeX job before starting a continuous build"))
  (let* ((owner (current-buffer))
         (default-directory (file-name-directory master))
         (TeX-output-dir
          (when (bound-and-true-p TeX-output-dir)
            (let ((dir (substitute-in-file-name TeX-output-dir)))
              (if (string-prefix-p "~" dir) (expand-file-name dir) dir))))
         (command (spacemacs//latex-watch-command master))
         (process-environment (if (fboundp 'TeX-process-environment)
                                  (TeX-process-environment)
                                process-environment))
         (key (file-truename master))
         (log (generate-new-buffer (format "*latexmk: %s*" (abbreviate-file-name master))))
         (job (condition-case err
                  (progn
                    (with-current-buffer log
                      (special-mode)
                      (buffer-disable-undo))
                    (make-process :name "latexmk" :buffer log :command command
                                  :connection-type 'pipe :noquery t
                                  :filter #'spacemacs//latex-watch-output))
                ((error quit) (kill-buffer log) (signal (car err) (cdr err)))))
         (stop (lambda () (spacemacs//latex-stop-watcher job)))
         (hooks '(kill-buffer-hook change-major-mode-hook
                  after-set-visited-file-name-hook)))
    (push (cons key job) spacemacs--latex-builds)
    (dolist (hook hooks) (add-hook hook stop nil t))
    (with-current-buffer log (add-hook 'kill-buffer-hook stop nil t))
    (set-process-sentinel
     job (lambda (process event)
           (unless (process-live-p process)
             (setq spacemacs--latex-builds
                   (rassq-delete-all process spacemacs--latex-builds))
             (when (buffer-live-p owner)
               (with-current-buffer owner
                 (dolist (hook hooks) (remove-hook hook stop t))))
             (when (buffer-live-p (process-buffer process))
               (with-current-buffer (process-buffer process)
                 (remove-hook 'kill-buffer-hook stop t)
                 (message "latexmk %s (see %s)" (string-trim event) (buffer-name)))))))
    (condition-case err
        (display-buffer log)
      ((error quit) (spacemacs//latex-stop-watcher job) (signal (car err) (cdr err))))
    (message "Watching %s with latexmk" master)
    job))

;;;###autoload
(defun spacemacs/latex-toggle-continuous-build (&optional show-log)
  "Toggle latexmk on the saved master and its dependencies.
With prefix SHOW-LOG, display the live log without changing the build.
Closing the source buffer that started the build or its log stops it."
  (interactive "P")
  (let* ((master (spacemacs//latex-master-file))
         (job (spacemacs//latex-continuous-process master)))
    (cond
     (show-log
      (unless job (user-error "No continuous build for this document"))
      (display-buffer (process-buffer job)))
     (job (spacemacs//latex-stop-watcher job)
          (message "Stopped watching %s" master))
     ((file-remote-p master) (user-error "Continuous builds need a local master"))
     (t (spacemacs//latex-start-watcher master)))))

;;;###autoload
(defun spacemacs/latex-stop-build ()
  "Stop this master's continuous build, or kill the current AUCTeX job."
  (interactive)
  (let ((job (spacemacs//latex-continuous-process)))
    (if job (spacemacs//latex-stop-watcher job) (TeX-kill-job))))

;;;###autoload
(defun spacemacs/latex-cancel-texlab-build ()
  "Ask a connected TexLab server to cancel its current build."
  (interactive)
  (unless (and (bound-and-true-p lsp-mode)
               (fboundp 'lsp-latex-cancel-build)
               (fboundp 'lsp-can-execute-command?)
               (fboundp 'lsp-workspaces) (lsp-workspaces)
               (lsp-can-execute-command? "texlab.cancelBuild"))
    (user-error "No connected TexLab server supports build cancellation"))
  (lsp-latex-cancel-build))

(provide 'spacemacs-latex-build)
;;; spacemacs-latex-build.el ends here
