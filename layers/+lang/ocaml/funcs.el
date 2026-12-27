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

(defun spacemacs//ocaml-opam-current-switch ()
  "Return opam's active switch in this directory, or nil if unavailable."
  (spacemacs//ocaml-opam-query "switch" "show" "--readonly"))

(defvar-local spacemacs--ocaml-implicit-switch nil
  "Last successful implicit opam switch lookup and its configuration key.")

(defun spacemacs//ocaml-opam-stamp (file)
  "Identify a regular opam configuration FILE across edits and replacements."
  (when-let* ((attrs (file-attributes file))
              ((not (file-attribute-type attrs))))
    (list (file-attribute-file-identifier attrs)
          (file-attribute-modification-time attrs)
          (file-attribute-status-change-time attrs)
          (file-attribute-size attrs))))

(defun spacemacs//ocaml-implicit-switch ()
  "Ask opam for the switch when its global or project selection changes."
  (when-let* (((not (file-remote-p default-directory)))
              ((file-directory-p default-directory))
              (opam (executable-find "opam")))
    ;; An external switch change rewrites the root configuration. A local
    ;; switch or link can appear or disappear without changing that file.
    (let* ((config (expand-file-name "config" (or (getenv "OPAMROOT") "~/.opam")))
           (stamp (and (not (file-remote-p config)) (spacemacs//ocaml-opam-stamp config)))
           (path "_opam/.opam-switch/switch-config")
           (project (and stamp (locate-dominating-file default-directory path)))
           (local (and project (spacemacs//ocaml-opam-stamp (expand-file-name path project))))
           (key (and stamp (or (not project) local)
                     (list opam config stamp default-directory project local))))
      (if (and key (equal key (car spacemacs--ocaml-implicit-switch)))
          (cdr spacemacs--ocaml-implicit-switch)
        (let ((switch (spacemacs//ocaml-opam-current-switch)))
          (setq spacemacs--ocaml-implicit-switch (and key switch (cons key switch)))
          switch)))))

(defun spacemacs//ocaml-switch-id ()
  "Identify the opam environment when an OCaml command is requested."
  (let ((switch (getenv "OPAMSWITCH")))
    (list (getenv "OPAMROOT")
          (if (and switch (not (string-empty-p switch))) switch
            (spacemacs//ocaml-implicit-switch))
          (getenv "OPAM_SWITCH_PREFIX"))))

(defun spacemacs//ocaml-same-directory-p (a b)
  "Return non-nil when directories A and B identify the same session root."
  ;; `file-equal-p' compares two snapshots of all file attributes. A
  ;; process starting up can change a directory's timestamps between
  ;; those reads. Use it only for aliases with different true names.
  (or (equal a b)
      (equal (file-truename (file-name-as-directory a))
             (file-truename (file-name-as-directory b)))
      (file-equal-p a b)))

(defun spacemacs//ocaml-tool (program)
  "Return the command for PROGRAM in the current opam switch or on PATH."
  (let ((bin (spacemacs//ocaml-opam-path "bin"))
        (remote (file-remote-p default-directory)))
    (cond
     ((and bin (let ((exec-path (list (concat remote bin)))) (executable-find program)))
      (concat "opam exec -- " program))
     ((executable-find program t) program)
     (t (user-error "Cannot find %s in the current opam switch or on PATH" program)))))

;;; Package files and dependencies

(defun spacemacs//ocaml-opam-files (directory)
  "Return the opam package descriptions in DIRECTORY."
  (seq-filter #'file-regular-p
              (directory-files directory t "\\(?:\\`\\|\\.\\)opam\\'")))

(defun spacemacs//ocaml-package-root ()
  "Find the nearest package, stopping at a Dune project boundary."
  (or (locate-dominating-file
       default-directory
       (lambda (dir)
         (or (file-exists-p (expand-file-name "dune-project" dir))
             (file-exists-p (expand-file-name "dune-workspace" dir))
             (spacemacs//ocaml-opam-files dir))))
      (user-error "No Dune project or opam package here")))

(defun spacemacs/ocaml-find-package-file ()
  "Visit the Dune project or an opam manifest, prompting if necessary."
  (interactive)
  (let* ((default-directory (spacemacs//ocaml-package-root))
         (files (append (seq-filter #'file-regular-p '("dune-project" "dune-workspace"))
                        (mapcar #'file-name-nondirectory
                                (spacemacs//ocaml-opam-files default-directory))))
         (file (if (cdr files) (completing-read "Package file: " files nil t nil nil (car files))
                 (car files))))
    (unless file (user-error "No project or package files here"))
    (find-file file)))

(defun spacemacs//ocaml-opam-confirm-switch ()
  "Confirm and return the switch where dependencies would be installed."
  (let ((switch (or (spacemacs//ocaml-opam-current-switch)
                    (user-error "No active opam switch"))))
    (unless (yes-or-no-p
             (format "Install build and test dependencies from %s in switch %s? "
                     default-directory switch))
      (user-error "Installation cancelled"))
    switch))

(defun spacemacs//ocaml-opam-send-input (process input)
  "Send INPUT to the opam PROCESS, respecting single-key prompts."
  ;; On Unix, opam reads a terminal confirmation a character at a time.
  ;; Giving it both the answer and comint's newline can lose the answer.
  (if (and (not (memq system-type '(windows-nt cygwin)))
           (process-tty-name process)
           (member (downcase input) '("y" "n" "yes" "no"))
           (save-excursion
             (goto-char comint-last-input-start)
             ;; The beginning of the comint input field is after the prompt.
             (looking-back "\\[[Yy]/[Nn]\\] *" (pos-bol))))
      (process-send-string process (substring (downcase input) 0 1))
    (comint-simple-send process input)))

(defun spacemacs//ocaml-opam-run (action)
  "Run opam ACTION in this buffer's environment."
  (when (file-remote-p default-directory)
    (user-error "Use a local buffer to manage opam packages"))
  (unless (executable-find "opam") (user-error "Cannot find opam on PATH"))
  (let* (compile-command
         (default-directory (if (eq action 'list) default-directory
                              (spacemacs//ocaml-package-root)))
         (compilation-buffer-name-function
          (lambda (_mode)
            (format "*opam %s: %s*" action (abbreviate-file-name default-directory)))))
    (unless (or (eq action 'list) (spacemacs//ocaml-opam-files default-directory))
      (user-error "Generate or add an .opam file in %s first" default-directory))
    (pcase action
      ('list (compile "opam list --installed --readonly"))
      ('lint (compile "opam lint --readonly ."))
      ((or 'plan 'install)
       ;; opam declines confirmations when stdin isn't a terminal.
       (let* ((process-connection-type t)
              (install (eq action 'install))
              (options (if install
                           (concat "--confirm-level=ask --switch="
                                   (shell-quote-argument (spacemacs//ocaml-opam-confirm-switch)))
                         "--show-actions"))
              (buffer (compile (concat "opam install . --deps-only --with-test " options)
                               install)))
         (when install
           (with-current-buffer buffer
             (setq-local comint-input-sender #'spacemacs//ocaml-opam-send-input)))
         buffer)))))

(defun spacemacs/ocaml-opam-list ()
  "List packages installed in the current switch."
  (interactive)
  (spacemacs//ocaml-opam-run 'list))

(defun spacemacs/ocaml-opam-lint ()
  "Check the current project's opam package descriptions."
  (interactive)
  (spacemacs//ocaml-opam-run 'lint))

(defun spacemacs/ocaml-opam-plan ()
  "Show which build and test dependencies opam would install."
  (interactive)
  (spacemacs//ocaml-opam-run 'plan))

(defun spacemacs/ocaml-opam-install-deps ()
  "Ask before installing build and test dependencies in the selected switch."
  (interactive)
  (spacemacs//ocaml-opam-run 'install))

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
         (add-to-list 'spacemacs-jump-handlers #'spacemacs/merlin-locate)
         ;; Merlin reads a lexer as plain OCaml and finds false errors. Its
         ;; check on save ignores the extensions in this variable, so turn
         ;; it off here unless the user asked for it.
         (when (and (equal "mll" (file-name-extension (buffer-file-name (buffer-base-buffer))))
                    (listp merlin-error-after-save)
                    (not (member "mll" merlin-error-after-save)))
           (setq-local merlin-error-after-save nil)))))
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
             (bound-and-true-p syntax-checking-enable-by-default)
             ;; Merlin helps inside the actions of a lexer, but reads the
             ;; whole file as OCaml and reports syntax errors in any lexer.
             (not (equal "mll" (file-name-extension (or buffer-file-name "")))))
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

(defun spacemacs//ocaml-treesit-root ()
  "Get a syntax tree on demand for a complete OCaml implementation or interface."
  (when-let* (ocaml-enable-tree-sitter
              buffer-file-name
              ((not (buffer-narrowed-p)))
              (language (pcase (file-name-extension buffer-file-name)
                          ("ml" 'ocaml) ("mli" 'ocaml-interface)))
              ((require 'treesit nil t))
              ((treesit-ready-p language t)))
    (treesit-parser-root-node (treesit-parser-create language))))

(defun spacemacs//ocaml-treesit-skip-comments (node &optional backward)
  "Return NODE or its nearest non-comment sibling, going BACKWARD if set."
  (while (and node (member (treesit-node-type node) '("comment" "shebang")))
    (setq node (if backward (treesit-node-prev-sibling node t)
                 (treesit-node-next-sibling node t))))
  node)

(defun spacemacs//ocaml-treesit-phrase (root)
  "Find the entire top-level phrase at point in ROOT and the next start.
Never send just the inner binding of a module or part of a recursive group."
  (let ((node (spacemacs//ocaml-treesit-skip-comments
               (treesit-node-first-child-for-pos root (max (point-min) (1- (point))) t))))
    (unless node (user-error "No OCaml phrase at point"))
    (let ((next (spacemacs//ocaml-treesit-skip-comments (treesit-node-next-sibling node t))))
      ;; A trailing '=' can be a separate error node, leaving what looks
      ;; like a complete shorthand binding immediately before it.
      (when (or (treesit-node-check node 'has-error)
                (and next (equal "ERROR" (treesit-node-type next))
                     (eq (char-after (treesit-node-start next)) ?=)))
        (user-error "Incomplete OCaml phrase. Fix it or select a region"))
      (list (treesit-node-start node) (treesit-node-end node)
            (if next (treesit-node-start next) (point-max))))))

(defun spacemacs/ocaml-mark-phrase ()
  "Select the OCaml phrase at point, for example before a region send."
  (interactive)
  (let* ((root (spacemacs//ocaml-treesit-root))
         (phrase (if root (spacemacs//ocaml-treesit-phrase root)
                   (save-excursion (tuareg-discover-phrase)))))
    (unless (and phrase (< (car phrase) (cadr phrase)))
      (user-error "No OCaml phrase at point"))
    (goto-char (car phrase))
    (push-mark (cadr phrase) t t)
    (spacemacs//ocaml-visual-region)))

(defun spacemacs//ocaml-move-phrase (backward)
  "Move to the next phrase start, or BACKWARD to the preceding start."
  (if-let* ((root (spacemacs//ocaml-treesit-root)))
      (let ((node (treesit-node-first-child-for-pos root (point) t)))
        (cond
         (backward
          (cond ((not node) (setq node (treesit-node-child root -1 t)))
                ((>= (treesit-node-start node) (point))
                 (setq node (treesit-node-prev-sibling node t)))))
         ((and node (<= (treesit-node-start node) (point)))
          (setq node (treesit-node-next-sibling node t))))
        (setq node (spacemacs//ocaml-treesit-skip-comments node backward))
        (unless node (user-error "No more OCaml phrases"))
        (goto-char (treesit-node-start node)))
    (tuareg-beginning-of-defun (if backward 1 -1))))

(defun spacemacs/ocaml-previous-phrase ()
  "Move to the preceding OCaml definition start."
  (interactive)
  (spacemacs//ocaml-move-phrase t))

(defun spacemacs/ocaml-next-phrase ()
  "Move to the next OCaml definition start."
  (interactive)
  (spacemacs//ocaml-move-phrase nil))

;;; Merlin refactoring and type hints

(defun spacemacs/ocaml-iedit-occurrences ()
  "Edit all occurrences of the identifier at point until ESC is pressed."
  (interactive)
  ;; For commands, Evil puts point after the selection, on the next token.
  (when (eq (bound-and-true-p evil-state) 'visual)
    (evil-exit-visual-state))
  (merlin-iedit-occurrences)
  ;; Without its own Evil state, iedit stays active after ESC and later
  ;; edits of one occurrence still change all of them.
  (when (and (bound-and-true-p iedit-mode)
             (not (memq (bound-and-true-p evil-state) '(nil emacs)))
             (fboundp 'evil-iedit-state))
    (evil-iedit-state)))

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

;;; Dune workspaces and target discovery

(defun spacemacs//ocaml-dune-root (&optional project)
  "Return the Dune workspace root, if any.
With PROJECT, stop at the nearest project or workspace boundary."
  (cond
   (project
    ;; `dune utop .' does not include libraries in nested Dune projects.
    (locate-dominating-file
     default-directory
     (lambda (dir)
       (or (file-exists-p (expand-file-name "dune-project" dir))
           (file-exists-p (expand-file-name "dune-workspace" dir))))))
   ((and (require 'dune nil t) (fboundp 'dune-root)) (dune-root))
   (t
    (or (locate-dominating-file default-directory "dune-workspace")
        (locate-dominating-file default-directory "dune-project")))))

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

(defun spacemacs//ocaml-dune-run-key ()
  "Identify the workspace and switch for a repeatable Dune command."
  (cons (file-truename (or (spacemacs//ocaml-dune-root)
                           (user-error "No dune-project or dune-workspace found")))
        (spacemacs//ocaml-switch-id)))

(defun spacemacs//ocaml-dune-query (&rest args)
  "Run Dune with literal ARGS from the workspace and return raw stdout on success."
  (let* ((default-directory (or (spacemacs//ocaml-dune-root)
                                (user-error "No dune-project or dune-workspace found")))
         (command (concat (spacemacs//ocaml-dune-command) " "
                          (mapconcat #'shell-quote-argument args " ")))
         (coding-system-for-read 'no-conversion)
         status
         (output (with-output-to-string
                   ;; Keep the source buffer's switch and the exact byte counts
                   ;; in Dune's canonical S-expressions.
                   (with-current-buffer standard-output (set-buffer-multibyte nil))
                   ;; Dune writes the plain target listing to stderr. Keep
                   ;; stderr out of its machine-readable metadata.
                   (setq status
                         (process-file shell-file-name nil
                                       (if (equal (seq-take args 2) '("describe" "targets"))
                                           standard-output (list standard-output nil))
                                       nil shell-command-switch command)))))
    (and (eq status 0) output)))

(defun spacemacs//ocaml-dune-csexp (bytes)
  "Decode one canonical S-expression from BYTES, or nil if malformed.
Dune encodes atoms as a decimal byte length, a colon and UTF-8 text."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert bytes)
    (goto-char (point-min))
    (let (stack items)
      (catch 'invalid
        (while (not (eobp))
          (cond
           ((eq (char-after) ?\()
            (push items stack)
            (setq items nil)
            (forward-char))
           ((and stack (eq (char-after) ?\)))
            (setq items (cons (nreverse items) (pop stack)))
            (forward-char))
           ((looking-at "\\([0-9]+\\):")
            (let* ((start (match-end 0))
                   (end (+ start (string-to-number (match-string 1)))))
              (when (> end (point-max)) (throw 'invalid nil))
              (push (decode-coding-string (buffer-substring start end) 'utf-8-unix) items)
              (goto-char end)))
           (t (throw 'invalid nil))))
        (when (and (null stack) (length= items 1) (listp (car items)))
          (car items))))))

(defun spacemacs//ocaml-dune-describe (kind)
  "Return Dune's description of KIND as nested lists of strings, if available."
  (when-let* ((output (apply #'spacemacs//ocaml-dune-query "describe" kind "--format=csexp"
                             (when (equal kind "workspace") '("--lang=0.1")))))
    (spacemacs//ocaml-dune-csexp output)))

(defun spacemacs//ocaml-dune-executables (&optional extension workspace)
  "List executable names in Dune's WORKSPACE description with EXTENSION.
The default extension is exe.  Dune reports names, not enabled link modes."
  (let* ((entries (or workspace (spacemacs//ocaml-dune-describe "workspace")))
         (context (cadr (assoc "build_context" entries)))
         targets)
    (dolist (entry entries)
      ;; All executables in a stanza share its .NAME.eobjs/byte directory.
      (when-let* (((equal (car entry) "executables"))
                  (fields (cadr entry))
                  (dir (car (cadr (assoc "include_dirs" fields))))
                  (context)
                  ((string-prefix-p (concat context "/") dir))
                  ((string-match "/\\.[^/]+\\.eobjs/[^/]+\\'" dir)))
        (let ((path (substring dir (length context) (match-beginning 0))))
          (dolist (name (cadr (assoc "names" fields)))
            (push (concat "." path "/" name "." (or extension "exe")) targets)))))
    (sort targets #'string<)))

(defun spacemacs//ocaml-dune-targets (&optional debug)
  "Suggest runnable workspace targets, or only bytecode targets for DEBUG."
  (let* ((names (spacemacs//ocaml-dune-executables (if debug "bc" "exe")))
         (dirs (delete-dups (mapcar #'file-name-directory names)))
         ;; Workspace descriptions omit link modes. Ask for all directories
         ;; together. Dune emits one paragraph per directory, in input order.
         (bytes (and dirs (apply #'spacemacs//ocaml-dune-query
                                 "describe" "targets" "--" dirs)))
         ;; Allow LF and CRLF in this plain-text response. Keep the
         ;; canonical S-expressions from other queries byte-exact.
         (groups (and bytes (split-string (decode-coding-string bytes 'utf-8)
                                          "\n\n+" t))))
    (if (/= (length groups) (length dirs))
        names
      (let* ((files (mapcar (lambda (group) (split-string group "\n" t)) groups))
             (targets (cl-pairlis dirs files)))
        (cl-loop for name in names
                 for dir = (file-name-directory name)
                 for available = (cdr (assoc dir targets))
                 for base = (file-name-base name)
                 for target = (seq-find (lambda (file) (member file available))
                                        (if debug (list (concat base ".bc"))
                                          (list (concat base ".exe")
                                                (concat base ".bc.exe")
                                                (concat base ".bc"))))
                 when target collect (concat dir target))))))

;;; Compilation, execution and documentation

(defvar-local spacemacs--ocaml-dune-callback nil
  "Function to run once if this Dune compilation succeeds.")

(defun spacemacs//ocaml-dune-finished (buffer status)
  "Finish the current Dune command in BUFFER according to STATUS."
  (with-current-buffer buffer
    (remove-hook 'compilation-finish-functions #'spacemacs//ocaml-dune-finished t)
    (let ((callback spacemacs--ocaml-dune-callback))
      (setq spacemacs--ocaml-dune-callback nil)
      (when (and callback (equal status "finished\n")) (funcall callback)))))

(defun spacemacs//ocaml-dune-after-success (buffer callback)
  "Run CALLBACK with no arguments if compilation in BUFFER succeeds."
  (with-current-buffer buffer
    (setq spacemacs--ocaml-dune-callback callback)
    (add-hook 'compilation-finish-functions #'spacemacs//ocaml-dune-finished nil t))
  buffer)

(defvar compilation-filter-start)
(defvar ansi-color-context-region)

(defvar-local spacemacs--ocaml-dune-last-line nil
  "Marker at the start of the last line of output so far.")

(defun spacemacs//ocaml-dune-color-filter ()
  "Translate the color codes of Dune in new output.
Dune shows its progress in the last line and then replaces it.  This moves the
new text before `compilation-filter-start', so start at the line instead."
  (require 'ansi-color)
  (let* ((compilation-filter-start
          (or spacemacs--ocaml-dune-last-line compilation-filter-start))
         (stopped (cadr ansi-color-context-region)))
    (when (and stopped (marker-position stopped))
      (set-marker stopped compilation-filter-start))
    (ansi-color-compilation-filter)
    (setq spacemacs--ocaml-dune-last-line
          (copy-marker (save-excursion (goto-char (point-max)) (pos-bol))))))

(defun spacemacs//ocaml-dune-compilation-mode ()
  "Set up a Dune compilation buffer, including on `recompile'."
  (compilation-mode)
  ;; Dune colors its output, and the codes would hide the error locations.
  (add-hook 'compilation-filter-hook #'spacemacs//ocaml-dune-color-filter nil t)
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

(defvar spacemacs--ocaml-dune-last-execs (make-hash-table :test #'equal)
  "Last argument list passed to Dune exec in each workspace and switch.")

(defun spacemacs//ocaml-dune-run-executable (args)
  "Run the executable and arguments in ARGS and remember them for a rerun."
  (when (member (car args) '(nil ""))
    (user-error "Specify an executable, e.g. ./bin/main.exe"))
  (let ((key (spacemacs//ocaml-dune-run-key)))
    (prog1 (apply #'spacemacs//ocaml-dune-run 'exec "exec" "--" args)
      (puthash key args spacemacs--ocaml-dune-last-execs))))

(defun spacemacs/ocaml-dune-exec (command)
  "Run COMMAND, a program and its arguments, with Dune."
  (interactive (list (read-string "Dune executable and arguments: ")))
  (spacemacs//ocaml-dune-run-executable (split-string-and-unquote command)))

(defun spacemacs/ocaml-dune-exec-target (target arguments)
  "Choose a workspace executable TARGET and run it with ARGUMENTS."
  (interactive
   (let ((targets (spacemacs//ocaml-dune-targets)))
     (unless targets
       (user-error "No executables from dune describe workspace.  Enter one with SPC m c x"))
     (list (completing-read "Dune executable: " targets nil t nil nil (car targets))
           (read-string "Arguments: "))))
  (spacemacs//ocaml-dune-run-executable
   (cons target (split-string-and-unquote arguments))))

(defun spacemacs/ocaml-dune-rerun ()
  "Repeat the last Dune executable and arguments in this workspace and switch."
  (interactive)
  (let ((args (gethash (spacemacs//ocaml-dune-run-key) spacemacs--ocaml-dune-last-execs)))
    (unless args (user-error "No previous Dune run for this workspace and switch"))
    (apply #'spacemacs//ocaml-dune-run 'exec "exec" "--" args)))

(defun spacemacs/ocaml-dune-new (directory &optional library)
  "Create a new Dune project in DIRECTORY and visit its dune-project.
With prefix argument LIBRARY, omit the executable."
  (interactive (list (read-directory-name "New Dune project directory: ") current-prefix-arg))
  (let* ((dir (directory-file-name (expand-file-name directory)))
         (name (file-name-nondirectory dir))
         (default-directory (file-name-directory dir)))
    (when (file-remote-p dir) (user-error "Choose a local project directory"))
    (when (or (file-exists-p dir) (file-symlink-p dir))
      (user-error "Choose a new directory.  %s already exists" dir))
    (unless (string-match-p "\\`[A-Za-z][A-Za-z0-9_-]*\\'" name)
      (user-error "Start the project name with a letter and use letters, digits, - or _"))
    (let ((command (concat (spacemacs//ocaml-dune-command) " init project "
                           (when library "--kind=library ")
                           (shell-quote-argument name) " .")))
      ;; Reserve the destination before letting Dune generate any files.
      (make-directory dir)
      (let* ((default-directory (file-name-as-directory dir))
             status
             (log (with-output-to-string
                    (setq status (process-file shell-file-name nil standard-output
                                               nil shell-command-switch command)))))
        (unless (and (eq status 0) (file-regular-p "dune-project"))
          (user-error "Dune could not initialize %s.  %s" dir (string-trim log)))
        (find-file (expand-file-name "dune-project"))))))

(defun spacemacs//ocaml-dune-browse-doc ()
  "Visit the generated odoc index in this compilation's workspace."
  (let ((index (expand-file-name "default/_doc/_html/index.html"
                                 (or (getenv "DUNE_BUILD_DIR") "_build"))))
    (if (file-regular-p index)
        (browse-url-of-file index)
      (message "No odoc index at %s.  Check the project's public packages" index))))

(defun spacemacs/ocaml-dune-doc ()
  "Build the workspace documentation and open its index after success."
  (interactive)
  (spacemacs//ocaml-dune-after-success
   (spacemacs//ocaml-dune-run 'doc "build" "@doc")
   #'spacemacs//ocaml-dune-browse-doc))

;;; Test selection and reruns

(defvar spacemacs--ocaml-dune-last-tests (make-hash-table :test #'equal)
  "Last Dune test scope or Alcotest arguments in each workspace and switch.")

(defun spacemacs//ocaml-dune-run-tests (target &optional force)
  "Run TARGET, a path, `all', `last', (directory DIR) or Alcotest arguments.
With FORCE, ask Dune to rerun even unchanged tests."
  (let ((key (spacemacs//ocaml-dune-run-key))
        (options (when force '("--force"))))
    (when (eq target 'last)
      (setq target (or (gethash key spacemacs--ocaml-dune-last-tests)
                       (user-error "No previous test run in this workspace and switch"))))
    (prog1 (pcase target
             ('all (apply #'spacemacs//ocaml-dune-run 'runtest "runtest" options))
             ;; A test binary with the same name takes precedence even
             ;; with a trailing slash. Request the recursive alias directly.
             (`(directory ,dir)
              (apply #'spacemacs//ocaml-dune-run 'runtest "build"
                     (append options (list "--" (concat "@" dir "runtest")))))
             ((pred stringp)
              (apply #'spacemacs//ocaml-dune-run 'runtest "runtest"
                     (append options (list "--" target))))
             (_ (apply #'spacemacs//ocaml-dune-run 'alcotest "exec" "--" target)))
      (puthash key target spacemacs--ocaml-dune-last-tests))))

(defun spacemacs/ocaml-dune-test (&optional force)
  "Run all tests in the Dune workspace, bypassing the cache with prefix FORCE."
  (interactive "P")
  (spacemacs//ocaml-dune-run-tests 'all force))

(defun spacemacs/ocaml-dune-test-directory (&optional force)
  "Run tests under the current directory, bypassing the cache with prefix FORCE."
  (interactive "P")
  (spacemacs//ocaml-dune-run-tests
   (list 'directory (file-name-as-directory
                     (spacemacs//ocaml-dune-relative-name
                      default-directory (spacemacs//ocaml-dune-root))))
   force))

(defun spacemacs//ocaml-dune-check-test-version ()
  "Reject Dune versions without OCaml test targets."
  (let ((version (spacemacs//ocaml-dune-query "--version")))
    (when (and version (string-match "\\`[0-9]+\\.[0-9]+" version)
               (version< (match-string 0 version) "3.22"))
      (user-error "Test files need Dune 3.22+. Use SPC m t d or SPC m t a"))))

(defun spacemacs//ocaml-dune-read-test (prompt)
  "Read an enabled Dune test target using PROMPT."
  (spacemacs//ocaml-dune-check-test-version)
  (let (targets)
    (dolist (test (spacemacs//ocaml-dune-describe "tests"))
      (when-let* (((listp test))
                  ((equal (cadr (assoc "enabled" test)) "true"))
                  (dir (cadr (assoc "source_dir" test)))
                  (name (cadr (assoc "name" test)))
                  ((and (stringp dir) (stringp name) (not (string-empty-p name)))))
        (push (if (equal dir ".") name (file-name-concat dir name)) targets)))
    (unless targets
      (user-error "No enabled tests found. Check 'dune describe tests' or use SPC m t a"))
    (setq targets (sort targets #'string<))
    (let ((target (completing-read prompt targets nil t)))
      (unless (member target targets) (user-error "Select a Dune test"))
      target)))

(defun spacemacs/ocaml-dune-test-select ()
  "Choose an enabled Dune test executable anywhere in the workspace."
  (interactive)
  (spacemacs//ocaml-dune-run-tests (spacemacs//ocaml-dune-read-test "Dune test: ") t))

(defun spacemacs/ocaml-dune-alcotest (target &optional group cases)
  "Run Alcotest TARGET for the GROUP regexp and optional CASES.
With a prefix argument, or when GROUP is nil, list available cases.
This executes the binary directly with Dune, bypassing custom test actions."
  (interactive
   (let ((target (spacemacs//ocaml-dune-read-test "Alcotest executable: ")))
     (if current-prefix-arg (list target)
       (list target (read-string "Alcotest group regexp: ")
             (read-string "Case numbers (e.g. 0,2-4 or blank for all): ")))))
  (let ((exe (concat "./" target ".exe")))
    (cond
     ((null group)
      (spacemacs//ocaml-dune-run 'alcotest "exec" "--" exe "list" "--color=never"))
     ((string-blank-p group) (user-error "Enter a group regexp, e.g. ^math$"))
     (t
      ;; Keep both Dune and Alcotest from parsing user input as options.
      (spacemacs//ocaml-dune-run-tests
       (append (list exe "test" "--color=never" "--" group)
               (when (and cases (not (string-blank-p cases)))
                 (list (string-trim cases)))))))))

(defun spacemacs/ocaml-dune-test-current ()
  "Run the Dune tests for the current OCaml file or prompt in Dune files."
  (interactive)
  (if (derived-mode-p 'dune-mode)
      (spacemacs/ocaml-dune-test-select)
    (unless (and buffer-file-name
                 (member (file-name-extension buffer-file-name) '("ml" "mli")))
      (user-error "Visit an OCaml test file or choose a test with SPC m t s"))
    (spacemacs//ocaml-dune-check-test-version)
    ;; Let Dune resolve the source path.  Inline tests need not have a
    ;; corresponding entry in `dune describe tests'.
    (spacemacs//ocaml-dune-run-tests
     (spacemacs//ocaml-dune-relative-name buffer-file-name (spacemacs//ocaml-dune-root)) t)))

(defun spacemacs/ocaml-dune-test-last ()
  "Repeat the last test run for this workspace and switch, even if unchanged."
  (interactive)
  (spacemacs//ocaml-dune-run-tests 'last t))

(defun spacemacs/ocaml-dune-test-watch ()
  "Re-run Dune tests when files in the workspace change."
  (interactive)
  (spacemacs//ocaml-dune-run 'watch "runtest" "--watch"))

;;; Review and promotion of expected output

(defun spacemacs//ocaml-dune-promotion-state (&optional expected)
  "Check the current file and return its promotion state, requiring EXPECTED if set."
  (unless (and buffer-file-name (not buffer-read-only) (file-regular-p buffer-file-name)
               (file-writable-p buffer-file-name) (not (file-symlink-p buffer-file-name)))
    (user-error "Visit a writable source file to promote it"))
  (when (or (buffer-modified-p) (not (verify-visited-file-modtime (current-buffer))))
    (user-error "Save or revert the file before promoting it"))
  (let* ((key (spacemacs//ocaml-dune-run-key))
         (file (file-truename buffer-file-name))
         (state (list (spacemacs//ocaml-dune-relative-name file (car key)) key
                      (buffer-chars-modified-tick) (visited-file-modtime)
                      (getenv "DUNE_BUILD_DIR"))))
    (unless (file-in-directory-p file (car key))
      (user-error "File is outside the Dune workspace"))
    (when (and expected (not (equal state expected)))
      (user-error "File, workspace or switch changed. Run the tests again"))
    state))

(defun spacemacs/ocaml-dune-promote (&optional expected)
  "Review and promote only the current file if it still matches EXPECTED."
  (interactive)
  (require 'ansi-color)
  (let* ((state (spacemacs//ocaml-dune-promotion-state expected))
         (file (car state))
         (diff (spacemacs//ocaml-dune-query "promotion" "diff" "--" file)))
    (unless diff (user-error "Could not run Dune promotion diff for %s" file))
    (when (string-blank-p diff) (user-error "No pending Dune correction for %s" file))
    (when (save-window-excursion
            (with-temp-buffer
              (rename-buffer "*Dune promotion*" t)
              (insert (ansi-color-filter-apply (decode-coding-string diff 'utf-8-unix)))
              (diff-mode)
              (and (temp-buffer-window-show (current-buffer))
                   (yes-or-no-p (format "Promote these changes to %s? " file)))))
      (spacemacs//ocaml-dune-promotion-state state)
      (unless (equal diff (spacemacs//ocaml-dune-query "promotion" "diff" "--" file))
        (user-error "The Dune correction changed. Review it again"))
      (unless (spacemacs//ocaml-dune-query "promote" "--" file)
        (user-error "Dune could not promote %s" file))
      (when (and (not (buffer-modified-p)) (not (verify-visited-file-modtime (current-buffer))))
        (revert-buffer t t t)))))

(defvar-local spacemacs--ocaml-dune-promotion nil
  "Test process, source buffer and file state for a pending promotion review.")

(defun spacemacs//ocaml-dune-promotion-finished (buffer _status)
  "Review a failed diff for the requested file after the tests in BUFFER finish."
  (with-current-buffer buffer
    (remove-hook 'compilation-finish-functions #'spacemacs//ocaml-dune-promotion-finished t)
    (pcase-let ((`(,process ,source ,state) spacemacs--ocaml-dune-promotion))
      (setq spacemacs--ocaml-dune-promotion nil)
      ;; A diff exits with code 1. Early failures (e.g. a locked workspace)
      ;; can leave stale promotions behind, so require a matching diagnostic.
      (when (and (eq (process-status process) 'exit) (= (process-exit-status process) 1)
                 (buffer-live-p source)
                 (save-excursion
                   (goto-char (point-min))
                   (let ((case-fold-search nil))
                     (search-forward (format "File \"%s\"," (car state)) nil t))))
        (with-current-buffer source
          (condition-case err
              (spacemacs/ocaml-dune-promote state)
            (error (message "Dune promotion: %s" (error-message-string err)))))))))

(defun spacemacs/ocaml-dune-runtest-and-promote ()
  "Run this directory's tests and review any correction for the current file."
  (interactive)
  (let* ((source (current-buffer))
         (state (spacemacs//ocaml-dune-promotion-state))
         (alias (concat "@@" (file-name-directory (car state)) "runtest"))
         (buffer (spacemacs//ocaml-dune-run 'promotion "build" "--force" "--" alias)))
    (with-current-buffer buffer
      (when-let* ((process (get-buffer-process buffer)))
        (setq spacemacs--ocaml-dune-promotion (list process source state))
        (add-hook 'compilation-finish-functions #'spacemacs//ocaml-dune-promotion-finished nil t)))
    buffer))

;;; Benchmarks and coverage

(defun spacemacs/ocaml-dune-bench ()
  "Run the workspace's user-defined @bench alias, even on repeated runs."
  (interactive)
  (spacemacs//ocaml-dune-run 'bench "build" "--force" "@bench"))

(defvar-local spacemacs--ocaml-coverage-report nil
  "The opam switch and HTML index, or nil until a coverage run succeeds.")

(defun spacemacs//ocaml-coverage-name (&optional _mode)
  "Name the current workspace's coverage buffer."
  (format "*dune coverage: %s*" (abbreviate-file-name (file-truename default-directory))))

(defun spacemacs//ocaml-coverage-finished (report buffer status)
  "Offer REPORT in BUFFER only after the tests and both report commands succeed."
  (when (string-prefix-p "finished" status)
    (with-current-buffer buffer (setq spacemacs--ocaml-coverage-report report))))

(defun spacemacs//ocaml-coverage-clean (cleanup)
  "Run this compilation's CLEANUP now instead of at Emacs exit."
  (remove-hook 'kill-emacs-hook cleanup)
  (funcall cleanup))

(defun spacemacs//ocaml-coverage-discard (directory)
  "Discard DIRECTORY if it still exists when the buffer or Emacs exits."
  (when (and (file-directory-p directory) (not (file-symlink-p directory)))
    (delete-directory directory t)))

(defun spacemacs//ocaml-coverage-setup ()
  "Collect one test run in a fresh directory, including on `recompile'."
  ;; Called inside compilation-start's private process-environment.
  ;; Bisect appends a random filename to this prefix.
  (let* ((dir (make-temp-file "ocaml-coverage-" t))
         (report (cons (spacemacs//ocaml-switch-id) (expand-file-name "html/index.html" dir)))
         (cleanup (apply-partially #'spacemacs//ocaml-coverage-discard dir)))
    (setenv "BISECT_FILE" (file-name-as-directory dir))
    (add-hook 'compilation-finish-functions
              (apply-partially #'spacemacs//ocaml-coverage-finished report) nil t)
    ;; Only remove the directory made above. Never clean the workspace.
    (add-hook 'kill-emacs-hook cleanup)
    (dolist (hook '(change-major-mode-hook kill-buffer-hook))
      (add-hook hook (apply-partially #'spacemacs//ocaml-coverage-clean cleanup) nil t))))

(defun spacemacs//ocaml-coverage-mode ()
  "Prepare a compilation buffer for a Bisect coverage run."
  (spacemacs//ocaml-dune-compilation-mode)
  (add-function :after (local 'compilation-process-setup-function)
                #'spacemacs//ocaml-coverage-setup))

(defun spacemacs/ocaml-dune-coverage ()
  "Run instrumented Dune tests, show coverage per file and build an HTML report."
  (interactive)
  (require 'compile)
  (when (file-remote-p default-directory)
    (user-error "Coverage requires a local workspace"))
  (let* ((default-directory (or (spacemacs//ocaml-dune-root)
                                (user-error "No dune-project or dune-workspace found")))
         (report (spacemacs//ocaml-tool "bisect-ppx-report"))
         (dir (if (and (fboundp 'w32-shell-dos-semantics) (w32-shell-dos-semantics))
                  "%BISECT_FILE%" "$BISECT_FILE"))
         (command (format (concat "%s runtest --force --instrument-with bisect_ppx"
                                  " && %s summary --per-file --coverage-path \"%s\""
                                  " && %s html --coverage-path \"%s\" -o \"%s/html\"")
                          (spacemacs//ocaml-dune-command) report dir report dir dir)))
    (save-some-buffers (not compilation-ask-about-save) compilation-save-buffers-predicate)
    (compilation-start command #'spacemacs//ocaml-coverage-mode
                       #'spacemacs//ocaml-coverage-name)))

(defun spacemacs/ocaml-dune-coverage-open (&optional file)
  "Open this workspace's coverage report, optionally at the page for FILE.
With a prefix argument, show coverage for the current source file."
  (interactive (list (when current-prefix-arg
                       (or buffer-file-name (user-error "No source file in this buffer")))))
  (let* ((default-directory (or (spacemacs//ocaml-dune-root)
                                (user-error "No dune-project or dune-workspace found")))
         (buffer (get-buffer (spacemacs//ocaml-coverage-name)))
         (report (and buffer (buffer-local-value 'spacemacs--ocaml-coverage-report buffer))))
    (unless (and report (equal (car report) (spacemacs//ocaml-switch-id))
                 (file-readable-p (cdr report)))
      (user-error "Run OCaml coverage with SPC m t c and wait for it to finish"))
    (let* ((directory (file-name-directory (cdr report)))
           (source (when file
                     (spacemacs//ocaml-dune-relative-name
                      (file-truename file) (file-truename default-directory))))
           (page (if source (expand-file-name (concat source ".html") directory)
                   (cdr report))))
      (unless (and (file-in-directory-p page directory) (file-readable-p page))
        (user-error "No coverage recorded for %s" file))
      (browse-url-of-file page))))

;;; Tuareg bytecode debugger

(defvar-local spacemacs--ocaml-debug-owner nil
  "Source workspace and switch that started this debugger.")

(defun spacemacs//ocaml-debug-owner ()
  "Identify the source workspace, if any, and its opam environment."
  (cons (when-let* ((root (spacemacs//ocaml-dune-root))) (file-truename root))
        (spacemacs//ocaml-switch-id)))

(defun spacemacs/ocaml-debug (file)
  "Start Tuareg's debugger for FILE in the source buffer's environment."
  (interactive "fRun ocamldebug on file: ")
  (require 'ocamldebug)
  ;; Tuareg names sessions after the basename alone and switches buffers
  ;; before launching.  Never silently attach to another main.bc.
  (let* ((target (expand-file-name file))
         (name (format "*ocamldebug-%s*" (file-name-nondirectory target)))
         (path (copy-sequence exec-path))
         (env (copy-sequence process-environment))
         (owner (spacemacs//ocaml-debug-owner)))
    (when (and (comint-check-proc name)
               (not (with-current-buffer name
                      (and (derived-mode-p 'ocamldebug-mode)
                           (spacemacs//ocaml-same-directory-p
                            default-directory (file-name-directory target))
                           (equal owner spacemacs--ocaml-debug-owner)))))
      (user-error "Close %s before debugging a different file or switch" name))
    (pop-to-buffer name)
    (let ((exec-path path)
          (process-environment env))
      (ocamldebug target))
    (setq-local exec-path path process-environment env
                spacemacs--ocaml-debug-owner owner)))

(defvar-local spacemacs--ocaml-debug-modules nil
  "Source files and their linked OCaml names for this Dune debugger.")

(defun spacemacs//ocaml-dune-debug-symbols (workspace target)
  "Collect bytecode include directories and source names for TARGET in WORKSPACE."
  (let ((context (assoc "build_context" workspace))
        (libs (make-hash-table :test #'equal))
        pending includes modules)
    (dolist (entry workspace)
      (pcase (car entry)
        ("library"
         (puthash (cadr (assoc "uid" (cadr entry))) (cadr entry) libs))
        ("executables"
         (when (member target (spacemacs//ocaml-dune-executables "bc" (list context entry)))
           (push (cadr entry) pending)))))
    ;; Only visit the executable's own dependencies. Another executable in
    ;; this workspace can have an identically named module.
    (while pending
      (let ((fields (pop pending)))
        (dolist (uid (cadr (assoc "requires" fields)))
          (when-let* ((lib (gethash uid libs)))
            (remhash uid libs)
            (push lib pending)))
        (dolist (dir (cadr (assoc "include_dirs" fields)))
          (push dir includes))
        (dolist (module (cadr (assoc "modules" fields)))
          (when-let* ((impl (car (cadr (assoc "impl" module))))
                      (cmt (car (cadr (assoc "cmt" module)))))
            (push (cons (file-relative-name impl (cadr context))
                        (file-name-base cmt))
                  modules)))))
    (cons includes modules)))

(defun spacemacs//ocaml-dune-debug-launch (owner target args)
  "Launch built TARGET with ARGS under the verified workspace and switch OWNER."
  (let* ((root (car owner))
         (default-directory root)
         (workspace (spacemacs//ocaml-dune-describe "workspace"))
         (context (cadr (assoc "build_context" workspace)))
         (exe (and context (expand-file-name target context)))
         (symbols (spacemacs//ocaml-dune-debug-symbols workspace target))
         (command (split-string-and-unquote
                   (if (equal ocamldebug-command-name "ocamldebug")
                       (spacemacs//ocaml-tool "ocamldebug")
                     ocamldebug-command-name)))
         (path (copy-sequence exec-path))
         (env (copy-sequence process-environment))
         (name (concat "ocamldebug-" (file-name-nondirectory target)))
         (buf (format "*%s*" name)))
    (unless (and exe (file-regular-p exe))
      (user-error "Cannot locate %s in Dune's build context" target))
    (when (comint-check-proc buf)
      (user-error "Close %s before debugging a new build" buf))
    ;; Tuareg's file launcher changes into the binary directory.
    ;; Dune frame markers and the program's cwd need the source root.
    (with-current-buffer (get-buffer-create buf)
      (setq default-directory root)
      (let ((exec-path path) (process-environment env))
        (apply #'make-comint name (car command) nil
               (append (cdr command) (list "-emacs" "-cd" root)
                       (cl-loop for dir in (car symbols) append (list "-I" dir))
                       (cons exe args))))
      (let ((proc (get-buffer-process buf)))
        (set-process-filter proc #'ocamldebug-filter)
        (set-process-sentinel proc #'ocamldebug-sentinel))
      (ocamldebug-mode)
      (setq-local exec-path path process-environment env
                  spacemacs--ocaml-debug-owner owner
                  spacemacs--ocaml-debug-modules (cdr symbols))
      (ocamldebug-set-buffer))
    (pop-to-buffer buf)))

(defun spacemacs//ocaml-dune-debug-start (source key target args position)
  "Debug TARGET after building, provided SOURCE still uses workspace KEY.
Pass ARGS to the program and optionally break at POSITION."
  (when (buffer-live-p source)
    (condition-case err
        (with-current-buffer source
          (unless (equal key (spacemacs//ocaml-dune-run-key))
            (user-error "The workspace or switch changed during the build"))
          (spacemacs//ocaml-dune-debug-launch key target args)
          (when position
            (with-current-buffer source
              (save-excursion
                (goto-char position)
                (spacemacs/ocaml-debug-break nil)))))
      (error (message "OCaml debugger: %s" (error-message-string err))))))

(defun spacemacs/ocaml-dune-debug (target &optional args break-at-point)
  "Build and debug workspace-relative bytecode TARGET with optional ARGS.
When BREAK-AT-POINT is non-nil (a prefix argument), set a breakpoint at point."
  (interactive (list (completing-read "Dune bytecode target (e.g. bin/main.bc): "
                                      (spacemacs//ocaml-dune-targets t))
                     (read-string "Program arguments: ")
                     current-prefix-arg))
  (setq target (string-remove-prefix "./" (substring-no-properties target)))
  (when (or (file-name-absolute-p target)
            (not (string-suffix-p ".bc" target))
            (seq-intersection (split-string target "/") '("" "." ".." "_build")))
    (user-error "Use a workspace-relative bytecode target, e.g. bin/main.bc"))
  (when (and break-at-point
             (not (and buffer-file-name (string-suffix-p ".ml" buffer-file-name))))
    (user-error "Set the initial breakpoint in an OCaml implementation"))
  (require 'ocamldebug)
  (let ((source (current-buffer))
        (buf (format "*ocamldebug-%s*" (file-name-nondirectory target)))
        (key (spacemacs//ocaml-dune-run-key))
        (argv (split-string-and-unquote (or args "")))
        (position (and break-at-point (point-marker))))
    (when (comint-check-proc buf)
      (user-error "Close %s before debugging a new build" buf))
    (spacemacs//ocaml-dune-after-success
     ;; Dune parses each build target as an S-expression, even after --.
     (spacemacs//ocaml-dune-run 'debug "build" "--" (prin1-to-string target))
     (apply-partially #'spacemacs//ocaml-dune-debug-start
                      source key (concat "./" target) argv position))))

(defun spacemacs//ocaml-debug-session ()
  "Find the active debugger without targeting an unrelated Dune workspace."
  (let ((buf (if (derived-mode-p 'ocamldebug-mode) (current-buffer)
               (bound-and-true-p ocamldebug-current-buffer))))
    (unless (and (buffer-live-p buf) (comint-check-proc buf))
      (user-error "Start the OCaml debugger first"))
    (when-let* (((not (eq buf (current-buffer))))
                (owner (buffer-local-value 'spacemacs--ocaml-debug-owner buf))
                ((not (equal owner (spacemacs//ocaml-debug-owner)))))
      (user-error "The debugger belongs to another workspace or switch"))
    buf))

;; Tuareg forwards each native command to the globally current debugger.
;; Guard only the layer's bindings, leaving Tuareg's own commands intact.
(defmacro spacemacs|ocaml-define-debug-control (name command)
  "Define NAME to check the session before running Tuareg's COMMAND."
  `(defun ,name (arg)
     ,(format "Check the session and invoke `%s' with prefix ARG." command)
     (interactive "P")
     (spacemacs//ocaml-debug-session)
     (,command arg)))

(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-run ocamldebug-run)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-finish ocamldebug-finish)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-next ocamldebug-next)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-print ocamldebug-print)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-step ocamldebug-step)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-backstep ocamldebug-backstep)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-backtrace ocamldebug-backtrace)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-up ocamldebug-up)
(spacemacs|ocaml-define-debug-control spacemacs/ocaml-debug-down ocamldebug-down)

(defun spacemacs/ocaml-debug-break (arg)
  "Set a breakpoint at point, resolving Dune's wrapped module names."
  (interactive "P")
  (let* ((debugger (spacemacs//ocaml-debug-session))
         (in-debugger (eq debugger (current-buffer)))
         (modules (buffer-local-value 'spacemacs--ocaml-debug-modules debugger)))
    (if (or arg (not modules))
        (ocamldebug-break arg)
      (let* ((file (if in-debugger (car ocamldebug-last-frame) buffer-file-name))
             (root (buffer-local-value 'default-directory debugger))
             ;; ROOT has its true name. Resolve only the directory of FILE if
             ;; needed, since Dune lists a linked source under its own name.
             (module (and file
                          (cl-some (lambda (dir)
                                     (cdr (assoc (spacemacs//ocaml-dune-relative-name
                                                  (expand-file-name (file-name-nondirectory file) dir)
                                                  root)
                                                 modules)))
                                   (let ((dir (file-name-directory (expand-file-name file))))
                                     (list dir (file-truename dir))))))
             (offset (cond (in-debugger (nth 1 ocamldebug-last-frame))
                           ((fboundp 'bufferpos-to-filepos)
                            (bufferpos-to-filepos (point) 'approximate))
                           (t (1- (position-bytes (point)))))))
        (unless module (user-error "No source location for this Dune target"))
        (ocamldebug-call (format "break @ %S # %d" module offset))))))

(defun spacemacs/ocaml-debug-breakpoints ()
  "List breakpoints and their numbers in the debugger."
  (interactive)
  (spacemacs//ocaml-debug-session)
  (ocamldebug-call "info break"))

(defun spacemacs/ocaml-debug-delete (number)
  "Delete breakpoint NUMBER."
  (interactive "NDelete breakpoint number: ")
  (spacemacs//ocaml-debug-session)
  (unless (> number 0) (user-error "Use a positive breakpoint number"))
  (ocamldebug-delete number))

(defun spacemacs/ocaml-debug-rewind ()
  "Rewind to the start of the current program, keeping breakpoints."
  (interactive)
  (spacemacs//ocaml-debug-session)
  (ocamldebug-goto 0))

(defun spacemacs/ocaml-debug-quit ()
  "Quit the current debugger."
  (interactive)
  (spacemacs//ocaml-debug-session)
  (ocamldebug-call "quit"))

;;; UTop sessions and process callbacks

(defvar-local spacemacs--ocaml-utop-project nil
  "Project directory and switch for a dedicated UTop buffer, or nil if shared.")

(defvar-local spacemacs--ocaml-utop-source nil
  "Source buffer that last used this UTop session.")

(defvar-local spacemacs--ocaml-utop-dune nil
  "Relative directory passed to Dune UTop, or nil for plain UTop.")

(defvar-local spacemacs--ocaml-utop-packages nil
  "Packages awaiting the source buffer's project and switch selection.")

(defun spacemacs//ocaml-utop-defer-packages ()
  "Keep utop.el's global file-local hook from using another project's REPL."
  (when (and (bound-and-true-p utop-minor-mode) utop-package-list)
    (setq-local spacemacs--ocaml-utop-packages utop-package-list
                utop-package-list nil)))

(defun spacemacs//ocaml-utop-load-packages ()
  "Offer file-local packages to the session selected after local variables."
  (when spacemacs--ocaml-utop-packages
    (setq-local utop-package-list spacemacs--ocaml-utop-packages
                spacemacs--ocaml-utop-packages nil)
    (when (y-or-n-p (format "Load packages in UTop for %s? " (buffer-name)))
      (unless (and (proper-list-p utop-package-list)
                   (seq-every-p (lambda (name)
                                  (and (stringp name) (not (string-blank-p name))
                                       (not (string-match-p "[\0\r\n]" name))))
                                utop-package-list))
        (user-error "Expected a list of UTop package names"))
      (let ((utop-buffer-name (spacemacs//ocaml-utop-buffer)))
        (display-buffer utop-buffer-name)
        (mapc #'utop-load-package utop-package-list)))))

(defun spacemacs//ocaml-setup-utop ()
  "Enable UTop in Tuareg and route file-local requests around the global hook."
  (utop-minor-mode 1)
  (add-hook 'hack-local-variables-hook #'spacemacs//ocaml-utop-defer-packages -90 t)
  (add-hook 'hack-local-variables-hook #'spacemacs//ocaml-utop-load-packages 90 t))

(defun spacemacs//ocaml-utop-name (project)
  "Locate a UTop buffer for PROJECT, or give it a fresh name."
  (if (not project)
      utop-buffer-name
    (or (seq-find (lambda (buf)
                    (equal project (buffer-local-value 'spacemacs--ocaml-utop-project buf)))
                  (buffer-list))
        (generate-new-buffer-name
         (format "*utop: %s%s*"
                 (abbreviate-file-name (directory-file-name (car project)))
                 (if-let* ((switch (nth 2 project)))
                     (format " (%s)" switch)
                   ""))))))

(defun spacemacs//ocaml-utop-callback (fn process data)
  "Run FN with DATA only in PROCESS's own UTop buffer.
The native filter and sentinel consult `utop-buffer-name' in whichever
buffer happens to be current when output arrives.  A delayed callback
from an old process must also leave its replacement alone."
  (when-let* ((buffer (process-buffer process))
              ((buffer-live-p buffer)))
    (with-current-buffer buffer
      (when (eq process utop-process)
        (let ((utop-buffer-name buffer))
          (funcall fn process data))))))

(defun spacemacs//ocaml-utop-output (process output)
  "Pass protocol OUTPUT to the UTop session that owns PROCESS."
  (spacemacs//ocaml-utop-callback #'utop-process-output process output))

(defun spacemacs//ocaml-utop-complete ()
  "Offer UTop candidates to `completion-at-point', even with Company loaded."
  ;; utop.el routes replies to Company's continuation whenever Company
  ;; is loaded, even in buffers where company-mode is off. Collect only
  ;; this synchronous request there. Leave the async Company backend alone.
  (when (and (eq utop-state 'edit) (>= (point) utop-prompt-max))
    (let ((utop--complete-k (lambda (candidates)
                              (setq utop-capf-completion-candidates candidates)))
          ;; Complete only the trailing identifier. Keep module paths
          ;; together, even when an operator touches the identifier.
          (utop-prompt-max
           (save-excursion
             (skip-chars-backward "[:alnum:]_.'" utop-prompt-max)
             (if (and (looking-at-p (rx (any alpha "_")))
                      (not (memq (char-before) '(?# ?~ ??))))
                 (point)
               utop-prompt-max))))
      (utop-completion-at-point))))

(defun spacemacs//ocaml-utop-connect ()
  "Route UTop callbacks to the process buffer, including for shared sessions."
  ;; Native editing, history, interrupt and exit consult this value too.
  ;; Never redirect input to another session after a user renames a buffer.
  (setq-local utop-buffer-name (current-buffer))
  (when (fboundp 'utop-completion-at-point)
    (remove-hook 'completion-at-point-functions #'utop-completion-at-point t)
    (add-hook 'completion-at-point-functions #'spacemacs//ocaml-utop-complete nil t))
  (when (eq (process-filter utop-process) #'utop-process-output)
    (set-process-filter utop-process #'spacemacs//ocaml-utop-output))
  (when (eq (process-sentinel utop-process) #'utop-sentinel)
    (set-process-sentinel utop-process
                          (apply-partially #'spacemacs//ocaml-utop-callback
                                           #'utop-sentinel))))

(defun spacemacs//ocaml-dune-utop-filter (process output)
  "Show Dune diagnostics in OUTPUT until PROCESS starts the UTop protocol."
  (with-current-buffer (process-buffer process)
    ;; utop.el silently discards lines that do not belong to its protocol.
    ;; Keep partial lines between calls, including a split protocol header.
    (let* ((data (concat utop-output output))
           (protocol (string-match
                      (rx line-start (or "protocol-version" "phrase-terminator"
                                         "prompt" "stdout" "stderr")
                          ":" (* nonl) "\n")
                      data))
           (start 0) end)
      ;; Copy only the current diagnostic, never the whole remaining chunk.
      (while (and (not (equal start protocol))
                  (setq end (string-match "\n" data start)))
        (let ((utop-inhibit-check t) (inhibit-read-only t))
          (utop-insert-output (substring data start end) 'utop-stderr))
        (setq start (1+ end)))
      (setq utop-output (substring data start))
      (when protocol
        (set-process-filter process #'spacemacs//ocaml-utop-output)
        (utop-process-output process "")))))

(defun spacemacs//ocaml-utop-environment (args &optional switch)
  "Prepare a private environment for UTop ARGS, pinning SWITCH when supplied.
An opam switch using the system compiler can omit the path to the
shared libraries its bytecode needs, even under `opam exec'."
  (let ((process-environment (copy-sequence process-environment)))
    (when switch (setenv "OPAMSWITCH" switch))
    (when-let* ((prefix (pcase (car args)
                          ("opam" (spacemacs//ocaml-opam-path "prefix"))
                          ((or "utop" "dune") (getenv "OPAM_SWITCH_PREFIX"))))
                ((file-name-absolute-p prefix))
                ((not (file-executable-p (expand-file-name "bin/ocamlc" prefix))))
                (stubs (expand-file-name "lib/stublibs" prefix))
                ((file-directory-p stubs)))
      (let ((paths (split-string (or (getenv "CAML_LD_LIBRARY_PATH") "")
                                 path-separator t)))
        (setenv "CAML_LD_LIBRARY_PATH"
                (string-join (cons stubs (delete stubs paths)) path-separator))))
    process-environment))

(defun spacemacs//ocaml-utop-start (command dune project switch)
  "Start UTop for PROJECT in SWITCH, prompting for COMMAND before replacing a session.
When DUNE is non-nil, display build diagnostics before the first prompt."
  (let* ((directory default-directory)
         (edit utop-edit-command)
         (args (let ((utop-command command))
                 (prog1 (utop-query-arguments)
                   (setq command utop-command))))
         (path (copy-sequence exec-path))
         (env (spacemacs//ocaml-utop-environment args (cadr switch))))
    (unless (executable-find (car args))
      (user-error "Cannot find %s on PATH" (car args)))
    (when (and (not (member "-init" args))
               (file-exists-p ".ocamlinit")
               (not (file-equal-p directory "~"))
               (not (y-or-n-p (format "Allow UTop to load %s? "
                                      (expand-file-name ".ocamlinit")))))
      (user-error "UTop launch cancelled"))
    (with-current-buffer (get-buffer-create utop-buffer-name)
      ;; `utop-restart' assumes the old process has already exited.
      (when (process-live-p utop-process)
        (when (eq utop-state 'edit)
          (utop-exit)
          (accept-process-output utop-process 0.1))
        (when (process-live-p utop-process)
          (delete-process utop-process)))
      (setq default-directory directory)
      (let ((utop-command command)
            (utop-edit-command nil)
            (process-connection-type (and (not dune) process-connection-type))
            (exec-path path)
            (process-environment env))
        (if (derived-mode-p 'utop-mode)
            (progn
              ;; Never replay a phrase queued during a failed launch.
              (setq utop-initial-command nil
                    utop-initial-mode nil)
              (utop-restart)
              (spacemacs//ocaml-utop-connect))
          (utop-mode)))
      (when (and dune (zerop utop-command-number))
        (set-process-filter utop-process
                            (apply-partially #'spacemacs//ocaml-utop-callback
                                             #'spacemacs//ocaml-dune-utop-filter)))
      ;; Record even the absence of a switch. A later opam selection
      ;; cannot change the compiler of an already running process.
      (process-put utop-process 'spacemacs-ocaml-switch switch)
      (setq-local spacemacs--ocaml-utop-project project
                  spacemacs--ocaml-utop-dune dune
                  utop-command command
                  utop-edit-command edit
                  exec-path path
                  process-environment env)
      (current-buffer))))

(defun spacemacs//ocaml-utop-switch-id ()
  "Return the launch environment in UTop or the active one in a source buffer."
  (or (and (derived-mode-p 'utop-mode) utop-process
           (process-get utop-process 'spacemacs-ocaml-switch))
      (spacemacs//ocaml-switch-id)))

(defun spacemacs//ocaml-dune-utop-directory (directory)
  "Return the Dune UTop argument for DIRECTORY under `default-directory'."
  (cond
   ((or (null directory) (spacemacs//ocaml-same-directory-p directory default-directory))
    ".")
   ((and (file-directory-p directory) (file-in-directory-p directory default-directory))
    ;; A symlink on just one side can produce ../ even for a subdirectory.
    ;; Dune rejects targets that step outside its workspace.
    (concat "./" (directory-file-name
                  (spacemacs//ocaml-dune-relative-name
                   (file-truename directory) (file-truename default-directory)))))
   (t (user-error "Select a directory in %s" default-directory))))

(defun spacemacs//ocaml-utop-buffer (&optional action directory)
  "Get the current project's UTop buffer, starting it if needed.
ACTION can be `restart' to replace the session, `dune' to load libraries
from DIRECTORY, or `existing' to require a matching live session."
  (require 'utop)
  (let* ((source (current-buffer))
         (default-directory
          (or (spacemacs//ocaml-dune-root t)
              (if (eq action 'dune)
                  (user-error "No dune-project or dune-workspace found")
                default-directory)))
         (target (when (eq action 'dune)
                   (spacemacs//ocaml-dune-utop-directory directory)))
         (switch (spacemacs//ocaml-utop-switch-id))
         (project (if (derived-mode-p 'utop-mode)
                      spacemacs--ocaml-utop-project
                    (when ocaml-utop-per-project
                      (cons (file-truename default-directory) switch))))
         (utop-buffer-name (spacemacs//ocaml-utop-name project))
         (buffer (utop-buffer))
         (live (and buffer (process-live-p (buffer-local-value 'utop-process buffer))))
         (previous (and buffer (buffer-local-value 'default-directory buffer)))
         (same (and previous (spacemacs//ocaml-same-directory-p default-directory previous)
                    (equal switch (with-current-buffer buffer (spacemacs//ocaml-utop-switch-id)))))
         (same-dune (and same (buffer-local-value 'spacemacs--ocaml-utop-dune buffer)))
         (new-dune (and target (not (and live (equal target same-dune))))))
    (when (and buffer (not (with-current-buffer buffer (derived-mode-p 'utop-mode))))
      (user-error "%s is not a UTop buffer" utop-buffer-name))
    (when (and (eq action 'existing) (not live))
      (user-error "No running UTop session"))
    (when (and live (not same) (memq action '(nil existing)))
      (user-error "UTop belongs to another project or switch (%s). Use SPC m s n to restart here"
                  previous))
    (when (and live new-dune
               (not (y-or-n-p (format "Replace UTop in %s with Dune UTop? " previous))))
      (user-error "Keeping the current UTop session"))
    (when (or (eq action 'restart) new-dune (not live))
      (setq buffer
            (spacemacs//ocaml-utop-start
             (cond
              (new-dune (concat (spacemacs//ocaml-dune-command) " utop "
                                (combine-and-quote-strings (list target)) " -- -emacs"))
              ((and (eq action 'restart) same) (buffer-local-value 'utop-command buffer))
              ((equal utop-command "utop -emacs")
               (concat (spacemacs//ocaml-tool "utop") " -emacs"))
              (t utop-command))
             (or target (and (eq action 'restart) same-dune))
             project switch)))
    (unless (eq source buffer)
      (with-current-buffer buffer
        (setq spacemacs--ocaml-utop-source source)))
    buffer))

;;; UTop interaction and evaluation

(defun spacemacs//ocaml-utop-switch (buffer)
  "Select UTop BUFFER at the prompt, entering insert state when using Evil."
  (pop-to-buffer buffer)
  (goto-char (point-max))
  (when (and (bound-and-true-p evil-local-mode) (not (eq evil-state 'emacs)))
    (evil-insert-state)))

(defun spacemacs/ocaml-start-or-switch-repl ()
  "Start or switch to UTop for this project."
  (interactive)
  (spacemacs//ocaml-utop-switch
   (spacemacs//ocaml-utop-buffer
    (when (and (derived-mode-p 'utop-mode) (eq utop-state 'done)) 'restart))))

(defun spacemacs/ocaml-utop-show ()
  "Show UTop without leaving the source window."
  (interactive)
  (display-buffer (spacemacs//ocaml-utop-buffer)))

(defun spacemacs/ocaml-utop-clear ()
  "Clear the UTop transcript, keeping the current prompt and editable input."
  (interactive)
  (with-current-buffer (spacemacs//ocaml-utop-buffer 'existing)
    (unless (eq utop-state 'edit)
      (user-error "Wait for the UTop prompt before clearing output"))
    (save-restriction
      (widen)
      (let ((utop-inhibit-check t)
            (inhibit-read-only t)
            (removed (- utop-prompt-min (point-min))))
        (delete-region (point-min) utop-prompt-min)
        (setq utop-prompt-min (point-min)
              utop-prompt-max (- utop-prompt-max removed)
              utop-input-prompt-max utop-prompt-max)))))

(defun spacemacs/ocaml-utop-interrupt ()
  "Interrupt the UTop evaluation for this project and switch."
  (interactive)
  (with-current-buffer (spacemacs//ocaml-utop-buffer 'existing)
    (utop-interrupt)))

(defun spacemacs/ocaml-utop-exit ()
  "Exit the UTop session for this project and switch."
  (interactive)
  (with-current-buffer (spacemacs//ocaml-utop-buffer 'existing)
    (utop-exit)))

(defun spacemacs/ocaml-utop-kill ()
  "Kill UTop only when it belongs to the current project and switch."
  (interactive)
  (with-current-buffer (spacemacs//ocaml-utop-buffer 'existing)
    (utop-kill)))

(defun spacemacs/ocaml-dune-utop ()
  "Start or switch to UTop with libraries from the current Dune project."
  (interactive)
  (spacemacs//ocaml-utop-switch (spacemacs//ocaml-utop-buffer 'dune)))

(defun spacemacs/ocaml-dune-utop-target (directory)
  "Start or switch to UTop with libraries defined under DIRECTORY."
  (interactive
   (list (read-directory-name "Dune UTop directory: "
                              (or (spacemacs//ocaml-dune-root t)
                                  (user-error "No dune-project or dune-workspace found"))
                              nil t)))
  (spacemacs//ocaml-utop-switch
   (spacemacs//ocaml-utop-buffer 'dune (expand-file-name directory))))

(defun spacemacs/ocaml-utop-switch-back ()
  "Return to the source buffer that last used UTop."
  (interactive)
  (unless (buffer-live-p spacemacs--ocaml-utop-source)
    (user-error "No live source buffer for this UTop session"))
  (pop-to-buffer spacemacs--ocaml-utop-source))

(defun spacemacs/ocaml-utop-restart ()
  "Restart UTop for the current project."
  (interactive)
  (display-buffer (spacemacs//ocaml-utop-buffer 'restart)))

(defun spacemacs/ocaml-utop-restart-and-go ()
  "Restart UTop for the current project and switch to it."
  (interactive)
  (spacemacs//ocaml-utop-switch (spacemacs//ocaml-utop-buffer 'restart)))

(defun spacemacs//ocaml-utop-send (start end &optional multi)
  "Send START to END to UTop and return its buffer.
Use MULTI for input containing multiple phrases."
  (when (= start end)
    (user-error "No OCaml code to send"))
  (let ((buffer (spacemacs//ocaml-utop-buffer)))
    (with-current-buffer buffer
      ;; utop.el accepts one initial command while waiting for its first prompt.
      (cond
       ((eq utop-state 'edit)
        (when (< utop-prompt-max (point-max))
          (user-error "UTop has unsent input")))
       ((not (and (eq utop-state 'wait) (zerop utop-command-number)
                  (not utop-initial-command)))
        (user-error "UTop is busy"))))
    (display-buffer buffer)
    (let ((utop-buffer-name buffer))
      (utop-eval start end multi))
    buffer))

(defun spacemacs/utop-eval-phrase ()
  "Send the current OCaml phrase to UTop."
  (interactive)
  (require 'utop)
  (let* ((root (and (memq utop-discover-phrase '(utop-compat-discover-phrase
                                                utop-tuareg-discover-phrase
                                                tuareg-discover-phrase))
                    (spacemacs//ocaml-treesit-root)))
         (phrase (if root (spacemacs//ocaml-treesit-phrase root)
                   (save-excursion (funcall utop-discover-phrase)))))
    (unless phrase (user-error "No OCaml phrase at point"))
    (prog1 (spacemacs//ocaml-utop-send (car phrase) (cadr phrase))
      (when utop-skip-after-eval-phrase
        (goto-char (nth 2 phrase))
        (unless root (funcall utop-next-phrase-beginning))))))

(defun spacemacs/utop-eval-phrase-and-go ()
  "Send the current OCaml phrase and switch to UTop."
  (interactive)
  (spacemacs//ocaml-utop-switch (spacemacs/utop-eval-phrase)))

(defun spacemacs/utop-eval-buffer ()
  "Send the current buffer to UTop."
  (interactive)
  (spacemacs//ocaml-utop-send (point-min) (point-max) :multi))

(defun spacemacs/utop-eval-buffer-and-go ()
  "Send the current buffer and switch to UTop."
  (interactive)
  (spacemacs//ocaml-utop-switch (spacemacs/utop-eval-buffer)))

(defun spacemacs/utop-eval-region (start end)
  "Send the region from START to END to UTop."
  (interactive "r")
  (spacemacs//ocaml-utop-send start end :multi))

(defun spacemacs/utop-eval-region-and-go (start end)
  "Send the region from START to END and switch to UTop."
  (interactive "r")
  (spacemacs//ocaml-utop-switch (spacemacs/utop-eval-region start end)))
