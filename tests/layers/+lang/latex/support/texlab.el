;;; texlab.el --- Exercise the real TexLab commands in a private project -*- lexical-binding: t; -*-

(unless (equal bench-profile "texlab") (error "Use run.py --texlab"))
(load "flycheck-autoloads" nil t)
(load "yasnippet-autoloads" nil t)
(load (expand-file-name "layers/+tools/lsp/funcs.el" bench-root) nil t)
(defvar lsp-navigation 'both)
(bench-setup)
(setq lsp-client-packages '(lsp-latex lsp-tex)
      lsp-restart 'ignore
      lsp-keep-workspace-alive nil
      lsp-auto-guess-root t
      lsp-guess-root-without-session t
      lsp-auto-register-remote-clients nil
      lsp-enable-suggest-server-download nil
      lsp-response-timeout 15
      lsp-session-file (expand-file-name "session" user-emacs-directory)
      lsp-server-install-dir (expand-file-name "lsp" user-emacs-directory)
      lsp-latex-build-args '("-pdf" "-norc" "-no-shell-escape"
                             "-interaction=nonstopmode" "-synctex=1" "%f")
      lsp-latex-forward-search-executable (expand-file-name "viewer")
      lsp-latex-forward-search-args '("%p" "%f" "%l")
      reftex-auto-view-crossref nil)

;; Capture the server's actual forward search arguments without opening a viewer.
(with-temp-file "viewer"
  (insert "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$HOME/viewer.tmp\" && "
          "mv \"$HOME/viewer.tmp\" \"$HOME/viewer.log\"\n"))
(set-file-modes "viewer" #o700)
(with-temp-file "main.tex"
  (insert "\\documentclass{article}\n\\begin{document}\n\\section{Start}\\label{sec:dup}\n"
          "\\input{chapter}\n\\bibliographystyle{plain}\n\\bibliography{refs}\n\\end{document}\n"))
(with-temp-file "chapter.tex"
  (insert "\\section{End}\\label{sec:dup}\nMissing \\ref{sec:unknown} or \\cite{someone}.\n"
          "\\begin{quote}\nTest body with \\cite{smith}.\n\\end{quote}\n"))
(with-temp-file "refs.bib"
  (insert "@article{smith, title = {Example}, author = {Pat Smith}, journal = {J}, year = {2024}}\n"
          "@article{other, title = {Uncited}, author = {Pat Smith}, journal = {J}, year = {2025}}\n"))

(defun bench-wait (predicate)
  (let ((deadline (+ 10 (float-time))))
    (while (and (< (float-time) deadline) (not (funcall predicate)))
      (accept-process-output nil 0.05))
    (unless (funcall predicate) (error "Timed out waiting for %S" predicate))))

(defun bench-invoke (keys)
  (let ((cmd (key-binding (kbd (concat "SPC m " keys)))))
    (cl-assert (commandp cmd))
    (call-interactively cmd)))

(let ((paper (find-file-noselect "main.tex")))
  (switch-to-buffer paper)
  (unwind-protect
      (progn
        (lsp--init-if-visible)
        (bench-wait (lambda () (bound-and-true-p lsp-managed-mode)))
        (spacemacs/lsp-bind-keys)
        (evil-normal-state)
        (save-window-excursion
          (bench-invoke "L g")
          (goto-char (point-min))
          (cl-assert (search-forward "chapter.tex" nil t)))
        (switch-to-buffer paper)
        (let ((current-prefix-arg '(4))) (bench-invoke "L b"))
        (cl-assert (and (file-exists-p "main.pdf") (file-exists-p "main.synctex.gz")))
        ;; Exercise the cancellation RPC on an idle server.
        (bench-invoke "L k")
        (goto-char (point-min))
        (search-forward "Start")
        (bench-invoke "L v")
        (bench-wait (lambda () (file-exists-p "viewer.log")))
        (with-temp-buffer
          (insert-file-contents "viewer.log")
          (pcase-let ((`(,pdf ,source ,line) (split-string (buffer-string) "\n" t)))
            (cl-assert (and (file-equal-p pdf "main.pdf")
                            (file-equal-p source "main.tex")
                            (equal line "3")))))
        (let (items)
          ;; Capture the list normally displayed by xref. Keep the real
          ;; server's diagnostic cache and RefTeX's multi-file index.
          (bench-wait (lambda () (>= (hash-table-count (lsp-diagnostics t)) 3)))
          (cl-letf (((symbol-function 'lsp-show-xrefs) (lambda (x &rest _) (setq items x))))
            (bench-invoke "P r"))
          (dolist (kind '("Duplicate label" "Undefined label" "Undefined citation"
                          "Unused bibliography entry"))
            (cl-assert (member kind (mapcar #'xref-item-summary items)))))
        (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "newenv")))
          (bench-invoke "L e"))
        (dolist (tag '("\\begin{newenv}" "\\end{newenv}"))
          (cl-assert (string-match-p (regexp-quote tag) (buffer-string))))
        (princ "PASS TexLab graph, build, cancel, forward search, references and environment edit\n"))
    (with-current-buffer paper
      (mapc #'lsp-workspace-shutdown (lsp-workspaces))
      (set-buffer-modified-p nil))))

;;; texlab.el ends here
