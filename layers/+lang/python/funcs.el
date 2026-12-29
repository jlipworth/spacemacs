;;; funcs.el --- Python Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defun spacemacs//poetry-activate ()
  "Attempt to activate Poetry only if a Poetry pyproject.toml is found."
  (when (fboundp 'poetry-venv-workon)
    (when-let* ((root-path (locate-dominating-file default-directory "pyproject.toml"))
                (pyproject (expand-file-name "pyproject.toml" root-path))
                ((with-temp-buffer
                   (insert-file-contents-literally pyproject)
                   (re-search-forward "^\\[tool\\.poetry\\b" nil t))))
      (message "Poetry configuration file found. Activating virtual environment.")
      (poetry-venv-workon))))


(defun spacemacs//python-setup-backend ()
  "Conditionally setup python backend."
  (when (and python-pipenv-activate (fboundp 'pipenv-activate))
    (pipenv-activate))
  (when python-poetry-activate (spacemacs//poetry-activate))
  (pcase python-backend
    ('anaconda (spacemacs//python-setup-anaconda))
    ('lsp (spacemacs//python-setup-lsp))
    ('eglot (spacemacs//python-setup-eglot))))

(defun spacemacs//python-setup-company ()
  "Conditionally setup company based on backend."
  (when (eq python-backend 'anaconda)
    (spacemacs//python-setup-anaconda-company)))

(defun spacemacs//python-setup-dap ()
  "Conditionally setup Python DAP integration."
  ;; currently DAP is only available using LSP
  (when (eq python-backend 'lsp)
    (spacemacs//python-setup-lsp-dap)))

(defun spacemacs//python-setup-eldoc ()
  "Conditionally setup eldoc based on backend."
  (when (eq python-backend 'anaconda)
    ;; lsp setup eldoc on its own
    (spacemacs//python-setup-anaconda-eldoc)))


;; anaconda

(defun spacemacs//python-setup-anaconda ()
  "Setup anaconda backend."
  (anaconda-mode)
  (when (and (configuration-layer/layer-used-p 'syntax-checking)
             (bound-and-true-p syntax-checking-enable-by-default)
             (fboundp 'flycheck-mode))
    (flycheck-mode 1)))

(defun spacemacs//python-setup-anaconda-company ()
  "Setup anaconda auto-completion."
  (spacemacs|add-company-backends
    :backends company-anaconda
    :modes python-mode
    :append-hooks nil
    :call-hooks t)
  (company-mode))

(defun spacemacs//python-setup-anaconda-eldoc ()
  "Setup anaconda eldoc."
  (eldoc-mode)
  (when (configuration-layer/package-used-p 'anaconda-mode)
    (anaconda-eldoc-mode)))


;; eglot

(defun spacemacs//python-setup-eglot ()
  "Setup eglot backend."
  (remove-hook 'eldoc-documentation-functions #'python-eldoc-function t)
  (eglot-ensure))

;; lsp

(defun spacemacs//python-pet-restore-pyright ()
  "Restore the configured server name after Pet sets up a buffer."
  ;; Pet also clears local settings when switching environments.
  (let ((name (alist-get 'lsp-pyright-langserver-command file-local-variables-alist)))
    (if (member name '("pyright" "basedpyright"))
        (setq-local lsp-pyright-langserver-command name)
      (kill-local-variable 'lsp-pyright-langserver-command))))

(defun spacemacs//python-pet-pyright-server ()
  "Find the configured language server in the current Pet environment."
  (let ((server (concat lsp-pyright-langserver-command "-langserver")))
    (or (and (bound-and-true-p pet-mode) (pet-executable-find server))
        server)))

(defun spacemacs//python-setup-lsp ()
  "Setup lsp backend."
  (if (configuration-layer/layer-used-p 'lsp)
      (progn
        (remove-hook 'eldoc-documentation-functions #'python-eldoc-function t)
        (require (pcase python-lsp-server
                   ('pylsp 'lsp-pylsp)
                   ('pyright 'lsp-pyright)
                   ('ty 'lsp-python-ty)
                   (x (user-error "Unknown value for `python-lsp-server': %s" x))))
        (lsp-deferred))
    (message "`lsp' layer is not installed, please add `lsp' layer to your dotfile.")))

(defun spacemacs//python-setup-lsp-dap ()
  "Setup DAP integration."
  (with-eval-after-load 'dap-mode
    (require 'dap-python)))


;; others

(defun spacemacs//python-default ()
  "Default settings for python buffers"
  (setq tab-width python-tab-width
        fill-column python-fill-column)

  ;; since we changed the tab-width we need to manually call python-indent-guess-indent-offset here
  (when python-spacemacs-indent-guess
    (python-indent-guess-indent-offset))

  (setq-local comment-inline-offset 2))

(defconst spacemacs--python-breakpoint-regexp
  "\\<\\(?:breakpoint()\\|import \\(?:pdb\\|ipdb\\|pudb\\|wdb\\)\\|\\(?:pdb\\|ipdb\\|pudb\\|wdb\\)\\.set_trace()\\|trepan\\.api\\.debug()\\)"
  "Regexp matching Python debugger breakpoint statements.")

(defun spacemacs//python-match-breakpoint-line (limit)
  "Font-lock matcher highlighting full lines containing a breakpoint up to LIMIT."
  (when (re-search-forward spacemacs--python-breakpoint-regexp limit t)
    (let ((beg (line-beginning-position))
          (end (line-end-position)))
      (set-match-data (list beg end))
      (goto-char end)
      t)))

(defun spacemacs//python-maybe-enable-code-cells ()
  "Enable `code-cells-mode' only if the buffer contains cell markers."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (when (re-search-forward "^#+\\s-*\\(?:%%\\|In\\[[0-9 ]*\\]:\\)"
                               (min (point-max) 5000) t)
        (code-cells-mode 1)))))

(defun spacemacs//python-eval-cell (start end)
  "Send the cell from START to END using the running shell's syntax."
  (if-let* ((proc (python-shell-get-process))
            ((spacemacs//python-ipython-command-p (process-command proc))))
      (spacemacs/python-shell-send-with-output start end)
    (spacemacs/python-shell-send-region start end)))

(defun spacemacs//python-setup-code-cells ()
  "Keep code-cells' evaluator order and any custom or Jupyter handlers."
  (when (and code-cells-mode (derived-mode-p 'python-base-mode))
    (setq-local code-cells-eval-region-commands
                (mapcar (lambda (entry)
                          (if (and (memq (car entry) '(python-mode python-ts-mode))
                                   (eq (cdr entry) #'python-shell-send-region))
                              (cons (car entry) #'spacemacs//python-eval-cell)
                            entry))
                        code-cells-eval-region-commands))))

;; from http://pedrokroger.net/2010/07/configuring-emacs-as-a-python-ide-2/
(defun spacemacs/python-annotate-pdb ()
  "Highlight break point lines."
  (interactive)
  (highlight-lines-matching-regexp "breakpoint()")
  (highlight-lines-matching-regexp "import \\(pdb\\|ipdb\\|pudb\\|wdb\\)")
  (highlight-lines-matching-regexp "\\(pdb\\|ipdb\\|pudb\\|wdb\\)\\.set_trace()")
  (highlight-lines-matching-regexp "trepan\\.api\\.debug()"))

(defun spacemacs//pyenv-command-output (&rest args)
  "Run `pyenv' with ARGS via `call-process' and return trimmed stdout, or nil."
  (with-temp-buffer
    (when (eql 0 (apply #'call-process "pyenv" nil t nil args))
      (string-trim (buffer-string)))))

(defun spacemacs/pyenv-executable-find (commands)
  "Find executable taking pyenv shims into account.

Return the first executable in COMMANDS whose path was found.  If
the pyenv was configured with \"system\" then the system
executable will be included, otherwise the system executable
will be ignored.

COMMANDS may also be a single string, for backwards
compatibility."
  (unless (listp commands)
    (setq commands (list commands)))
  (if (or (bound-and-true-p pyvenv-virtual-env) ; in virtualenv
          (not (executable-find "pyenv")))      ; or no pyenv
      (cl-some (lambda (dir)
                 (let ((exec-path (list dir)))
                   (cl-find-if 'executable-find commands)))
               exec-path)

    (when-let* ((ver-out (spacemacs//pyenv-command-output "version-name"))
                (pyenv-vers (split-string ver-out ":" t))
                (env-root (or (getenv "PYENV_ROOT") ""))
                (root (if (string-empty-p env-root)
                          (spacemacs//pyenv-command-output "root")
                        env-root)))
      ;; Look for the files here, because each `pyenv which' takes 0.1 s.
      (let* ((shims (expand-file-name "shims" root))
             (system-path (cl-remove-if
                           (lambda (dir) (and dir (file-equal-p dir shims)))
                           exec-path)))
        (cl-some
         (lambda (cmd)
           (cl-some
            (lambda (ver)
              (if (string= ver "system")
                  (let ((exec-path system-path))
                    (and (executable-find cmd) cmd))
                (let* ((dir (expand-file-name (concat "versions/" ver) root))
                       (exec-path (if (eq system-type 'windows-nt) ; pyenv-win
                                      (list dir (expand-file-name "Scripts" dir))
                                    (list (expand-file-name "bin" dir)))))
                  (executable-find cmd))))
            pyenv-vers))
         commands)))))

(defvar spacemacs--python-global-shell-initialized nil
  "Non-nil once global `python-shell-interpreter' discovery has run.")

(defvar-local spacemacs--python-local-shell nil
  "Interpreter last chosen automatically for this buffer's virtualenv.")

(defun spacemacs//python-shell-executable (commands &optional venv absolute)
  "Find the first of COMMANDS, searching only VENV when set.
Return the command name unless ABSOLUTE requests its full path."
  (let* ((python-shell-virtualenv-root venv)
         (path (python-shell-calculate-exec-path))
         (exec-path (if venv (list (car path)) path))
         ;; A pyenv shim can point outside a configured virtualenv.
         (cmd (if venv (cl-find-if #'executable-find commands)
                (spacemacs/pyenv-executable-find commands))))
    (if (and cmd absolute) (executable-find cmd) cmd)))

(defun spacemacs//python-find-shell (&optional venv)
  "Find the preferred Python shell in VENV or on the Python shell path."
  (or (spacemacs//python-shell-executable '("ipython3" "ipython" "python3" "python") venv)
      "python3"))

(defun spacemacs//python-shell-args (interpreter)
  "Return the default arguments for INTERPRETER."
  (if (string-search "ipython" (file-name-nondirectory interpreter))
      "-i --simple-prompt"
    "-i"))

(defun spacemacs//python-shell-automatic-p ()
  "Return non-nil if neither the interpreter nor its arguments were customized."
  (let ((origin
         (if (or (local-variable-p 'python-shell-interpreter)
                 (local-variable-p 'python-shell-interpreter-args))
             spacemacs--python-local-shell
           ;; Evaluating python.el's standard value also searches PATH.
           (or spacemacs--python-shell-interpreter-origin
               (let ((exec-path (or spacemacs--python-shell-initial-exec-path exec-path)))
                 (setq spacemacs--python-shell-interpreter-origin
                       (eval (car (get 'python-shell-interpreter 'standard-value)))))))))
    (and origin (equal python-shell-interpreter origin)
         (equal python-shell-interpreter-args (spacemacs//python-shell-args origin)))))

(defun spacemacs//python-setup-shell (&optional root-dir)
  "Select the shell from ROOT-DIR, or release our local choice on deactivation."
  ;; pyvenv can activate before python.el loads.  In that case the first
  ;; launch will discover the interpreter in the activated environment.
  (when (featurep 'python)
    (if root-dir
        (when (spacemacs//python-shell-automatic-p)
          (let ((shell (spacemacs//python-find-shell root-dir)))
            (setq-local spacemacs--python-local-shell shell
                        python-shell-interpreter shell
                        python-shell-interpreter-args (spacemacs//python-shell-args shell))))
      (when (and spacemacs--python-local-shell (spacemacs//python-shell-automatic-p))
        (kill-local-variable 'python-shell-interpreter)
        (kill-local-variable 'python-shell-interpreter-args))
      (kill-local-variable 'spacemacs--python-local-shell))))

(defun spacemacs//python-ensure-shell ()
  "Discover the shell lazily, keeping virtualenv choices buffer-local."
  ;; pyvenv may have switched or deactivated in a different buffer.
  (if python-shell-virtualenv-root
      (spacemacs//python-setup-shell python-shell-virtualenv-root)
    (when spacemacs--python-local-shell
      (spacemacs//python-setup-shell nil))
    (when (and (not spacemacs--python-global-shell-initialized)
               (spacemacs//python-shell-automatic-p))
      (let ((shell (spacemacs//python-find-shell)))
        (setq spacemacs--python-global-shell-initialized t
              spacemacs--python-shell-interpreter-origin shell)
        (set-default-toplevel-value 'python-shell-interpreter shell)
        (set-default-toplevel-value 'python-shell-interpreter-args
                                    (spacemacs//python-shell-args shell))))))

(defun spacemacs//python-setup-checkers (&optional root-dir)
  "Setup the checkers.
ROOT-DIR should be the directory path for the environment, `nil' for clean up."
  (when (and (not (memq python-backend '(lsp eglot)))
             (fboundp 'flycheck-checker-executable-variable))
    (dolist (x '("pylint" "flake8"))
      (let ((var (flycheck-checker-executable-variable (concat "python-" x))))
        (if-let* ((default-directory root-dir))
            (when-let* ((exe (spacemacs/pyenv-executable-find (list x))))
              (set var exe))
          (set var nil))))))

(defun spacemacs/python-setup-everything (&optional root-dir)
  (funcall 'spacemacs//python-setup-shell root-dir)
  (funcall 'spacemacs//python-setup-checkers root-dir))

(defun spacemacs/python-toggle-breakpoint ()
  "Add a break point, highlight it."
  (interactive)
  (let* ((exe (spacemacs/pyenv-executable-find '("trepan3k" "wdb" "ipdb3" "pudb3" "ipdb" "pudb" "python3")))
         (trace (pcase (and exe (file-name-nondirectory exe))
                  ("trepan3k"          "import trepan.api; trepan.api.debug()")
                  ("wdb"               "import wdb; wdb.set_trace()")
                  ((or "ipdb" "ipdb3") "import ipdb; ipdb.set_trace()")
                  ((or "pudb" "pudb3") "import pudb; pudb.set_trace()")
                  ("python3"           "breakpoint()") ; not consider the python3.6 or lower
                  (_ "import pdb; pdb.set_trace()"))))
    (unless (cl-some
             (lambda (bounds)
               (when-let* ((beg (car-safe bounds))
                           (end (cdr-safe bounds))
                           ((string-search trace (buffer-substring beg end))))
                 (kill-region beg end)
                 (back-to-indentation)
                 ;; return t to discontinue
                 t))
             (list (bounds-of-thing-at-point 'line)               ; current line
                   (save-excursion (and (zerop (forward-line -1)) ; previous line
                                        (bounds-of-thing-at-point 'line)))))
      ;; insert the instruction
      (back-to-indentation)
      (insert trace ?\n)
      (python-indent-line))))

;; from https://www.snip2code.com/Snippet/127022/Emacs-auto-remove-unused-import-statemen
(defun spacemacs/python-remove-unused-imports ()
  "Use Autoflake to remove unused imports.
Equivalent to: autoflake --remove-all-unused-imports --in-place <FILE>"
  (interactive)
  (let ((file (or (buffer-file-name)
                  (user-error "Buffer is not visiting a file")))
        (exe (or (executable-find "autoflake")
                 (user-error "Cannot find autoflake executable"))))
    (when (buffer-modified-p)
      (save-buffer))
    (let ((out-buf (get-buffer-create "*autoflake*")))
      (with-current-buffer out-buf (erase-buffer))
      (if (not (eql 0 (call-process exe nil out-buf nil
                                    "--remove-all-unused-imports"
                                    "--in-place" file)))
          (pop-to-buffer out-buf)
        (revert-buffer t t t)))))

(defvar spacemacs--python-pyvenv-activating nil
  "Non-nil while `pyvenv-activate' is running to suppress nested deactivate advice.")

(defvar spacemacs--python-pyvenv-tracking-initialized nil
  "Non-nil once Spacemacs has lazily enabled `pyvenv-tracking-mode'.")

(defun spacemacs//python-around-pyvenv-activate (orig-fn &rest args)
  "Suppress redundant deactivate setup while `pyvenv-activate' runs."
  (let ((spacemacs--python-pyvenv-activating t))
    (apply orig-fn args)))

(defun spacemacs//python-after-pyvenv-deactivate (&rest _)
  "Reset Python shell/checkers after standalone `pyvenv-deactivate'."
  (unless spacemacs--python-pyvenv-activating
    (spacemacs/python-setup-everything)))

(defun spacemacs//pyvenv-maybe-enable-tracking ()
  "Lazily enable `pyvenv-tracking-mode' when a buffer sets a local virtualenv."
  (when (or (bound-and-true-p pyvenv-activate)
            (bound-and-true-p pyvenv-workon))
    (unless spacemacs--python-pyvenv-tracking-initialized
      (setq spacemacs--python-pyvenv-tracking-initialized t)
      (unless (bound-and-true-p pyvenv-tracking-mode)
        (pyvenv-tracking-mode 1)))
    (when (and (bound-and-true-p pyvenv-tracking-mode)
               (fboundp 'pyvenv-track-virtualenv))
      (pyvenv-track-virtualenv))))

(defun spacemacs//pyenv-mode-set-local-version ()
  "Set pyenv version from \".python-version\" by looking in parent directories."
  (interactive)
  (when-let* (((not (file-remote-p default-directory)))
              (root-path (locate-dominating-file default-directory
                                                 ".python-version"))
              ((executable-find "pyenv"))
              (file-path (expand-file-name ".python-version" root-path))
              (version
               (with-temp-buffer
                 (insert-file-contents-literally file-path)
                 (nth 0 (split-string (buffer-substring-no-properties
                                       (line-beginning-position)
                                       (line-end-position)))))))
    (let ((current-ver (or (and (fboundp 'pyenv-mode-version)
                                (pyenv-mode-version))
                           (getenv "PYENV_VERSION"))))
      (unless (equal version current-ver)
        (cond ((member version (pyenv-mode-versions))
               (pyenv-mode-set version))
              (t (message "pyenv: version `%s' is not installed (set by %s)"
                          version file-path)))))))

(defun spacemacs//pyvenv-mode-set-local-virtualenv ()
  "Set pyvenv virtualenv from \".venv\" by looking in parent directories.
Handle \".venv\" being a virtualenv directory or a file specifying either
absolute or relative virtualenv path. Relative path is checked relative to
location of \".venv\" file, then relative to pyvenv-workon-home()."
  (interactive)
  (when-let* (((not (file-remote-p default-directory)))
              (root-path (locate-dominating-file default-directory ".venv"))
              (file-path (expand-file-name ".venv" root-path)))
    (cond ((file-directory-p file-path)
           (unless (equal (file-name-as-directory file-path)
                          (bound-and-true-p pyvenv-virtual-env))
             (pyvenv-activate file-path))
           (setq-local pyvenv-activate file-path))
          (t (let* ((virtualenv-path-in-file
                     (string-trim
                      (with-temp-buffer
                        (insert-file-contents-literally file-path)
                        (buffer-substring-no-properties (line-beginning-position)
                                                        (line-end-position)))))
                    (virtualenv-abs-path
                     (expand-file-name virtualenv-path-in-file root-path)))
               (cond ((file-directory-p virtualenv-abs-path)
                      (unless (equal (file-name-as-directory virtualenv-abs-path)
                                     (bound-and-true-p pyvenv-virtual-env))
                        (pyvenv-activate virtualenv-abs-path))
                      (setq-local pyvenv-activate virtualenv-abs-path))
                     (t
                      (unless (equal virtualenv-path-in-file
                                     (bound-and-true-p pyvenv-virtual-env-name))
                        (pyvenv-workon virtualenv-path-in-file))
                      (setq-local pyvenv-workon virtualenv-path-in-file))))))
    (spacemacs//pyvenv-maybe-enable-tracking)))


;; Tests

;; python-pytest adapters

(defun spacemacs/around-python-pytest--get-buffer (fn &rest args)
  "Adjust the caller's next-error-last-buffer"
  (let ((buffer (apply fn args)))
    (unless (eq buffer (current-buffer))
      (setq-local next-error-last-buffer buffer))

    buffer))

(defun spacemacs//python-pytest-one (&rest pytest-args)
  "Runs the correct python-pytest- function to run test the thing at point."

  ;; python-pytest uses either python-pytest-run-def-at-point-treesit or
  ;; python-pytest-run-def-or-class-at-point-dwim via transient :if / :if-not rules.
  ;;
  ;; Sadly, the treesit version does not accept parameters, so we have to
  ;; replicate its behavior here, ugh
  (require 'python-pytest)
  (if (python-pytest--use-treesit-p)
      (python-pytest--run
        :args pytest-args
        :file (buffer-file-name)
        :node-id (python-pytest--node-id-def-at-point-treesit)
        :edit current-prefix-arg)
    (python-pytest-run-def-or-class-at-point-dwim (buffer-file-name)
                                                  (python-pytest--node-id-def-or-class-at-point)
                                                  pytest-args)))

(defun spacemacs/python-pytest-one ()
  "Runs pytest on the thing at point"
  (spacemacs//python-pytest-one))

(defun spacemacs/python-pytest-one-pdb ()
  "Runs pytest on the thing at point with PDB enabled"
  (spacemacs//python-pytest-one "--pdb"))

(defun spacemacs/python-pytest-test-module ()
  "Tests the current module"
  (python-pytest-file (buffer-file-name) nil))

(defun spacemacs/python-pytest-all-pdb ()
  "Runs current project's tests with PDB enabled"
  (python-pytest '("--pdb")))

(defun spacemacs/python-pytest-module-pdb ()
  "Runs the tests in the current module with PDB enabled"
  (python-pytest-file (buffer-file-name) '("--pdb")))

(defun spacemacs/python-pytest-last-failed-pdb ()
  "Re-executes the failing tests with PDB enabled"
  (python-pytest-last-failed '("--pdb")))

;; Forward declare to silence byte-compiler and allow early local binding.
(defvar python-pytest-project-root-override nil
  "Directory to use as project root for python-pytest, or nil.")

(defun spacemacs/around-python-pytest--project-root (fn &rest args)
  "Fall back to the nearest ancestor containing `setup.cfg' when no override is set."
  (let ((python-pytest-project-root-override
         (or python-pytest-project-root-override
             (when-let* ((dir (locate-dominating-file default-directory "setup.cfg")))
               (file-name-as-directory (expand-file-name dir))))))
    (apply fn args)))

;; Test Dispatchers

(defun spacemacs//python-get-main-testrunner ()
  "Get the main test runner."
  (if (listp python-test-runner) (car python-test-runner) python-test-runner))

(defun spacemacs//python-get-secondary-testrunner ()
  "Get the secondary test runner if enabled, otherwise the main runner."
  (let* ((main (spacemacs//python-get-main-testrunner))
         (secondary (cdr (assq main '((pytest . nose)
                                      (nose . pytest))))))
    (if (spacemacs//python-runner-enabled-p secondary)
        secondary
      main)))

(defun spacemacs//python-call-correct-test-function (arg funcalist)
  "Call a test function based on the chosen test framework.
ARG is the universal-argument which chooses between the main and
the secondary test runner. FUNCALIST is an alist of the function
to be called for each testrunner. "
  (when python-save-before-test
    (save-buffer))
  (let* ((test-runner (if arg
                          (spacemacs//python-get-secondary-testrunner)
                        (spacemacs//python-get-main-testrunner)))
         (test-function (assq test-runner funcalist)))
    (if test-function
        (funcall (cdr test-function))
      (user-error "This test function is not available with the `%S' runner."
                  test-runner))))

(defun spacemacs/python-test-last (arg)
  "Re-run the last test command"
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . python-pytest-repeat)
     (nose   . nosetests-again))))

(defun spacemacs/python-test-last-failed (arg)
  "Re-run the tests that last failed."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . python-pytest-last-failed))))

(defun spacemacs/python-test-pdb-last-failed (arg)
  "Re-run the tests that last failed in debug mode."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-last-failed-pdb))))

(defun spacemacs/python-test-all (arg)
  "Run all tests."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . python-pytest)
     (nose   . nosetests-all))))

(defun spacemacs/python-test-pdb-all (arg)
  "Run all tests in debug mode."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-all-pdb)
     (nose   . nosetests-pdb-all))))

(defun spacemacs/python-test-module (arg)
  "Run all tests in the current module."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-test-module)
     (nose   . nosetests-module))))

(defun spacemacs/python-test-pdb-module (arg)
  "Run all tests in the current module in debug mode."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-module-pdb)
     (nose   . nosetests-pdb-module))))

(defun spacemacs/python-test-suite (arg)
  "Run all tests in the current suite."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((nose . nosetests-suite))))
;; Note: pytest has no separate 'suite' concept here; we keep it nose-only.

(defun spacemacs/python-test-pdb-suite (arg)
  "Run all tests in the current suite in debug mode."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((nose . nosetests-pdb-suite))))

(defun spacemacs/python-test-one (arg)
  "Run current test."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-one)
     (nose   . nosetests-one))))

(defun spacemacs/python-test-pdb-one (arg)
  "Run current test in debug mode."
  (interactive "P")

  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . spacemacs/python-pytest-one-pdb)
     (nose   . nosetests-pdb-one))))

(defun spacemacs/python-test-dispatch (arg)
  "Runner-agnostic dispatch (pytest-only). ARG selects secondary runner (not supported here)."
  (interactive "P")
  (spacemacs//python-call-correct-test-function
   arg
   '((pytest . python-pytest-dispatch))))

(defun spacemacs//python-runner-enabled-p (runner)
  "Return non-nil if RUNNER is enabled in `python-test-runner`."
  (memq runner (flatten-list (list python-test-runner))))

(defun spacemacs//bind-python-testing-keys ()
  "Bind the keys for testing in Python, conditionally per runner."
  (spacemacs/declare-prefix-for-mode 'python-mode "mt" "test")

  ;; Generic keys: these wrappers support both runners (or gracefully select secondary with C-u)
  (spacemacs/set-leader-keys-for-major-mode 'python-mode
    "ta" 'spacemacs/python-test-all
    "tA" 'spacemacs/python-test-pdb-all
    "tm" 'spacemacs/python-test-module
    "tM" 'spacemacs/python-test-pdb-module
    "tt" 'spacemacs/python-test-one
    "tT" 'spacemacs/python-test-pdb-one
    "tl" 'spacemacs/python-test-last
    "tf" 'spacemacs/python-test-last-failed
    "tF" 'spacemacs/python-test-pdb-last-failed)

  ;; Pytest-only convenience (dispatch/transient)
  (when (spacemacs//python-runner-enabled-p 'pytest)
    (spacemacs/set-leader-keys-for-major-mode 'python-mode
      "tD" 'spacemacs/python-test-dispatch))

  ;; Nose-only: suite commands
  (when (spacemacs//python-runner-enabled-p 'nose)
    (spacemacs/set-leader-keys-for-major-mode 'python-mode
      "ts" 'spacemacs/python-test-suite
      "tS" 'spacemacs/python-test-pdb-suite)))


;; Utils
(defun spacemacs//python-setup-sort-imports-on-save ()
  "Register buffer-local import sorting before formatters on `before-save-hook'."
  (add-hook 'before-save-hook #'spacemacs//python-sort-imports -10 t))

(defun spacemacs//python-use-ruff-sort-imports-p ()
  "Return non-nil when Ruff should be used to sort Python imports."
  (and (eq python-formatter 'ruff)
       (configuration-layer/package-used-p 'ruff-format)))

(defun spacemacs/python-sort-imports-buffer ()
  "Sort imports in the current Python buffer.
Uses Ruff (`ruff check --select I --fix') when `python-formatter' is `ruff',
otherwise falls back to `py-isort-buffer'."
  (interactive)
  (if (spacemacs//python-use-ruff-sort-imports-p)
      (progn
        (require 'ruff-format)
        (call-interactively #'spacemacs/python-ruff-sort-imports-buffer))
    (py-isort-buffer)))

(defun spacemacs//python-sort-imports ()
  ;; Check major mode here to avoid loading the sorter unnecessarily.
  (when (and python-sort-imports-on-save
             (derived-mode-p 'python-mode))
    (if (spacemacs//python-use-ruff-sort-imports-p)
        (progn
          (require 'ruff-format)
          (spacemacs/python-ruff-sort-imports-buffer))
      (py-isort-before-save))))



;; Formatters

(defun spacemacs//bind-python-formatter-keys ()
  "Bind the python formatter keys.
Bind formatter to `==' for LSP/Eglot and `=' for all other backends."
  (spacemacs/set-leader-keys-for-major-mode 'python-mode
    (if (memq python-backend '(lsp eglot))
        "=="
      "=")
    'spacemacs/python-format-buffer))

(defun spacemacs/python-format-buffer ()
  "Format the current Python buffer using `python-formatter'."
  (interactive)
  (pcase python-formatter
    ('yapf (yapfify-buffer))
    ('black (blacken-buffer))
    ('ruff (ruff-format-buffer))
    ('lsp (lsp-format-buffer))
    (code (message "Unknown formatter: %S" code))))

(defun spacemacs//python-lsp-set-up-format-on-save ()
  (when (and python-format-on-save
             (eq python-formatter 'lsp))
    (add-hook
     'python-mode-hook
     'spacemacs//python-lsp-set-up-format-on-save-local)))

(defun spacemacs//python-lsp-set-up-format-on-save-local ()
  (add-hook 'before-save-hook 'spacemacs//python-lsp-format-on-save nil t))

(defun spacemacs//python-lsp-format-on-save ()
  (condition-case nil
      (when (and python-format-on-save
                 (eq python-formatter 'lsp)
                 (bound-and-true-p lsp-managed-mode))
        (lsp-format-buffer))
    (lsp-capability-not-supported
     (display-warning
      '(spacemacs python)
      "Configuration error: `python-formatter' is `lsp', no active workspace supports textDocument/formatting"
      :error))))



;; REPL
(defvar-local spacemacs--python-ipython nil
  "Cons of the previous local shell name and selected virtualenv for IPython.")

(defun spacemacs//python-call-without-hooks (fn &rest args)
  "Call FN with ARGS while suppressing `python-mode-hook' and `python-base-mode-hook'."
  (let ((python-mode-hook nil)
        (python-base-mode-hook nil))
    (apply fn args)))

(defun spacemacs//python-shell-send (fn &rest args)
  "Call FN with ARGS after python.el installs the selected shell's helpers."
  ;; This includes automatic and dedicated shells.  Wait only for an
  ;; initial prompt, never to restart a slow or unresponsive process.
  (when-let* ((proc (python-shell-get-process)))
    (with-current-buffer (process-buffer proc)
      (unless (or python-shell--first-prompt-received
                  (python-shell-accept-process-output proc 2))
        (user-error "Python is still starting.  Retry at the prompt"))))
  (apply #'spacemacs//python-call-without-hooks fn args))

(defun spacemacs//python-shell-switch-to-insert (&optional process)
  "Switch to PROCESS or the current Python REPL and enter Evil insert state."
  (if process
      (pop-to-buffer (process-buffer process))
    (python-shell-switch-to-shell))
  (evil-insert-state))

(defun spacemacs/python-shell-send-block (&optional _arg)
  "Send the block under cursor to shell. If optional argument _ARG is non-nil
(interactively, the prefix argument), send the block body with its header."
  (interactive "P")
  (spacemacs//python-shell-send
   #'call-interactively #'python-shell-send-block))

(defun spacemacs/python-shell-send-block-switch (&optional _arg)
  "Send block to shell and switch to it in insert mode."
  (interactive "P")
  (call-interactively #'spacemacs/python-shell-send-block)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-shell-send-buffer ()
  "Send buffer content to shell."
  (interactive)
  (spacemacs//python-shell-send #'python-shell-send-buffer))

(defun spacemacs/python-shell-send-buffer-switch ()
  "Send buffer content to shell and switch to it in insert mode."
  (interactive)
  (spacemacs/python-shell-send-buffer)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-shell-send-defun ()
  "Send function content to shell."
  (interactive)
  (spacemacs//python-shell-send #'python-shell-send-defun nil))

(defun spacemacs/python-shell-send-defun-switch ()
  "Send function content to shell and switch to it in insert mode."
  (interactive)
  (spacemacs/python-shell-send-defun)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-shell-send-region (start end)
  "Send region content to shell."
  (interactive "r")
  (spacemacs//python-shell-send #'python-shell-send-region start end))

(defun spacemacs/python-shell-send-region-switch (start end)
  "Send region content to shell and switch to it in insert mode."
  (interactive "r")
  (spacemacs/python-shell-send-region start end)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-shell-send-line ()
  "Send the current line to shell."
  (interactive)
  (spacemacs/python-shell-send-region (line-beginning-position)
                                      (line-end-position)))

(defun spacemacs/python-shell-send-line-switch ()
  "Send the current line to shell and switch to it in insert mode."
  (interactive)
  (spacemacs/python-shell-send-line)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-shell-send-statement ()
  "Send the statement under cursor to shell."
  (interactive)
  (spacemacs//python-shell-send
   #'call-interactively #'python-shell-send-statement))

(defun spacemacs/python-shell-send-statement-switch ()
  "Send statement to shell and switch to it in insert mode."
  (interactive)
  (spacemacs/python-shell-send-statement)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs//python-ipython-command-p (argv)
  "Return non-nil if ARGV starts IPython directly or as a Python module."
  (when-let* ((program (car argv)))
    (let ((name (file-name-base program)))
      (or (member name '("ipython" "ipython3"))
          (and (string-match-p (rx bos "python" (* (any digit ".")) eos) name)
               (equal (cadr (member "-m" argv)) "IPython"))))))

(defun spacemacs//python-disable-tty-echo ()
  "Keep python.el's helper calls out of a standard macOS Python 3 REPL.
Emacs 29 lacks the terminal setup code in newer python.el versions."
  (when-let* ((proc (get-buffer-process (current-buffer)))
              ((process-tty-name proc))
              (argv (process-command proc))
              ((equal (cdr argv) '("-i")))
              ((string-match-p (rx bos "python" (? "3" (* (any digit "."))) eos)
                               (file-name-nondirectory (car argv)))))
    ;; Use a private namespace so sending a command leaves no Python names.
    (python-shell-send-string-no-output
     (concat "exec('import termios as t; attrs = t.tcgetattr(0); "
             "attrs[3] &= ~t.ECHO; t.tcsetattr(0, t.TCSADRAIN, attrs)', {})")
     proc)))

(defun spacemacs//python-setup-ipython-pipe ()
  "Use completion and startup code suitable for a pipe in this shell."
  (setq-local python-shell-completion-native-enable nil)
  ;; A pipe has no terminal echo to turn off. In Emacs 31 the failing
  ;; tcgetattr would also abort installation of the completion helpers.
  (when (and (stringp (bound-and-true-p python-shell-setup-code))
             (string-search "termios.tcgetattr(0)" python-shell-setup-code))
    (setq-local python-shell-setup-code "pass")))

(defun spacemacs//python-shell-ipython-pipe (fn cmd &rest args)
  "Run simple-prompt IPython over a pipe on macOS.
Libedit can restore terminal echo after python.el disables it.  The echoed
setup code then becomes part of completion results.  Leave other shells
and interactive terminals alone."
  (let ((argv (split-string-and-unquote cmd)))
    (if (and (member "--simple-prompt" argv)
             (spacemacs//python-ipython-command-p argv))
        (let ((process-connection-type nil)
              (inferior-python-mode-hook
               (cons #'spacemacs//python-setup-ipython-pipe inferior-python-mode-hook)))
          (apply fn cmd args))
      (apply fn cmd args))))

(defun spacemacs/python-shell-send-with-output (start end)
  "Send START to END directly to the REPL, including IPython magic commands.
Interactively, send the active region or the current line."
  (interactive (if (use-region-p)
                   (list (region-beginning) (region-end))
                 (list (line-beginning-position) (line-end-position))))
  (spacemacs//python-shell-send
   (lambda ()
     (let ((process (python-shell-get-process-or-error t))
           (input (string-trim-right (buffer-substring-no-properties start end) "\n+")))
       (cond
        ((not (string-search "\n" input)) (comint-simple-send process input))
        ((spacemacs//python-ipython-command-p (process-command process))
         ;; Send one cell, including embedded blank lines and %% magics.
         ;; The final pass hides run_cell's ExecutionResult.  Keep the inner
         ;; string multibyte for python.el's own JSON encoding.
         (require 'json)
         (python-shell-send-string
          (format "get_ipython().run_cell(%s)\npass" (json-encode-string input))
          process))
        ;; Comint adds one newline.  Python suites need a final blank line.
        (t (comint-simple-send process (concat input "\n"))))))))

(defun spacemacs//python-ipython-root ()
  "Find the project for an explicit IPython session.
In a nested package, ask uv whether it belongs to the enclosing workspace.
An independent project's .venv, lockfile or Git root takes precedence."
  (let ((root (locate-dominating-file
               default-directory
               (lambda (dir)
                 (seq-some (lambda (marker)
                             (file-exists-p (expand-file-name marker dir)))
                           '(".venv" "uv.lock" "pyproject.toml" ".git"))))))
    (or (when-let* (root
                    ((not (file-exists-p (expand-file-name ".venv" root))))
                    ((not (file-exists-p (expand-file-name ".git" root))))
                    (outer (locate-dominating-file root "uv.lock"))
                    ((not (file-equal-p root outer)))
                    (uv (executable-find "uv")))
          ;; Only query ambiguous packages, and only on explicit launch.
          ;; An older uv may not have the workspace subcommand.
          (let* ((default-directory root)
                 status
                 (path (with-output-to-string
                         (setq status (process-file
                                       uv nil (list standard-output nil) nil
                                       "workspace" "dir" "--offline" "--no-python-downloads")))))
            (and (eq status 0) (file-equal-p outer (string-trim-right path)) outer)))
        root
        (when-let* ((project (project-current))) (project-root project))
        default-directory)))

(defun spacemacs//python-ipython-venv (root)
  "Return the virtualenv to use for IPython in ROOT, or nil for PATH."
  (let* ((local (expand-file-name ".venv" root))
         (venv (or (and (local-variable-p 'python-shell-virtualenv-root)
                        python-shell-virtualenv-root)
                   (bound-and-true-p pyvenv-activate)
                   (and (file-directory-p local) local)
                   python-shell-virtualenv-root
                   (bound-and-true-p pyvenv-virtual-env)
                   (getenv "VIRTUAL_ENV"))))
    (cond (venv (directory-file-name (expand-file-name venv)))
          ((or (file-exists-p local) (file-exists-p (expand-file-name "uv.lock" root)))
           (user-error "Activate the project's virtualenv before starting IPython")))))

(defun spacemacs//python-ipython-executable (venv)
  "Find IPython in VENV, consulting the shell search path only without VENV."
  (or (spacemacs//python-shell-executable '("ipython3" "ipython") venv t)
      (if venv (user-error "Install IPython in %s first" venv)
        (user-error "IPython is not on the Python shell search path"))))

(defun spacemacs//python-ipython-run (venv &optional command)
  "Run IPython COMMAND in VENV, or restart the current IPython shell."
  (let ((python-shell-virtualenv-root venv)
        ;; python.el already recognizes IPython's simple prompts.
        (python-shell-prompt-detect-enabled nil)
        (process-environment (copy-sequence process-environment)))
    (when venv
      ;; python.el sets VIRTUAL_ENV and exec-path, but not PATH for !commands.
      (setenv "PATH" (concat (car (python-shell-calculate-exec-path))
                             path-separator (getenv "PATH"))))
    (if command (run-python command) (python-shell-restart))))

(defun spacemacs/python-start-or-switch-ipython ()
  "Start or select project IPython for this buffer's sends and restarts.
Use `spacemacs/python-start-or-switch-repl' to return to the usual shell."
  (interactive)
  (require 'python)
  (when (file-remote-p default-directory)
    (user-error "Use run-python for remote interpreters"))
  (let* ((root (spacemacs//python-ipython-root))
         (venv (spacemacs//python-ipython-venv root))
         (ipython (spacemacs//python-ipython-executable venv))
         ;; python.el's project dedication uses only the directory basename.
         (name (let* ((dir (abbreviate-file-name (directory-file-name root)))
                      (python-shell-buffer-name (format "IPython[%s]" dir)))
                 (python-shell-get-process-name
                  (and (eq python-shell-dedicated 'buffer) 'buffer))))
         (running (get-buffer-process (format "*%s*" name))))
    (when (and running (not (equal (car (process-command running)) ipython)))
      (user-error "A different interpreter is running in *%s*" name))
    (let ((process
           (or running
               (let ((default-directory root)
                     (python-shell-buffer-name name))
                 (spacemacs//python-ipython-run
                  venv (combine-and-quote-strings (list ipython "-i" "--simple-prompt")))))))
      (setq spacemacs--python-ipython
            (cons (if spacemacs--python-ipython
                      (car spacemacs--python-ipython)
                    (and (local-variable-p 'python-shell-buffer-name)
                         python-shell-buffer-name))
                  venv))
      (setq-local python-shell-buffer-name name)
      (spacemacs//python-shell-switch-to-insert process))))

(defun spacemacs/python-start-or-switch-repl ()
  "Start or switch to the configured Python REPL and select it for sends."
  (interactive)
  (when spacemacs--python-ipython
    (if-let* ((name (car spacemacs--python-ipython)))
        (setq-local python-shell-buffer-name name)
      (kill-local-variable 'python-shell-buffer-name))
    (setq spacemacs--python-ipython nil))
  (if-let* ((shell-process (or (python-shell-get-process)
                               (call-interactively #'run-python))))
      (spacemacs//python-shell-switch-to-insert shell-process)
    (error "Failed to start python shell properly")))

(defun spacemacs/python-shell-restart ()
  "Restart python shell."
  (interactive)
  (if spacemacs--python-ipython
      (let ((venv (cdr spacemacs--python-ipython)))
        (with-current-buffer (or (get-buffer (format "*%s*" python-shell-buffer-name))
                                 (user-error "No IPython shell"))
          (spacemacs//python-call-without-hooks #'spacemacs//python-ipython-run venv)))
    (spacemacs//python-call-without-hooks #'python-shell-restart)))

(defun spacemacs/python-shell-restart-switch ()
  "Restart python shell and switch to it in insert mode."
  (interactive)
  (spacemacs/python-shell-restart)
  (spacemacs//python-shell-switch-to-insert))

(defun spacemacs/python-execute-file (arg)
  "Execute a python script in a shell."
  (interactive "P")
  ;; Set compile command to buffer-file-name; passing t to `compile' puts
  ;; the compilation buffer in comint mode.
  (let* ((file (or (buffer-file-name)
                   (user-error "Buffer is not visiting a file")))
         (python-exe (or (spacemacs/pyenv-executable-find
                          (list python-shell-interpreter))
                         python-shell-interpreter))
         (compile-command
          (format "%s %s"
                  (shell-quote-argument python-exe)
                  (shell-quote-argument (file-name-nondirectory file)))))
    (if arg
        (call-interactively 'compile)
      (let ((buf (compile compile-command t)))
        (with-current-buffer buf
          ;; The mode change clears the start time, which the compilation
          ;; sentinel needs to report how the script ended.
          (let ((start (bound-and-true-p compilation--start-time)))
            (inferior-python-mode)
            (setq-local compilation--start-time start)))
        buf))))

(defun spacemacs/python-execute-file-focus (arg)
  "Execute a python script in a shell and switch to the shell buffer in
 `insert state'."
  (interactive "P")
  (let ((buf (spacemacs/python-execute-file arg)))
    (switch-to-buffer-other-window (or (and (bufferp buf) buf)
                                       "*compilation*"))
    (goto-char (point-max))
    (evil-insert-state)))

(defun spacemacs//bind-python-repl-keys ()
  "Bind the keys for the Python REPL."
  (spacemacs/set-leader-keys-for-major-mode 'inferior-python-mode
    "c" 'spacemacs/comint-clear-buffer))
