;;; funcs.el --- ocaml Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


;;; opam libraries, toolchain and buffer environments

(defun spacemacs//ocaml-opam-query (&rest args)
  "Return nonempty output of opam ARGS, or nil if the lookup failed."
  ;; `process-lines' runs in a temporary buffer and loses buffer-local
  ;; settings such as OPAMSWITCH. Query opam from the source buffer.
  (when-let* ((opam (executable-find "opam" t)))
    (let* (status
           (output (with-output-to-string
                     (setq status (apply #'process-file (file-local-name opam) nil
                                         (list standard-output nil) nil args)))))
      (when (eq status 0)
        (setq output (string-trim-right output))
        (unless (string-empty-p output) output)))))

(defun spacemacs//ocaml-opam-path (variable)
  "Get the absolute path of VARIABLE in the current buffer's opam switch."
  (let ((path (or (spacemacs//ocaml-opam-query "var" variable "--readonly")
                  ;; opam 1.x
                  (and (equal variable "share")
                       (spacemacs//ocaml-opam-query "config" "var" variable)))))
    (and path (file-name-absolute-p path) path)))

(defvar spacemacs--ocaml-opam-start-directory nil
  "Directory for the initial switch lookup, or nil once it has run.")

(defun spacemacs//ocaml-load-opam-libraries ()
  "Load the initial switch's Emacs libraries once, before the first mode hooks."
  (when spacemacs--ocaml-opam-start-directory
    ;; A file's local switch must not add its own Lisp to the global
    ;; load path. Use the startup directory and the global environment.
    (let ((directory spacemacs--ocaml-opam-start-directory))
      (setq spacemacs--ocaml-opam-start-directory nil)
      (when (and (not (file-remote-p directory)) (file-directory-p directory))
        (with-temp-buffer
          (setq default-directory directory)
          (spacemacs//init-ocaml-opam))))))

(defun spacemacs//init-ocaml-opam ()
  "Make the active switch's optional Emacs libraries available.
The layer can also use packages installed by Spacemacs and tools on PATH."
  (if (executable-find "opam")
      (when-let* ((share (spacemacs//ocaml-opam-path "share"))
                  (site-lisp (expand-file-name "emacs/site-lisp" share))
                  ((file-directory-p site-lisp)))
        (setq opam-share share opam-load-path site-lisp)
        (add-to-list 'load-path site-lisp))
    (when (and (eq ocaml-backend 'merlin) (not (executable-find "ocamlmerlin")))
      (spacemacs-buffer/warning "Install ocamlmerlin or opam to use the Merlin backend."))))

(defun spacemacs//ocaml-opam-env (output)
  "Read the name and value pairs printed by opam env --sexp in OUTPUT."
  ;; OCaml quotes non-ASCII bytes using three decimal digits. The Lisp
  ;; reader expects octal. Leave escaped backslashes intact, including
  ;; those followed by digits in a filename.
  (let* ((read-circle nil)
         (text (replace-regexp-in-string
                (rx "\\" (or "\\" (= 3 digit)))
                (lambda (escape)
                  (if (= (length escape) 2) escape
                    (let ((byte (string-to-number (substring escape 1))))
                      (when (> byte 255) (error "Invalid byte in opam output"))
                      (format "\\%03o" byte))))
                output t t))
         (parsed (read-from-string text))
         (entries (car parsed)))
    (when (and (consp entries) (proper-list-p entries)
               (string-blank-p (substring text (cdr parsed)))
               (seq-every-p (lambda (entry)
                              (pcase entry
                                (`(,(pred stringp) ,(pred stringp))
                                 (and (not (string-empty-p (car entry)))
                                      (not (string-match-p "[=\0]" (car entry)))
                                      (not (string-match-p "\0" (cadr entry)))))))
                            entries))
      (mapcar (lambda (entry)
                (mapcar (lambda (s) (decode-coding-string s 'utf-8-unix)) entry))
              entries))))

(defun spacemacs//ocaml-setup-opam-switch ()
  "Apply the selected opam switch to this buffer without switching globally."
  (when-let* (ocaml-opam-switch
              ((not (file-remote-p default-directory)))
              (switch (if (eq ocaml-opam-switch 'local)
                          (when-let* ((root (locate-dominating-file
                                             default-directory
                                             "_opam/.opam-switch/switch-config")))
                            (directory-file-name (expand-file-name root)))
                        ocaml-opam-switch)))
    ;; Read opam's data format. Never evaluate shell output or change the
    ;; global environment, even when two projects use different compilers.
    (let* ((output (with-output-to-string
                     (unless (equal 0 (process-file
                                       "opam" nil (list standard-output nil) nil
                                       "env" "--sexp" "--set-switch"
                                       (concat "--switch=" switch)))
                       (user-error "Could not load opam switch %s" switch))))
           (entries (ignore-errors (spacemacs//ocaml-opam-env output))))
      (unless entries
        (user-error "Unexpected environment from opam for switch %s" switch))
      (setq-local process-environment (copy-sequence process-environment))
      (dolist (entry entries)
        (setenv (car entry) (cadr entry)))
      (setq-local exec-path (append (parse-colon-path (getenv "PATH"))
                                    (list exec-directory)))
      ;; Merlin's own opam lookup runs in a temporary buffer, which would
      ;; lose the environment we just selected. Respect custom commands.
      (when (and (derived-mode-p 'tuareg-mode)
                 (eq ocaml-backend 'merlin)
                 (or (not (boundp 'merlin-command)) (eq merlin-command 'opam)))
        (setq-local merlin-command "ocamlmerlin")))))

(defun spacemacs//ocaml-tool (program)
  "Return the command for PROGRAM in the current opam switch or on PATH."
  (let ((bin (spacemacs//ocaml-opam-path "bin"))
        (remote (file-remote-p default-directory)))
    (cond
     ((and bin (let ((exec-path (list (concat remote bin)))) (executable-find program)))
      (concat "opam exec -- " program))
     ((executable-find program t) program)
     (t (user-error "Cannot find %s in the current opam switch or on PATH" program)))))

;;; Project roots, backends and diagnostics

(defun spacemacs//ocaml-dune-project (directory)
  "Find a Dune workspace for project.el when VC has no project."
  (when-let* ((default-directory directory)
              (root (spacemacs//ocaml-dune-root)))
    (cons 'transient root)))

(defun spacemacs//ocaml-setup-project ()
  "Give project.el a Dune fallback in OCaml, Dune and opam buffers."
  (add-hook 'project-find-functions #'spacemacs//ocaml-dune-project 90 t))

(defun spacemacs//ocaml-configure-lsp ()
  "Send the selected workspace settings to ocamllsp."
  (when ocaml-lsp-server-settings
    (lsp-notify "workspace/didChangeConfiguration"
                (list :settings ocaml-lsp-server-settings))))

(defun spacemacs//ocaml-setup-lsp-jumps ()
  "Use xref for OCaml jumps when the LSP layer's peek UI is unavailable."
  ;; The LSP layer installs an asynchronous peek handler. Spacemacs
  ;; stops looking for a handler even when that command is unavailable.
  (unless (and (bound-and-true-p lsp-use-lsp-ui)
               (configuration-layer/package-used-p 'lsp-ui))
    (add-to-list 'spacemacs-jump-handlers #'xref-find-definitions)))

(defun spacemacs//ocaml-keep-selected-backend ()
  "Decline Eglot's automatic adoption of a buffer using another backend."
  ;; Eglot visits all matching files when a server connects. Its hook
  ;; runs after didOpen, so close this document without shutting down
  ;; the server, which may still be attaching to its first Eglot buffer.
  (when (and (not (eq ocaml-backend 'eglot)) (eglot-managed-p))
    (let ((eglot-autoshutdown nil))
      (eglot--signal-textDocument/didClose)
      (eglot--managed-mode-off))
    (when (bound-and-true-p merlin-mode)
      (setq-local spacemacs-jump-handlers
                  (cons #'spacemacs/merlin-locate
                        (remq #'spacemacs/merlin-locate spacemacs-jump-handlers))))))

(defun spacemacs//ocaml-setup-backend ()
  "Start the selected OCaml backend after applying directory variables."
  (pcase ocaml-backend
    ('merlin
     (when (and (buffer-file-name (buffer-base-buffer))
                (configuration-layer/package-used-p 'merlin))
       (merlin-mode 1)
       (when (bound-and-true-p merlin-mode)
         (add-to-list 'spacemacs-jump-handlers #'spacemacs/merlin-locate))))
    ((or 'lsp 'eglot)
     (cond
      ((not (configuration-layer/layer-used-p ocaml-backend))
       (message "Enable the %s layer to use it with OCaml" ocaml-backend))
      ((eq ocaml-backend 'eglot) (eglot-ensure))
      (t
       ;; Emacs 29 and older Tuareg opam integrations register this
       ;; legacy checker globally. It has no handler for OCaml sources.
       (when (memq #'flymake-proc-legacy-flymake
                   (bound-and-true-p flymake-diagnostic-functions))
         (setq-local flymake-diagnostic-functions
                     (remq #'flymake-proc-legacy-flymake flymake-diagnostic-functions)))
       (add-hook 'lsp-after-open-hook #'spacemacs//ocaml-setup-lsp-jumps 90 t)
       (when ocaml-lsp-server-settings
         (add-hook 'lsp-ocaml-lsp-server-after-open-hook
                   #'spacemacs//ocaml-configure-lsp nil t))
       (lsp-deferred))))
    (_ (user-error "Unknown OCaml backend: %s" ocaml-backend)))
  (when (or (bound-and-true-p merlin-mode) (eq ocaml-backend 'lsp))
    (add-hook 'eglot-managed-mode-hook #'spacemacs//ocaml-keep-selected-backend 90 t)
    (when (bound-and-true-p eglot--managed-mode)
      (spacemacs//ocaml-keep-selected-backend))))

(defun spacemacs//ocaml-setup-flycheck ()
  "Enable Flycheck for Merlin.  LSP clients manage their own diagnostics."
  (when (and (derived-mode-p 'tuareg-mode)
             (bound-and-true-p merlin-mode)
             (bound-and-true-p syntax-checking-enable-by-default))
    ;; flycheck-ocaml declines some files (e.g. outside a Dune project).
    ;; Its predicate checks for duplicate diagnostics, so probe with
    ;; Merlin's own checker off before handing the buffer to Flycheck.
    (when (and (configuration-layer/package-used-p 'flycheck-ocaml)
               (let ((merlin-error-after-save nil))
                 (flycheck-may-use-checker 'ocaml-merlin)))
      (setq-local merlin-error-after-save nil)
      (flycheck-mode 1))))

(defun spacemacs//ocaml-setup-format-on-save ()
  "Install a buffer-local formatter after reading directory variables."
  (when (and ocaml-format-on-save
             buffer-file-name
             (member (file-name-extension buffer-file-name) '("ml" "mli"))
             (or (not (eq ocaml-format-on-save 'project))
                 (locate-dominating-file buffer-file-name ".ocamlformat")))
    (add-hook 'before-save-hook #'ocamlformat-before-save nil t)))

;;; Navigation and interface preview

(defun spacemacs/merlin-locate ()
  (interactive)
  (let ((merlin-locate-in-new-window 'never))
    (merlin-locate)))

(defun spacemacs/merlin-locate-other-window ()
  (interactive)
  (let ((merlin-locate-in-new-window 'always))
    (merlin-locate)))

(defun spacemacs//ocaml-merlin-interface ()
  "Infer the implementation's signature using the current Merlin project."
  ;; Like Tuareg, ask for the type of a module containing the source. Keep
  ;; the filename and switch so Merlin can resolve other modules in Dune.
  (let ((source (current-buffer)))
    (save-restriction
      (widen)
      (with-temp-buffer
        (dolist (var '(process-environment exec-path merlin-command
                       merlin-buffer-configuration merlin-buffer-extensions
                       merlin-buffer-flags merlin-buffer-packages-path))
          (set (make-local-variable var) (buffer-local-value var source)))
        (insert "module Interface = struct\n")
        (insert-buffer-substring-no-properties source)
        (insert "\nend")
        (let* ((buffer-file-name (buffer-file-name source))
               (types (merlin-call "type-enclosing" "-position" "1:0" "-index" 0))
               (sig (alist-get 'type (car types))))
          (when (and (stringp sig) (string-prefix-p "sig" sig)
                     (string-suffix-p "end" sig))
            (string-trim (replace-regexp-in-string "^  " "" (substring sig 3 -3)))))))))

(defun spacemacs/ocaml-preview-interface ()
  "Show a fresh, read-only preview of the current .ml buffer's interface."
  (interactive)
  (unless (and buffer-file-name (equal (file-name-extension buffer-file-name) "ml"))
    (user-error "Open an OCaml implementation (.ml) first"))
  (let ((signature
         (cond
          ((bound-and-true-p merlin-mode)
           (spacemacs//ocaml-merlin-interface))
          ((bound-and-true-p lsp-managed-mode)
           (lsp-request "ocamllsp/inferIntf" (vector (lsp--buffer-uri))))
          ((and (fboundp 'eglot-managed-p) (eglot-managed-p))
           (eglot--signal-textDocument/didChange)
           (jsonrpc-request (eglot-current-server) :ocamllsp/inferIntf
                            (vector (plist-get (eglot--TextDocumentIdentifier) :uri))))
          (t (user-error "Enable Merlin or connect ocamllsp first")))))
    (unless (and (stringp signature) (not (string-blank-p signature)))
      (user-error "No interface inferred for this buffer"))
    (let ((preview (generate-new-buffer
                    (format "*%si (inferred)*" (file-name-nondirectory buffer-file-name)))))
      (with-current-buffer preview
        (insert (string-trim-right signature) "\n")
        (goto-char (point-min))
        (delay-mode-hooks (tuareg-mode))
        (set-buffer-modified-p nil)
        (view-mode-enter nil (lambda (buffer)
                               (unless (buffer-modified-p buffer)
                                 (kill-buffer buffer)))))
      (pop-to-buffer preview)
      ;; The base distribution lacks spacemacs-navigation's View binding.
      (when (bound-and-true-p evil-local-mode)
        (evil-local-set-key 'normal "q" #'View-quit))
      preview)))

;;; Expression and phrase selection

(defun spacemacs//ocaml-visual-region ()
  "Keep an Emacs selection active for the next Evil command."
  (when (and (bound-and-true-p evil-local-mode)
             (or (evil-normal-state-p) (evil-visual-state-p)))
    (evil-visual-select (region-beginning) (region-end) 'inclusive -1)))

(defun spacemacs/ocaml-expand-selection ()
  "Use Merlin to select the next enclosing expression."
  (interactive)
  (merlin-enclosing-expand)
  (spacemacs//ocaml-visual-region))

;;; Merlin refactoring and type hints

(defun spacemacs//ocaml-check-extracted-comments (start end text)
  "Reject a replacement of START through END with TEXT if it loses comments."
  ;; Merlin pretty-prints the extracted expression. Comments inside it
  ;; can disappear even when the refactoring succeeds.
  (save-excursion
    (goto-char start)
    (let ((offset 0))
      (while (search-forward "(*" end t)
        (let ((begin (- (point) 2)))
          (when (nth 4 (syntax-ppss (point)))
            (goto-char begin)
            (unless (and (forward-comment 1) (<= (point) end)
                         (setq offset (string-search
                                       (buffer-substring-no-properties begin (point))
                                       text offset)))
              (user-error "Extraction would drop a comment. Move it outside the expression"))
            (setq offset (+ offset (- (point) begin)))))))))

(defun spacemacs/ocaml-extract-region (start end name)
  "Ask Merlin to extract START to END into a function named NAME."
  (interactive
   (if (use-region-p)
       (list (region-beginning) (region-end) (read-string "Extract as: "))
     (user-error "Select an OCaml expression first")))
  (unless (bound-and-true-p merlin-mode)
    (user-error "Enable Merlin to extract an expression"))
  (barf-if-buffer-read-only)
  (unless (and (< start end) (<= (point-min) start end (point-max)))
    (user-error "Select an OCaml expression first"))
  (let ((case-fold-search nil))
    (unless (and (string-match-p "\\`[a-z_][a-zA-Z0-9_']*\\'" name)
                 (not (equal name "_")))
      (user-error "Expected a lowercase OCaml value name")))
  (let* ((tick (buffer-chars-modified-tick))
         (edit (merlin-call "refactoring-extract-region"
                            "-start" (merlin-unmake-point start)
                            "-end" (merlin-unmake-point end)
                            "-extract-name" name))
         (from (when-let* ((pos (alist-get 'start edit))) (merlin-make-point pos)))
         (to (when-let* ((pos (alist-get 'end edit))) (merlin-make-point pos)))
         (text (alist-get 'content edit)))
    ;; The edit replaces the whole enclosing definition. Reject partial or
    ;; ill-typed replies without touching the source, including when narrowed.
    (unless (and (= tick (buffer-chars-modified-tick))
                 from to (<= (point-min) from start end to (point-max))
                 (stringp text) (not (string-blank-p text))
                 (not (string-search "*type-error*" text)))
      (user-error "Merlin could not extract this expression"))
    (spacemacs//ocaml-check-extracted-comments from to text)
    (atomic-change-group
      (goto-char from)
      (delete-region from to)
      (insert text))
    (goto-char from)
    (deactivate-mark)))

(defvar-local spacemacs--ocaml-inlay-hints nil
  "Temporary Merlin type hints in this buffer.")

(defun spacemacs//ocaml-clear-inlay-hints (&rest _)
  "Remove this buffer's Merlin type hints when source or mode changes."
  (mapc #'delete-overlay spacemacs--ocaml-inlay-hints)
  (setq spacemacs--ocaml-inlay-hints nil)
  (dolist (hook '(after-change-functions change-major-mode-hook merlin-mode-hook))
    (remove-hook hook #'spacemacs//ocaml-clear-inlay-hints t)))

(defun spacemacs/ocaml-toggle-inlay-hints ()
  "Toggle type hints from the active OCaml backend.
Merlin hints expire on the next edit, without polling the compiler."
  (interactive)
  (cond
   (spacemacs--ocaml-inlay-hints (spacemacs//ocaml-clear-inlay-hints))
   ((bound-and-true-p merlin-mode)
    (let ((hints (merlin-call "inlay-hints"
                              "-start" (merlin-unmake-point (point-min))
                              "-end" (merlin-unmake-point (point-max))
                              "-let-binding" "true" "-pattern-binding" "true"
                              "-function-params" "true")))
      (dolist (hint hints)
        (when-let* ((point-data (alist-get 'pos hint))
                    (pos (merlin-make-point point-data))
                    (label (alist-get 'label hint))
                    ((<= (point-min) pos (point-max))))
          (let ((overlay (make-overlay pos pos)))
            (overlay-put overlay 'after-string
                         (propertize (concat " : " label) 'face 'shadow))
            (push overlay spacemacs--ocaml-inlay-hints))))
      (unless spacemacs--ocaml-inlay-hints (user-error "No type hints for this buffer"))
      (dolist (hook '(after-change-functions change-major-mode-hook merlin-mode-hook))
        (add-hook hook #'spacemacs//ocaml-clear-inlay-hints nil t))))
   ((bound-and-true-p lsp-managed-mode) (call-interactively #'lsp-inlay-hints-mode))
   ((and (fboundp 'eglot-managed-p) (eglot-managed-p))
    (call-interactively #'eglot-inlay-hints-mode))
   (t (user-error "Enable Merlin or connect ocamllsp first"))))

;;; Dune workspaces

(defun spacemacs//ocaml-dune-root ()
  "Return the Dune workspace root, if any."
  (if (and (require 'dune nil t) (fboundp 'dune-root))
      (dune-root)
    (or (locate-dominating-file default-directory "dune-workspace")
        (locate-dominating-file default-directory "dune-project"))))

(defun spacemacs//ocaml-dune-relative-name (path root)
  "Return PATH relative to ROOT, preserving Dune's on-disk spelling."
  (let ((relative (file-relative-name path root)))
    ;; macOS can store either normalization. Dune compares the raw names
    ;; it enumerates, even where file lookups accept both spellings.
    (if (or (not (eq system-type 'darwin)) (file-remote-p root)
            (not (string-match-p "[^[:ascii:]]" relative)))
        relative
      (require 'ucs-normalize)
      (let ((file-name-coding-system 'utf-8-unix)
            (directory root))
        (mapconcat
         (lambda (part)
           (when (and (string-match-p "[^[:ascii:]]" part) (file-directory-p directory))
             (let ((pattern (regexp-opt (list (ucs-normalize-NFD-string part)
                                              (ucs-normalize-NFC-string part)))))
               (setq part (or (car (directory-files directory nil
                                                     (concat "\\`" pattern "\\'") t 1))
                              part))))
           (setq directory (file-name-concat directory part))
           part)
         (split-string relative "/") "/")))))

(defun spacemacs//ocaml-dune-command ()
  "Use `dune-command' when customized, otherwise locate Dune."
  (require 'dune nil t)
  (if (and (boundp 'dune-command) (not (equal dune-command "dune")))
      dune-command
    (spacemacs//ocaml-tool "dune")))

(defun spacemacs//ocaml-dune-compilation-mode ()
  "Set up a Dune compilation buffer, including on `recompile'."
  (compilation-mode)
  ;; Tuareg and compile.el exclude spaces and commas even inside quotes.
  ;; Leave ordinary paths to Tuareg's more detailed diagnostic rule.
  (setq-local compilation-error-regexp-alist
              (cons (list (rx line-start "File \""
                              (group (* (not (any "\"\n \t,"))) (any " \t,")
                                     (* (not (any "\"\n"))))
                              "\", line" (? "s") " " (group (+ digit))
                              (? "-" (group (+ digit)))
                              (? ", character" (? "s") " " (group (+ digit))))
                          1 '(2 . 3) 4)
                    compilation-error-regexp-alist)))

(defun spacemacs//ocaml-dune-buffer-name (label _mode)
  "Name the compilation buffer for LABEL in the current Dune workspace."
  (format "*dune %s: %s*" label (abbreviate-file-name default-directory)))

(defun spacemacs//ocaml-dune-run (label &rest args)
  "Run Dune with literal ARGS in the workspace's LABEL compilation buffer."
  (require 'compile)
  (let* ((default-directory
          (or (spacemacs//ocaml-dune-root)
              (user-error "No dune-project or dune-workspace found")))
         (command
          (concat (spacemacs//ocaml-dune-command) " "
                  (mapconcat #'shell-quote-argument args " "))))
    (save-some-buffers (not compilation-ask-about-save) compilation-save-buffers-predicate)
    (compilation-start command #'spacemacs//ocaml-dune-compilation-mode
                       (apply-partially #'spacemacs//ocaml-dune-buffer-name label))))

(defun spacemacs/ocaml-dune-build ()
  "Build the Dune workspace."
  (interactive)
  (spacemacs//ocaml-dune-run 'build "build"))

(defun spacemacs/ocaml-dune-check-format ()
  "Check Dune workspace formatting and show the proposed changes."
  (interactive)
  (spacemacs//ocaml-dune-run 'fmt "build" "@fmt"))

(defun spacemacs/ocaml-dune-index ()
  "Build the Dune index used by project-wide occurrences."
  (interactive)
  (spacemacs//ocaml-dune-run 'index "build" "@ocaml-index"))

(defun spacemacs/ocaml-dune-test (&optional force)
  "Run all tests in the Dune workspace, bypassing the cache with prefix FORCE."
  (interactive "P")
  (apply #'spacemacs//ocaml-dune-run 'runtest "runtest" (when force '("--force"))))

(defun spacemacs/ocaml-dune-test-directory (&optional force)
  "Run tests under the current directory, bypassing the cache with prefix FORCE."
  (interactive "P")
  ;; A test binary with the same name takes precedence over the directory.
  ;; Request the recursive alias explicitly.
  (let* ((root (or (spacemacs//ocaml-dune-root)
                   (user-error "No dune-project or dune-workspace found")))
         (dir (spacemacs//ocaml-dune-relative-name default-directory root)))
    (apply #'spacemacs//ocaml-dune-run 'runtest "build"
           (append (when force '("--force"))
                   (list "--" (concat "@" (file-name-as-directory dir) "runtest"))))))

(defun spacemacs/utop-eval-phrase-and-go ()
  "Send phrase to REPL and evaluate it and switch to the REPL in
`insert state'"
  (interactive)
  (utop-eval-phrase)
  (utop)
  (evil-insert-state))

(defun spacemacs/utop-eval-buffer-and-go ()
  "Send buffer to REPL and evaluate it and switch to the REPL in
`insert state'"
  (interactive)
  (utop-eval-buffer)
  (utop)
  (evil-insert-state))

(defun spacemacs/utop-eval-region-and-go (start end)
  "Send region to REPL and evaluate it and switch to the REPL in
`insert state'"
  (interactive "r")
  (utop-eval-region start end)
  (utop)
  (evil-insert-state))
