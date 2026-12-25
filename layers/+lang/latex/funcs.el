;;; funcs.el --- Auctex Layer Functions File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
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


(defun spacemacs//latex-company-command-prefix (original regexp)
  "Limit ORIGINAL's control-word REGEXP to the current token.
company-auctex 20200529 performs three unbounded searches in ordinary
prose.  Only control words are single tokens.  Label and bibliography
arguments can span lines."
  (if (equal regexp "\\\\\\([a-zA-Z]*\\)\\=")
      (save-restriction
        (narrow-to-region (save-excursion (skip-chars-backward "^ \t\r\n") (point))
                          (point-max))
        (funcall original regexp))
    (funcall original regexp)))

(defun spacemacs//latex-company-citation (original command &rest args)
  "Keep whitespace after commas outside the citation replacement.
Only change the prefix returned by ORIGINAL for Company's prefix COMMAND.
Pass other requests and ARGS through unchanged."
  (let ((result (apply original command args)))
    (if (and (eq command 'prefix) (stringp result))
        (string-trim-left result)
      result)))

(defun spacemacs//latex-setup-company ()
  "Conditionally setup company based on backend."
  ;; Only register auctex and math backends when not using lsp, avoiding eager
  ;; loads of `company-math'/`math-symbol-lists'/`company-auctex' and idle
  ;; fallthrough scans in lsp buffers.  Keep reftex backends registered so
  ;; they remain accessible via `company-other-backend' even when using lsp.
  (when (and (not (eq latex-backend 'lsp))
             (configuration-layer/package-used-p 'company-auctex))
    (if (configuration-layer/package-used-p 'company-math)
        (spacemacs|add-company-backends
          :backends (company-math-symbols-unicode
                     company-math-symbols-latex
                     company-auctex-macros
                     company-auctex-symbols
                     company-auctex-environments)
          :modes LaTeX-mode)
      (spacemacs|add-company-backends
        :backends (company-auctex-macros
                   company-auctex-symbols
                   company-auctex-environments)
        :modes LaTeX-mode)))
  (when (configuration-layer/package-used-p 'company-reftex)
    (spacemacs|add-company-backends
      :backends company-reftex-labels
      company-reftex-citations
      :modes LaTeX-mode))
  (when (eq latex-backend 'lsp)
    (spacemacs|add-company-backends
      :backends company-capf
      :modes LaTeX-mode)))

(defun spacemacs//latex-enable-evil-tex ()
  "Enable `evil-tex-mode', loading `evil-surround' first when used.
`evil-tex' checks at load time whether `evil-surround' is loaded and falls back
to binding its text objects into the global Evil maps if not."
  (when (configuration-layer/package-used-p 'evil-surround)
    (require 'evil-surround nil t))
  (evil-tex-mode 1))

(defun spacemacs//latex-enable-magic ()
  "Use AUCTeX's math syntax when activating Magic LaTeX after a style update."
  (when (and (derived-mode-p 'latex-mode 'LaTeX-mode)
             (not (bound-and-true-p magic-latex-buffer)))
    ;; Magic chooses its syntax table from the syntactic face function.
    ;; If this is unset it treats dollar signs as string delimiters.
    (font-lock-set-defaults)
    (magic-latex-buffer 1)))

(defun spacemacs//latex-flycheck-on-display (window)
  "Start local syntax checking for the LaTeX buffer displayed in WINDOW."
  ;; A window change can be reported with a different current buffer.
  (with-current-buffer (window-buffer window)
    (remove-hook 'window-buffer-change-functions #'spacemacs//latex-flycheck-on-display t)
    (spacemacs//latex-maybe-enable-flycheck)))

(defun spacemacs//latex-maybe-enable-flycheck ()
  "Check a displayed LaTeX file if no global or LSP checker took over."
  (when (and (bound-and-true-p syntax-checking-enable-by-default)
             (not (or (bound-and-true-p global-flycheck-mode)
                      (bound-and-true-p flycheck-mode)
                      (bound-and-true-p lsp-mode)))
             (let ((find (or (bound-and-true-p flycheck-executable-find) #'executable-find))
                   (disabled (bound-and-true-p flycheck-disabled-checkers)))
               (or (bound-and-true-p flycheck-checker)
                   (and (not (memq 'tex-chktex disabled))
                        (funcall find (or (bound-and-true-p flycheck-tex-chktex-executable)
                                          "chktex")))
                   (and (not (memq 'tex-lacheck disabled))
                        (funcall find (or (bound-and-true-p flycheck-tex-lacheck-executable)
                                          "lacheck"))))))
    (require 'flycheck)
    (flycheck-mode-on-safe)))

(defun spacemacs//latex-defer-flycheck ()
  "Avoid starting checkers for hidden chapters opened by RefTeX."
  (when (and buffer-file-name (not (file-remote-p buffer-file-name))
             (not (bound-and-true-p global-flycheck-mode)))
    (if (get-buffer-window (current-buffer) t)
        (spacemacs//latex-maybe-enable-flycheck)
      (add-hook 'window-buffer-change-functions #'spacemacs//latex-flycheck-on-display nil t))))

(defun spacemacs//latex-setup-backend ()
  "Start LaTeX language services only for file-backed buffers."
  (when (and (eq latex-backend 'lsp) buffer-file-name)
    (require 'lsp-mode)
    ;; The standard lsp-mode client loader requires lsp-latex on first
    ;; connection.  Keep explicit registration for custom client lists.
    (unless (and (bound-and-true-p lsp-auto-configure)
                 (memq 'lsp-latex (bound-and-true-p lsp-client-packages)))
      (require 'lsp-latex))
    (lsp-deferred)))

(defun spacemacs//latex-setup-pdf-tools ()
  "Conditionally setup pdf-tools."
  (when latex-view-with-pdf-tools
    (if (configuration-layer/layer-used-p 'pdf)
        (progn
          (setf (alist-get 'output-pdf TeX-view-program-selection) '("PDF Tools"))
          (when latex-view-pdf-in-split-window
            (setq pdf-sync-forward-display-action
                  '(nil . ((inhibit-same-window . t))))))
      (spacemacs-buffer/warning "Latex Layer: latex-view-with-pdf-tools is non-nil but pdf layer is not installed, this setting will have no effect."))))

(defun spacemacs//latex-refresh-output (file)
  "Refresh FILE only when the compiler produced usable output.
AUCTeX can run the finished hook even when latexmk exits unsuccessfully.
In the sentinel, the exited process has already disappeared from
`get-buffer-process' but is still in `compilation-in-progress'."
  (let ((job (seq-find (lambda (process)
                         (and (processp process)
                              (eq (process-buffer process) (current-buffer))))
                       (bound-and-true-p compilation-in-progress))))
    (if (and (file-readable-p file)
             (if job
                 (and (eq (process-status job) 'exit)
                      (zerop (process-exit-status job)))
               ;; Synchronous jobs have no process.  AUCTeX indexes errors
               ;; by master, which must be looked up from the source buffer.
               (not (and (buffer-live-p (bound-and-true-p TeX-command-buffer))
                         (fboundp 'TeX-error-report-has-errors-p)
                         (with-current-buffer TeX-command-buffer
                           (TeX-error-report-has-errors-p))))))
        (TeX-revert-document-buffer file)
      (message "LaTeX build failed or output missing. Preview may be stale: %s" file))))

(defun spacemacs//latex-build-command ()
  "Resolve `latex-build-command' against AUCTeX's case-sensitive command list.
Honor custom commands, including the old adapter's spelling.  AUCTeX
before 14.0.5 has no native LaTeXMk command."
  (cond
   ((assoc latex-build-command TeX-command-list) latex-build-command)
   ((member latex-build-command '("LatexMk" "LaTeXMk"))
    (cond ((assoc "LaTeXMk" TeX-command-list) "LaTeXMk")
          ((assoc "LatexMk" TeX-command-list) "LatexMk")
          (t "LaTeX")))
   (t (user-error "Unknown AUCTeX command: %s" latex-build-command))))

(defun latex/build ()
  "Save the document and build its master unless latexmk already watches it."
  (interactive)
  (let ((command (spacemacs//latex-build-command))
        (TeX-save-query nil))
    (with-current-buffer (or (buffer-base-buffer) (current-buffer))
      (when (and (derived-mode-p 'latex-mode)
                 (memq TeX-master '(nil shared dwim))
                 (fboundp 'spacemacs//latex-master-file))
        (spacemacs//latex-master-file 'choose)))
    (TeX-save-document (TeX-master-file))
    (if (and (featurep 'spacemacs-latex-build)
             (spacemacs//latex-continuous-process))
        (message "Continuous latexmk is watching this document for changes")
      (TeX-command command #'TeX-master-file -1))))

(defvar LaTeX-current-environment)

(defun latex//autofill-environment ()
  "Return the innermost complete environment, nil, or `no-fill'.
Stop at the first excluded environment, including enclosing ones."
  (cond
   ((null latex-nofill-env) nil)
   ((member "document" latex-nofill-env) 'no-fill)
   (t
    (save-excursion
      (let ((env-re (concat TeX-grop (LaTeX-environment-name-regexp) TeX-grcl))
            (line (line-beginning-position))
            (first t) inner env)
        (while (and (not (eq inner 'no-fill))
                    (not (equal env "document"))
                    (LaTeX-backward-up-environment 1))
          (save-excursion
            (setq env (when (re-search-forward env-re nil t)
                        (match-string-no-properties 1)))
            (when (and first (<= (point) line))
              (setq inner env))
            (setq first nil)
            (when (member env latex-nofill-env)
              (setq inner 'no-fill))))
        inner)))))

(defun latex//autofill ()
  "Fill overflowing lines outside `latex-nofill-env' environments."
  (let ((justify (current-justification))
        (fc (current-fill-column)))
    (unless (or (not justify)
                (null fc)
                (and (eq justify 'left)
                     (<= (current-column) fc)))
      (let ((env (latex//autofill-environment)))
        (unless (eq env 'no-fill)
          ;; AUCTeX consults this binding in `LaTeX-indent-calculate'.
          ;; Reuse the scan only if breaking the line cannot change the
          ;; enclosing environment or move the break into a comment.
          (let ((LaTeX-current-environment
                 (or (bound-and-true-p LaTeX-current-environment)
                     (and env (memq major-mode '(LaTeX-mode latex-mode))
                          (not fill-prefix)
                          (equal TeX-esc "\\") (equal comment-start "%")
                          (save-excursion
                            (beginning-of-line)
                            (unless (re-search-forward "%\\|\\\\\\(?:begin\\|end\\)"
                                                       (line-end-position) t)
                              env))))))
            (do-auto-fill)))))))

(defun latex/auto-fill-mode (&optional arg)
  "Toggle auto-fill-mode using the custom auto-fill function."
  (interactive (list (or current-prefix-arg 'toggle)))
  (auto-fill-mode arg)
  (when auto-fill-function
    (setq auto-fill-function 'latex//autofill)))

;; Rebindings for TeX-font
(defun latex/font-bold () (interactive) (TeX-font nil ?\C-b))
(defun latex/font-medium () (interactive) (TeX-font nil ?\C-m))
(defun latex/font-code () (interactive) (TeX-font nil ?\C-t))
(defun latex/font-emphasis () (interactive) (TeX-font nil ?\C-e))
(defun latex/font-italic () (interactive) (TeX-font nil ?\C-i))
(defun latex/font-clear () (interactive) (TeX-font nil ?\C-d))
(defun latex/font-calligraphic () (interactive) (TeX-font nil ?\C-a))
(defun latex/font-small-caps () (interactive) (TeX-font nil ?\C-c))
(defun latex/font-sans-serif () (interactive) (TeX-font nil ?\C-f))
(defun latex/font-normal () (interactive) (TeX-font nil ?\C-n))
(defun latex/font-serif () (interactive) (TeX-font nil ?\C-r))
(defun latex/font-oblique () (interactive) (TeX-font nil ?\C-s))
(defun latex/font-upright () (interactive) (TeX-font nil ?\C-u))
