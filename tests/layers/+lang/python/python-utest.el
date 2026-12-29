;;; python-utest.el --- Unit tests for the Python layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with target ELPA packages on `load-path'.
(require 'cl-lib)
(require 'ert)
(require 'python)

(defconst python-test--layer-dir
  (expand-file-name "../../../../layers/+lang/python/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defconst python-test--fake-ruff-format-source
  ";;; -*- lexical-binding: t; -*-
(require 'cl-lib)
(defvar ruff-format-command \"ruff\")
(defvar python-test--ruff-invocations nil)
(cl-defmacro reformatter-define
    (name &key program args (mode t) &allow-other-keys)
  (let ((buf-fn (intern (format \"%s-buffer\" name)))
        (mode-fn (intern (format \"%s-on-save-mode\" name))))
    `(progn
       (defun ,buf-fn (&optional _display-errors)
         (interactive \"p\")
         (let ((input-file \"/tmp/reformatter-input.py\"))
           (push (list ,program ,args) python-test--ruff-invocations)))
       ,(when mode
          `(define-minor-mode ,mode-fn nil :global nil)))))
(provide 'ruff-format)
"
  "Minimal `ruff-format' stub for offline unit tests.")

(defun python-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "python-utest-" nil ".el"))
        (state (make-temp-file "python-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      package-user-dir ,(expand-file-name "elpa/" state)
                      temporary-file-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (when (and (boundp 'native-comp-eln-load-path)
                           (fboundp 'startup-redirect-eln-cache))
                  (startup-redirect-eln-cache ,(expand-file-name "eln-cache/" state)))
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
                (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
                  `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
                (defmacro spacemacs|hide-lighter (_mode) nil)
                (defmacro spacemacs|diminish (&rest _) nil)
                (defun configuration-layer/layer-used-p (_layer) nil)
                (defun configuration-layer/package-used-p (_pkg) nil)
                (defun spacemacs/register-repl (&rest _) nil)
                (defun spacemacs/declare-prefix-for-mode (&rest _) nil)
                (defun spacemacs/set-leader-keys-for-major-mode (&rest _) nil)
                (defun spacemacs/set-leader-keys-for-minor-mode (&rest _) nil)
                (defvar dotspacemacs-editing-style 'vim)
                (defvar spacemacs-cache-directory ,(file-name-as-directory state))
                (defun python-test--install-fake-ruff-format ()
                  (push temporary-file-directory load-path)
                  (with-temp-file
                      (expand-file-name "ruff-format.el" temporary-file-directory)
                    (insert ,python-test--fake-ruff-format-source)))
                (load ,(expand-file-name "config.el" python-test--layer-dir) nil t)
                (load ,(expand-file-name "funcs.el" python-test--layer-dir) nil t)
                (load ,(expand-file-name "packages.el" python-test--layer-dir) nil t)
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

(ert-deftest python-pyvenv-skips-redundant-activation-and-double-setup ()
  (python-test--run-isolated
   `(progn
      (defvar pyvenv-virtual-env nil)
      (defvar pyvenv-tracking-mode nil)
      (let* ((proj (make-temp-file "pyvenv-proj-" t))
             (venv (expand-file-name ".venv" proj))
             (activations 0)
             (deactivations 0)
             (setup-calls 0)
             (tracking-enabled 0))
      (make-directory venv)
      (unwind-protect
          (progn
            (python/pre-init-pyvenv)
            (python/init-pyvenv)
            ;; Global `pyvenv-tracking-mode' must NOT be on `python-mode-hook'.
            (should-not (memq #'pyvenv-tracking-mode
                              (bound-and-true-p python-mode-hook)))
            (cl-letf (((symbol-function 'pyvenv-deactivate)
                       (lambda ()
                         (cl-incf deactivations)
                         (setq pyvenv-virtual-env nil)))
                      ((symbol-function 'pyvenv-activate)
                       (lambda (dir)
                         (pyvenv-deactivate)
                         (cl-incf activations)
                         (setq pyvenv-virtual-env (file-name-as-directory dir))))
                      ((symbol-function 'pyvenv-tracking-mode)
                       (lambda (&optional arg)
                         (cl-incf tracking-enabled)
                         (setq pyvenv-tracking-mode (not (eql arg -1)))))
                      ((symbol-function 'spacemacs/python-setup-everything)
                       (lambda (&rest _) (cl-incf setup-calls))))
              ;; Re-apply advices onto mocked symbols for this test.
              (advice-add 'pyvenv-activate :around #'spacemacs//python-around-pyvenv-activate)
              (advice-add 'pyvenv-activate :after #'spacemacs/python-setup-everything)
              (advice-add 'pyvenv-deactivate :after #'spacemacs//python-after-pyvenv-deactivate)
              (with-temp-buffer
                (setq default-directory (file-name-as-directory proj))
                ;; First call activates once, runs setup ONCE (not twice), enables tracking lazily.
                (spacemacs//pyvenv-mode-set-local-virtualenv)
                (should (= activations 1))
                (should (= setup-calls 1))
                (should (= tracking-enabled 1))
                (should (equal pyvenv-activate venv))
                ;; Second buffer open in same project must NOT re-activate or re-run setup.
                (spacemacs//pyvenv-mode-set-local-virtualenv)
                (should (= activations 1))
                (should (= setup-calls 1))
                (should (= tracking-enabled 1)))
              ;; Standalone deactivate still runs setup once.
              (pyvenv-deactivate)
              (should (= setup-calls 2))))
        (delete-directory proj t))))))

(ert-deftest python-code-cells-and-sphinx-doc-stay-deferred ()
  (python-test--run-isolated
   `(progn
      (python/init-code-cells)
      (python/init-sphinx-doc)
      (should-not (memq 'code-cells-mode (bound-and-true-p python-mode-hook)))
      (should-not (memq 'sphinx-doc-mode (bound-and-true-p python-mode-hook)))
      ;; Plain Python buffer does NOT load `code-cells'.
      (let ((enabled nil))
        (cl-letf (((symbol-function 'code-cells-mode)
                   (lambda (&rest _) (setq enabled t))))
          (with-temp-buffer
            (insert "def foo():\n    return 1\n")
            (spacemacs//python-maybe-enable-code-cells)
            (should-not enabled))
          ;; Buffer with `# %%' cell marker DOES enable `code-cells-mode'.
          (with-temp-buffer
            (insert "# %%\nx = 1\n")
            (spacemacs//python-maybe-enable-code-cells)
            (should enabled)))))))

(ert-deftest python-pytest-root-lazy-and-respects-dir-locals ()
  (python-test--run-isolated
   `(let* ((root (make-temp-file "pytest-root-" t))
           (sub (expand-file-name "pkg" root)))
      (make-directory sub)
      (write-region "" nil (expand-file-name "setup.cfg" root))
      (unwind-protect
          (progn
            (python/init-python-pytest)
            (should-not (memq #'spacemacs//python-pytest-set-root-from-setup-cfg
                              (bound-and-true-p python-mode-local-vars-hook)))
            (with-temp-buffer
              (setq default-directory (file-name-as-directory sub))
              ;; Falls back to ancestor containing `setup.cfg' when override is nil.
              (let ((python-pytest-project-root-override nil))
                (should (equal (spacemacs/around-python-pytest--project-root
                                (lambda () python-pytest-project-root-override))
                               (file-name-as-directory (expand-file-name root)))))
              ;; Preserves explicit `.dir-locals.el' override.
              (let ((python-pytest-project-root-override "/custom/root/"))
                (should (equal (spacemacs/around-python-pytest--project-root
                                (lambda () python-pytest-project-root-override))
                               "/custom/root/")))))
        (delete-directory root t)))))

(ert-deftest python-pyenv-init-avoids-startup-executable-find ()
  (python-test--run-isolated
   `(let ((probed nil))
      (cl-letf (((symbol-function 'executable-find)
                 (lambda (cmd &rest _) (push cmd probed) nil)))
        (python/pre-init-pyenv-mode)
        (python/init-pyenv-mode)
        (should-not (member "pyenv" probed))))))

(ert-deftest python-pyenv-executable-find-runs-pyenv-once ()
  (python-test--run-isolated
   '(let* ((root (file-truename (make-temp-file "python-utest-pyenv" t)))
            (log (expand-file-name "log" root))
            (process-environment (copy-sequence process-environment))
            (exec-path (mapcar (lambda (dir) (expand-file-name dir root)) '("shims" "bin"))))
       (unwind-protect
           (progn
             (dolist (file '("bin/ruff-system" "shims/python3" "shims/ipdb3" "shims/only-shim"
                             "versions/3.12.4/bin/python3" "versions/3.13.1/bin/python3"
                             "versions/3.13.1/bin/ipdb3" "bin/pyenv"
                             ;; Not searched, except by pyenv-win.
                             "versions/3.12.4/ipdb3" "versions/3.12.4/Scripts/ipdb3"))
               (let ((file (expand-file-name file root)))
                 (make-directory (file-name-directory file) t)
                 (write-region "#!/bin/sh\necho \"$1\" >>\"$TEST_ROOT/log\"
case $1 in version-name) echo \"$VERSIONS\";; root) echo \"$TEST_ROOT\";; esac\n"
                               nil file nil 'quiet)
                 (set-file-modes file #o700)))
             (setenv "TEST_ROOT" root)
             (setenv "PYENV_ROOT" root)
             (pcase-dolist (`(,versions ,commands ,expected)
                            '(("3.12.4" ("wdb" "ipdb3" "python3") "versions/3.12.4/bin/python3")
                              ("3.12.4:3.13.1" ("wdb" "ipdb3" "python3") "versions/3.13.1/bin/ipdb3")
                              ("3.12.4:3.13.1" "python3" "versions/3.12.4/bin/python3")
                              ("3.12.4" ("ruff-system" "wdb") nil)
                              ("3.12.4:system" ("wdb" "ruff-system") system)
                              ("system" ("only-shim") nil)))
               (setenv "VERSIONS" versions)
               (write-region "" nil log nil 'quiet)
               (should (equal (list versions commands (spacemacs/pyenv-executable-find commands))
                              (list versions commands
                                    (if (eq expected 'system) "ruff-system"
                                      (and expected (expand-file-name expected root))))))
               (should (equal (with-temp-buffer (insert-file-contents log) (buffer-string))
                              "version-name\n")))
             ;; pyenv treats an empty root like none.
             (dolist (env '(nil ""))
               (setenv "PYENV_ROOT" env)
               (setenv "VERSIONS" "3.12.4")
               (should (equal (spacemacs/pyenv-executable-find '("python3"))
                              (expand-file-name "versions/3.12.4/bin/python3" root)))))
         (delete-directory root t)))))

(ert-deftest python-pip-requirements-blocks-auto-fetch-allows-interactive ()
  (python-test--run-isolated
   `(let ((fetched 0))
      (python/init-pip-requirements)
      (require 'pip-requirements)
      (cl-letf (((symbol-function 'url-retrieve)
                 (lambda (&rest _) (cl-incf fetched))))
        (let ((pip-packages nil))
          (with-temp-buffer
            (pip-requirements-mode))
          (should (= fetched 0))
          ;; Direct invocation still triggers fetch.
          (pip-requirements-fetch-packages)
          (should (= fetched 1)))))))

(ert-deftest python-semantic-skipped-under-lsp-and-eglot ()
  (python-test--run-isolated
   `(progn
      (setq python-backend 'lsp
            python-mode-hook nil)
      (python/post-init-semantic)
      (should-not (memq 'semantic-mode python-mode-hook))
      (setq python-backend 'eglot
            python-mode-hook nil)
      (python/post-init-semantic)
      (should-not (memq 'semantic-mode python-mode-hook))
      (setq python-backend 'anaconda
            python-mode-hook nil)
      (python/post-init-semantic)
      (should (memq 'semantic-mode python-mode-hook)))))

(ert-deftest python-shell-send-suppresses-python-base-mode-hook ()
  (python-test--run-isolated
   `(progn
      (require 'python)
      (let ((seen-hooks :unset))
        (let ((python-mode-hook '(dummy-hook))
              (python-base-mode-hook '(pet-mode)))
          (cl-letf (((symbol-function 'python-shell-send-buffer)
                     (lambda ()
                       (setq seen-hooks (list python-mode-hook python-base-mode-hook)))))
            (spacemacs/python-shell-send-buffer)))
        (should (equal seen-hooks '(nil nil)))))))

(ert-deftest python-shell-discovers-before-first-interactive-command ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let ((lookups 0) commands)
        (cl-letf (((symbol-function 'spacemacs/pyenv-executable-find)
                   (lambda (_) (cl-incf lookups) "ipython3"))
                  ((symbol-function 'python-shell-make-comint)
                   (lambda (cmd &rest _) (push cmd commands) (current-buffer))))
          (cl-letf (((symbol-function 'executable-find)
                     (lambda (&rest _) (ert-fail "Eager executable lookup"))))
            (python/init-python))
          (should (zerop lookups))
          ;; A project-local interpreter must not prime the global choice.
          (with-temp-buffer
            (setq-local python-shell-interpreter "/custom/python")
            (call-interactively #'run-python)
            (should (equal (pop commands) "/custom/python -i")))
          (let ((python-shell-interpreter-args "-i -q"))
            (call-interactively #'run-python)
            (should (string-suffix-p " -i -q" (pop commands))))
          (should (zerop lookups))
          (dotimes (_ 2)
            (call-interactively #'run-python)
            (should (equal (pop commands) "ipython3 -i --simple-prompt")))
          (should (= lookups 1)))))))

(ert-deftest python-shell-recognizes-the-original-default-after-activation ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let ((exec-path '("/initial"))
            (python-shell-interpreter "python3"))
        (python/init-python)
        ;; python.el can choose "python" once the virtualenv is on PATH.
        (push "/venv/bin" exec-path)
        (cl-letf (((symbol-function 'executable-find)
                   (lambda (cmd)
                     (when (and (member "/venv/bin" exec-path) (equal cmd "python"))
                       "/venv/bin/python"))))
          (should (spacemacs//python-shell-automatic-p))
          (setq python-shell-interpreter "/custom/python")
          (should-not (spacemacs//python-shell-automatic-p)))))))

(ert-deftest python-shell-follows-virtualenv-changes-without-overriding-user-settings ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (python/init-python)
      (let* ((first (make-temp-file "ipython project " t))
             (second (make-temp-file "python project " t))
             (bin (lambda (root)
                    (let ((python-shell-virtualenv-root root))
                      (car (python-shell-calculate-exec-path))))))
        (dolist (pair (list (cons first "ipython") (cons second "python")))
          (let* ((dir (funcall bin (car pair)))
                 (exe (expand-file-name (concat (cdr pair) (car exec-suffixes)) dir)))
            (make-directory dir t)
            (write-region "" nil exe)
            (set-file-modes exe #o755)))
        (let ((exec-path (cons (funcall bin first) exec-path)))
          (with-temp-buffer
            (setq-local python-shell-virtualenv-root first)
            (should (equal (python-shell-calculate-command) "ipython -i --simple-prompt"))
            ;; A switch made in this buffer, then one made elsewhere.
            (setq-local python-shell-virtualenv-root second)
            (spacemacs//python-setup-shell second)
            (should (equal (python-shell-calculate-command) "python -i"))
            (setq-local python-shell-virtualenv-root first)
            (should (equal (python-shell-calculate-command) "ipython -i --simple-prompt"))
            (setq-local python-shell-interpreter "/custom/python"
                        python-shell-interpreter-args "-i -q")
            (spacemacs//python-setup-shell second)
            (spacemacs//python-setup-shell nil)
            (should (equal (python-shell-calculate-command) "/custom/python -i -q")))
          (with-temp-buffer
            ;; pyenv's "system" fallback must never outrank the venv.
            (setq-local python-shell-virtualenv-root second)
            (cl-letf (((symbol-function 'spacemacs/pyenv-executable-find)
                       (lambda (_) (ert-fail "Queried pyenv for a virtualenv"))))
              (should (equal (python-shell-calculate-command) "python -i"))
              (should-error (spacemacs//python-ipython-executable second)
                            :type 'user-error))
            (setq-local python-shell-virtualenv-root nil)
            (spacemacs//python-setup-shell nil)
            (should-not (local-variable-p 'python-shell-interpreter))
            (should-not (local-variable-p 'python-shell-interpreter-args))))))))

(ert-deftest python-shell-waits-for-the-selected-automatic-shell-once ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let* ((shell (generate-new-buffer " *automatic IPython*"))
             (proc (make-pipe-process :name "automatic" :buffer shell))
             (waited 0)
             (sent 0))
        (unwind-protect
            (cl-letf (((symbol-function 'python-shell-get-process) (lambda () proc))
                      ((symbol-function 'python-shell-accept-process-output)
                       (lambda (process _timeout)
                         (should (eq proc process))
                         (cl-incf waited)
                         (setq-local python-shell--first-prompt-received t)))
                      ((symbol-function 'python-shell-send-buffer)
                       (lambda () (cl-incf sent))))
              (dotimes (_ 2) (spacemacs/python-shell-send-buffer))
              (should (= 2 sent))
              (should (= 1 waited)))
          (delete-process proc)
          (kill-buffer shell))))))

(ert-deftest python-shell-legacy-echo-setup-is-limited-to-plain-ptys ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let ((tty "/dev/ttys001") argv calls)
        (cl-letf (((symbol-function 'get-buffer-process) (lambda (_) 'shell))
                  ((symbol-function 'process-tty-name) (lambda (_) tty))
                  ((symbol-function 'process-command) (lambda (_) argv))
                  ((symbol-function 'python-shell-send-string-no-output)
                   (lambda (_code proc) (push proc calls))))
          (dolist (cmd '(("python3" "-m" "IPython") ("custom" "-i")
                         ("ipython" "-i") ("python" "-i" "-q")))
            (setq argv cmd)
            (spacemacs//python-disable-tty-echo))
          (should-not calls)
          (setq argv '("/venv/bin/python3.13" "-i"))
          (spacemacs//python-disable-tty-echo)
          (setq tty nil)
          (spacemacs//python-disable-tty-echo)
          (should (equal calls '(shell))))))))

(ert-deftest python-shell-ipython-pipe-is-limited-to-simple-prompts ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      ;; Emacs 29 does not define the terminal setup snippet.
      (defvar python-shell-setup-code nil)
      (let ((process-connection-type t)
            (python-shell-completion-native-enable t)
            (python-shell-setup-code "termios.tcgetattr(0)")
            (inferior-python-mode-hook nil))
        (dolist (case '(("ipython3 -i --simple-prompt" nil)
                        ("\"/a b/ipython\" --simple-prompt" nil)
                        ("python3.13 -m IPython --simple-prompt" nil)
                        ("ipython -i" t)
                        ("python3 -i" t)
                        ("python -m another --simple-prompt" t)))
          (spacemacs//python-shell-ipython-pipe
           (lambda (command name)
             (should (equal command (car case)))
             (should (equal name "Shell"))
             (should (eq process-connection-type (cadr case)))
             (with-temp-buffer
               (run-hooks 'inferior-python-mode-hook)
               (should (equal python-shell-setup-code
                              (if (cadr case) "termios.tcgetattr(0)" "pass")))
               (should (eq python-shell-completion-native-enable (cadr case)))))
           (car case) "Shell")
          (should process-connection-type)
          (should (equal python-shell-setup-code "termios.tcgetattr(0)"))
          (should python-shell-completion-native-enable)
          (should-not inferior-python-mode-hook))))))

(ert-deftest python-shell-send-with-output-accepts-an-unmarked-line ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (with-temp-buffer
        (insert "%pwd\nif True:\n    print(42)")
        (goto-char (point-min))
        (let ((transient-mark-mode t) sent)
          (cl-letf (((symbol-function 'python-shell-get-process-or-error)
                     (lambda (&rest _) 'shell))
                    ((symbol-function 'process-command) (lambda (_) '("python" "-i")))
                    ((symbol-function 'comint-send-string)
                     (lambda (proc text) (should (eq proc 'shell)) (push text sent))))
            (should-not (mark t))
            (call-interactively #'spacemacs/python-shell-send-with-output)
            (should (equal (pop sent) "%pwd\n"))
            (forward-line 1)
            (push-mark (point-max) nil t)
            (call-interactively #'spacemacs/python-shell-send-with-output)
            (should (equal (pop sent) "if True:\n    print(42)\n\n"))))))))

(ert-deftest python-ipython-does-not-fall-back-to-global-ipython ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let* ((root (make-temp-file "uv project " t))
             (default-directory (file-name-as-directory root))
             (venv (expand-file-name ".venv" root))
             (global (expand-file-name (concat "ipython" (car exec-suffixes)) root))
             (exec-path (list root)))
        (setenv "VIRTUAL_ENV" nil)
        (write-region "" nil global)
        (set-file-modes global #o755)
        (should (equal (spacemacs//python-ipython-executable nil) global))
        ;; A uv project with no environment, then one without IPython.
        (write-region "" nil (expand-file-name "uv.lock" root))
        (should-error (spacemacs/python-start-or-switch-ipython) :type 'user-error)
        (make-directory venv)
        (should-error (spacemacs/python-start-or-switch-ipython) :type 'user-error)
        (should-not (local-variable-p 'python-shell-buffer-name))
        (should-not spacemacs--python-ipython)
        ;; An activated external environment is also exclusive.
        (setenv "VIRTUAL_ENV" venv)
        (should (equal (spacemacs//python-ipython-venv temporary-file-directory) venv))
        (should-error (spacemacs//python-ipython-executable venv) :type 'user-error)))))

(ert-deftest python-ipython-recognizes-uv-workspace-members ()
  (python-test--run-isolated
   '(let* ((root (make-temp-file "uv workspace " t))
           (member (expand-file-name "packages/lib/" root))
           (default-directory (expand-file-name "src/" member))
           (reported root)
           (calls 0))
      (make-directory default-directory t)
      (write-region "" nil (expand-file-name "uv.lock" root))
      (write-region "" nil (expand-file-name "pyproject.toml" member))
      (cl-letf (((symbol-function 'executable-find) (lambda (tool) tool))
                ((symbol-function 'process-file)
                 (lambda (tool _in out _display &rest args)
                   (cl-incf calls)
                   (should (equal tool "uv"))
                   (should (file-equal-p default-directory member))
                   (should (equal args '("workspace" "dir" "--offline" "--no-python-downloads")))
                   (when reported (princ (concat reported "\n") (car out)))
                   (if reported 0 2))))
        (should (file-equal-p root (spacemacs//python-ipython-root)))
        ;; A non-member or an older uv keeps the package's own root.
        (dolist (response (list member nil))
          (setq reported response)
          (should (file-equal-p member (spacemacs//python-ipython-root))))
        (setq reported root)
        (dolist (marker '(".venv" "uv.lock" ".git"))
          (let ((file (expand-file-name marker member)))
            (write-region "" nil file)
            (should (file-equal-p member (spacemacs//python-ipython-root)))
            (delete-file file)))
        (should (= calls 3))))))

(ert-deftest python-ipython-selects-the-shell-only-in-the-requesting-buffer ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (let* ((root (make-temp-file "uv project " t))
             (venv (expand-file-name ".venv" root))
             (bin (let ((python-shell-virtualenv-root venv))
                    (car (python-shell-calculate-exec-path))))
             (exe (expand-file-name (concat "ipython3" (car exec-suffixes)) bin))
             (plain (make-pipe-process :name "Custom" :buffer (get-buffer-create "*Custom*")))
             (source (current-buffer))
             ipython ready sent restarted)
        (make-directory bin t)
        (write-region "" nil exe)
        (set-file-modes exe #o755)
        (setq default-directory (file-name-as-directory root))
        (setq-local python-shell-buffer-name "Custom"
                    python-shell-interpreter "custom-python"
                    python-shell-interpreter-args "-i -q")
        (cl-letf (((symbol-function 'evil-insert-state) #'ignore)
                  ((symbol-function 'python-shell-make-comint)
                   (lambda (cmd name &rest _)
                     (should (equal (split-string-and-unquote cmd)
                                    (list exe "-i" "--simple-prompt")))
                     (should (equal python-shell-virtualenv-root venv))
                     (setq ipython (make-pipe-process
                                    :name name :buffer (get-buffer-create (format "*%s*" name))))
                     (process-buffer ipython)))
                  ((symbol-function 'python-shell-accept-process-output)
                   (lambda (proc _timeout)
                     (should (eq proc ipython))
                     (setq-local python-shell--first-prompt-received ready)))
                  ((symbol-function 'python-shell-send-region)
                   (lambda (&rest _) (setq sent (python-shell-get-process))))
                  ((symbol-function 'python-shell-restart)
                   (lambda () (setq restarted (get-buffer-process (current-buffer))))))
          (spacemacs/python-start-or-switch-ipython)
          (should (eq (current-buffer) (process-buffer ipython)))
          (with-temp-buffer (should-not (python-shell-get-process)))
          (set-buffer source)
          (should-error (spacemacs/python-shell-send-line) :type 'user-error)
          (should-not sent)
          (setq ready t)
          (spacemacs/python-shell-send-line-switch)
          (should (eq sent ipython))
          (should (eq (current-buffer) (process-buffer ipython)))
          (set-buffer source)
          ;; A warm shell must not wait for more output before sending.
          (setq ready nil)
          (spacemacs/python-shell-send-line)
          (spacemacs/python-shell-restart)
          (should (eq restarted ipython))
          (spacemacs/python-start-or-switch-repl)
          (should (eq (current-buffer) (process-buffer plain)))
          (with-current-buffer source
            (should (eq (python-shell-get-process) plain))
            (should (equal python-shell-interpreter "custom-python"))
            (should (equal python-shell-interpreter-args "-i -q")))
          (delete-process ipython)
          (delete-process plain))))))

(ert-deftest python-shell-sends-an-ipython-cell-as-one-input ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (with-temp-buffer
        (insert "%%time\nx = \"你好\"\n\nprint(x)\n")
        (let (code)
          (cl-letf (((symbol-function 'python-shell-get-process-or-error)
                     (lambda (&rest _) 'shell))
                    ((symbol-function 'process-command)
                     (lambda (_) '("/path with spaces/ipython3" "--simple-prompt")))
                    ((symbol-function 'python-shell-send-string)
                     (lambda (text proc) (should (eq proc 'shell)) (setq code text))))
            (spacemacs/python-shell-send-with-output (point-min) (point-max))
            (should (multibyte-string-p code))
            (should (string-match "\\`get_ipython().run_cell(\\(.*\\))\npass\\'" code))
            (should (equal (json-parse-string (match-string 1 code))
                           (string-trim-right (buffer-string))))))))))

(ert-deftest python-code-cells-respects-the-selected-shell-and-custom-evaluators ()
  (python-test--run-isolated
   '(progn
      (require 'python)
      (defvar code-cells-mode t)
      (defvar code-cells-eval-region-commands
        '((jupyter-repl-interaction-mode . jupyter-eval-region)
          (python-mode . python-shell-send-region)
          (python-ts-mode . my-evaluator)))
      (with-temp-buffer
        (let ((python-base-mode-hook nil) (python-mode-hook nil)) (python-mode))
        (spacemacs//python-setup-code-cells)
        (should (eq (caar code-cells-eval-region-commands) 'jupyter-repl-interaction-mode))
        (should (eq (alist-get 'python-ts-mode code-cells-eval-region-commands) 'my-evaluator))
        (let ((argv '("ipython3" "--simple-prompt"))
              (send (alist-get 'python-mode code-cells-eval-region-commands)))
          (cl-letf (((symbol-function 'python-shell-get-process) (lambda () 'shell))
                    ((symbol-function 'process-command) (lambda (_) argv))
                    ((symbol-function 'spacemacs/python-shell-send-region)
                     (lambda (&rest args) (cons 'python args)))
                    ((symbol-function 'spacemacs/python-shell-send-with-output)
                     (lambda (&rest args) (cons 'ipython args))))
            (should (equal (funcall send 1 2) '(ipython 1 2)))
            (setq argv '("python3" "-i"))
            (should (equal (funcall send 3 4) '(python 3 4))))))
      (should (eq (alist-get 'python-mode code-cells-eval-region-commands)
                  'python-shell-send-region)))))

(ert-deftest python-sort-imports-runs-locally-before-formatters ()
  (python-test--run-isolated
   `(progn
      (require 'python)
      (setq before-save-hook nil
            python-mode-hook nil)
      ;; Registered by `python/init-python' even if `py-isort' is excluded.
      (python/init-python)
      ;; Global `before-save-hook' must remain untouched.
      (should-not (memq 'spacemacs//python-sort-imports before-save-hook))
      (should (memq #'spacemacs//python-setup-sort-imports-on-save python-mode-hook))
      ;; Buffer-local save hook runs import sorting before depth-0 formatters.
      (let ((order nil))
        (with-temp-buffer
          (let ((python-mode-hook nil)
                (python-base-mode-hook nil))
            (python-mode))
          (add-hook 'before-save-hook (lambda () (push 'format order)) 0 t)
          (spacemacs//python-setup-sort-imports-on-save)
          (let ((python-sort-imports-on-save t))
            (cl-letf (((symbol-function 'py-isort-before-save)
                       (lambda () (push 'sort order))))
              (run-hooks 'before-save-hook))))
        (should (equal (nreverse order) '(sort format)))))))

(ert-deftest python-ruff-sort-imports-used-when-formatter-is-ruff ()
  (python-test--run-isolated
   `(progn
      (require 'python)
      (python-test--install-fake-ruff-format)
      (cl-letf (((symbol-function 'configuration-layer/package-used-p)
                 (lambda (pkg) (eq pkg 'ruff-format))))
        (setq python-formatter 'ruff)
        (python/init-ruff-format)
        (should-not (featurep 'ruff-format))
        (with-temp-buffer
          (let ((python-mode-hook nil)
                (python-base-mode-hook nil))
            (python-mode))
          (insert "import sys\nimport os\n\nx = 1\n")
          (let ((python-sort-imports-on-save t)
                (isort-called nil))
            (cl-letf (((symbol-function 'py-isort-before-save)
                       (lambda () (setq isort-called t))))
              (spacemacs//python-sort-imports)
              (should-not isort-called)
              (should (featurep 'ruff-format))
              (should (equal (bound-and-true-p python-test--ruff-invocations)
                             '(("ruff"
                                ("check" "--select" "I" "--fix" "--quiet"
                                 "--stdin-filename" "/tmp/reformatter-input.py"
                                 "-"))))))))))))

(ert-deftest python-keybinding-collisions-and-backend-guards ()
  (python-test--run-isolated
   `(let ((prefixes nil)
          (repls nil)
          (bindings nil))
      (cl-letf (((symbol-function 'spacemacs/declare-prefix-for-mode)
                 (lambda (mode prefix name) (push (list mode prefix name) prefixes)))
                ((symbol-function 'spacemacs/register-repl)
                 (lambda (&rest args) (push args repls)))
                ((symbol-function 'spacemacs/set-leader-keys-for-major-mode)
                 (lambda (mode &rest kvs) (push (cons mode kvs) bindings))))
        (require 'python)
        (python/init-python)
        (should (member '(python spacemacs/python-start-or-switch-ipython "ipython") repls))
        (let ((keys (cdr (assq 'python-mode bindings))))
          (should (eq (cadr (member "si" keys)) 'spacemacs/python-start-or-switch-repl))
          (should (eq (cadr (member "sI" keys)) 'spacemacs/python-start-or-switch-ipython)))
        ;; `uv' uses major-mode prefix `"mu"', not minor-mode `"u"'.
        (python/init-uv)
        (should (member '(python-mode "mu" "UV") prefixes))
        (should-not (member '(python-mode "u" "UV") prefixes))
        ;; Under `eglot', formatter binds `"=="', `importmagic' binds `"rF"'.
        (setq python-backend 'eglot
              bindings nil)
        (spacemacs//bind-python-formatter-keys)
        (python/init-importmagic)
        (should (member "==" (cdar (last bindings))))
        (should (member "rF" (cdar bindings)))
        ;; `cython-mode' jump handlers do not unconditionally include `anaconda-mode-goto'.
        (should-not (memq 'anaconda-mode-goto spacemacs-jump-handlers-cython-mode))
        ;; `spacemacs//bind-python-repl-keys' does not bind `pyvenv-*' unconditionally.
        (setq bindings nil)
        (spacemacs//bind-python-repl-keys)
        (should-not (memq 'pyvenv-restart-python (cdar bindings)))
        ;; Secondary test runner falls back to main when secondary isn't enabled.
        (let ((python-test-runner 'pytest))
          (should (eq (spacemacs//python-get-secondary-testrunner) 'pytest)))
        (let ((python-test-runner '(pytest nose)))
          (should (eq (spacemacs//python-get-secondary-testrunner) 'nose)))))))

(ert-deftest python-setup-dap-defers-dap-python-until-dap-mode-loads ()
  (python-test--run-isolated
   `(let ((required nil))
      (setq python-backend 'lsp)
      (cl-letf (((symbol-function 'require)
                 (lambda (feat &rest _)
                   (push feat required)
                   feat)))
        (spacemacs//python-setup-dap)
        ;; Must not eagerly load `dap-python' or `dap-mode' on Python buffer open.
        (should-not required))
      ;; Once `dap-mode' loads, `dap-python' is required automatically.
      (let ((fake-dap (expand-file-name "dap-mode.el" temporary-file-directory))
            (fake-dap-py (expand-file-name "dap-python.el" temporary-file-directory)))
        (push temporary-file-directory load-path)
        (with-temp-file fake-dap (insert "(provide 'dap-mode)\n"))
        (with-temp-file fake-dap-py (insert "(provide 'dap-python)\n"))
        (load fake-dap nil t)
        (should (featurep 'dap-mode))
        (should (featurep 'dap-python))))))

(ert-deftest python-sweep-regressions-fixed ()
  (python-test--run-isolated
   `(progn
      ;; 1. `sphinx-doc' is autoloaded by `python/init-sphinx-doc'.
      (python/init-sphinx-doc)
      (should (autoloadp (symbol-function 'sphinx-doc)))
      ;; 2. `code-cells' matches multi-hash `## %%' markers too.
      (let ((enabled nil))
        (cl-letf (((symbol-function 'code-cells-mode)
                   (lambda (&rest _) (setq enabled t))))
          (with-temp-buffer
            (insert "## %%\nx = 1\n")
            (spacemacs//python-maybe-enable-code-cells)
            (should enabled))))
      ;; 3. Breakpoint matcher highlights full breakpoint lines without matching normal lines.
      (with-temp-buffer
        (insert "def ok():\n    return 1\n    breakpoint()\n    pdb.set_trace()\n")
        (goto-char (point-min))
        (should (spacemacs//python-match-breakpoint-line (point-max)))
        (should (equal (match-string 0) "    breakpoint()"))
        (should (spacemacs//python-match-breakpoint-line (point-max)))
        (should (equal (match-string 0) "    pdb.set_trace()"))
        (should-not (spacemacs//python-match-breakpoint-line (point-max))))
      ;; 4. `pyvenv' `.dir-locals.el' triggers tracking lazily (once) and `.venv' file paths expand cleanly.
      (defvar pyvenv-tracking-mode nil)
      (defvar pyvenv-virtual-env nil)
      (let* ((proj (make-temp-file "pyvenv-file-proj-" t))
             (real-venv (expand-file-name "envs/myenv" proj))
             (activations 0)
             (tracking-calls 0)
             (track-runs 0))
        (make-directory real-venv t)
        (write-region "envs/myenv\n" nil (expand-file-name ".venv" proj))
        (unwind-protect
            (cl-letf (((symbol-function 'pyvenv-tracking-mode)
                       (lambda (&optional arg)
                         (cl-incf tracking-calls)
                         (setq pyvenv-tracking-mode (not (eql arg -1)))))
                      ((symbol-function 'pyvenv-track-virtualenv)
                       (lambda () (cl-incf track-runs)))
                      ((symbol-function 'pyvenv-activate)
                       (lambda (dir)
                         (cl-incf activations)
                         (setq pyvenv-virtual-env (file-name-as-directory (expand-file-name dir))))))
              ;; Simulate `.dir-locals.el' setting `pyvenv-workon' without `.venv'.
              (with-temp-buffer
                (setq-local pyvenv-workon "myworkon")
                (spacemacs//pyvenv-maybe-enable-tracking)
                (should (= tracking-calls 1))
                (should (= track-runs 1)))
              ;; Manual opt-out is respected on subsequent visits.
              (setq pyvenv-tracking-mode nil)
              (with-temp-buffer
                (setq default-directory (file-name-as-directory proj))
                (spacemacs//pyvenv-mode-set-local-virtualenv)
                (should (= activations 1))
                (should (= tracking-calls 1))
                (should (equal pyvenv-activate (expand-file-name real-venv)))
                ;; Second visit with relative `.venv' file short-circuits cleanly!
                (spacemacs//pyvenv-mode-set-local-virtualenv)
                (should (= activations 1))))
          (delete-directory proj t)))
      ;; 5. Ruff import sorter uses `:mode nil' (no unused minor mode created).
      (python-test--install-fake-ruff-format)
      (cl-letf (((symbol-function 'configuration-layer/package-used-p)
                 (lambda (pkg) (eq pkg 'ruff-format))))
        (setq python-formatter 'ruff)
        (python/init-ruff-format)
        (require 'ruff-format)
        (should (fboundp 'spacemacs/python-ruff-sort-imports-buffer))
        (should-not (fboundp 'spacemacs/python-ruff-sort-imports-on-save-mode))))))

(ert-deftest python-flycheck-eldoc-and-shell-deferral ()
  (python-test--run-isolated
   `(progn
      (require 'python)
      ;; 1. `python/post-init-flycheck' skips `python-mode' under `lsp' and `eglot'.
      (let ((enabled nil))
        (cl-letf (((symbol-function 'spacemacs/enable-flycheck)
                   (lambda (m) (push m enabled))))
          (setq python-backend 'lsp)
          (python/post-init-flycheck)
          (should-not enabled)
          (setq python-backend 'eglot)
          (python/post-init-flycheck)
          (should-not enabled)
          (setq python-backend 'anaconda)
          (python/post-init-flycheck)
          (should (memq 'python-mode enabled))))
      ;; 2. `spacemacs//python-setup-lsp' and `-eglot' remove `python-eldoc-function' locally.
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p) (lambda (_) t))
                ((symbol-function 'require) (lambda (&rest _) nil))
                ((symbol-function 'lsp-deferred) #'ignore)
                ((symbol-function 'eglot-ensure) #'ignore))
        (with-temp-buffer
          (let ((python-mode-hook nil) (python-base-mode-hook nil)) (python-mode))
          (should (memq #'python-eldoc-function eldoc-documentation-functions))
          (spacemacs//python-setup-lsp)
          (should-not (memq #'python-eldoc-function eldoc-documentation-functions)))
        (with-temp-buffer
          (let ((python-mode-hook nil) (python-base-mode-hook nil)) (python-mode))
          (should (memq #'python-eldoc-function eldoc-documentation-functions))
          (spacemacs//python-setup-eglot)
          (should-not (memq #'python-eldoc-function eldoc-documentation-functions))))
      ;; 3. `spacemacs//python-setup-shell' cleanup kills local vars instead of setting nil.
      (with-temp-buffer
        (setq-local spacemacs--python-local-shell "/tmp/venv/bin/python"
                    python-shell-interpreter spacemacs--python-local-shell
                    python-shell-interpreter-args "-i")
        (spacemacs//python-setup-shell nil)
        (should-not (local-variable-p 'python-shell-interpreter))
        (should (stringp python-shell-interpreter)))
      ;; 4. `spacemacs//python-setup-checkers' is a no-op under `lsp'/`eglot'.
      (let ((probed 0))
        (cl-letf (((symbol-function 'flycheck-checker-executable-variable)
                   (lambda (_) (cl-incf probed) 'dummy-var)))
          (setq python-backend 'lsp)
          (spacemacs//python-setup-checkers default-directory)
          (should (= probed 0)))))))

(ert-deftest python-edge-case-guards-and-safe-local-vars ()
  (python-test--run-isolated
   `(progn
      ;; 1. `python-test-runner' accepts both symbol and list of symbols as safe-local-variable.
      (should (safe-local-variable-p 'python-test-runner 'pytest))
      (should (safe-local-variable-p 'python-test-runner '(pytest nose)))
      (should-not (safe-local-variable-p 'python-test-runner '(pytest "bad")))
      ;; 2. `spacemacs//python-lsp-format-on-save' is a no-op when `lsp-managed-mode' is nil.
      (let ((formatted 0))
        (cl-letf (((symbol-function 'lsp-format-buffer)
                   (lambda () (cl-incf formatted))))
          (let ((python-format-on-save t)
                (python-formatter 'lsp)
                (lsp-managed-mode nil))
            (spacemacs//python-lsp-format-on-save)
            (should (= formatted 0)))))
      ;; 3. `spacemacs//poetry-activate' ignores non-poetry `pyproject.toml' files.
      (let ((proj (make-temp-file "non-poetry-" t))
            (activated 0))
        (write-region "[tool.ruff]\nline-length = 88\n" nil
                      (expand-file-name "pyproject.toml" proj))
        (unwind-protect
            (cl-letf (((symbol-function 'poetry-venv-workon)
                       (lambda () (cl-incf activated))))
              (let ((default-directory (file-name-as-directory proj)))
                (spacemacs//poetry-activate)
                (should (= activated 0))
                (write-region "[tool.poetry]\nname = \"demo\"\n" nil
                              (expand-file-name "pyproject.toml" proj))
                (spacemacs//poetry-activate)
                (should (= activated 1))))
          (delete-directory proj t)))
      ;; 4. `spacemacs/python-execute-file' and `spacemacs/python-remove-unused-imports'
      ;;    signal clean `user-error' on non-file buffers.
      (with-temp-buffer
        (should-error (spacemacs/python-execute-file nil) :type 'user-error)
        (should-error (spacemacs/python-remove-unused-imports) :type 'user-error))
      ;; 5. `nosetests-again' is autoloaded by `python/init-nose'.
      (python/init-nose)
      (should (autoloadp (symbol-function 'nosetests-again))))))

(ert-deftest python-execute-file-runs-and-reports-the-exit-status ()
  (python-test--run-isolated
   `(progn
      (require 'python)
      (let* ((file (expand-file-name "script" user-emacs-directory))
             (python-shell-interpreter "sh")
             (compilation-ask-about-save nil)
             finished)
        (write-region "echo output; exit 3\n" nil file)
        (with-temp-buffer
          (setq buffer-file-name file
                default-directory user-emacs-directory)
          (set-buffer-modified-p nil)
          (add-hook 'compilation-finish-functions
                    (lambda (_buffer message) (setq finished message)))
          (let ((buf (spacemacs/python-execute-file nil))
                (end (+ (float-time) 10)))
            (should (eq (buffer-local-value 'major-mode buf) 'inferior-python-mode))
            (while (and (get-buffer-process buf) (< (float-time) end))
              (accept-process-output nil 0.05))
            (should (string-search "code 3" finished))
            (with-current-buffer buf
              (should (string-match-p "^output$" (buffer-string))))
            (setq buffer-file-name nil)))))))

(ert-deftest python-pytest-needs-the-grammar-for-tree-sitter ()
  (dolist (case '((t t t) (t nil nil) (nil t nil)))
    (python-test--run-isolated
     `(let ((native-comp-enable-subr-trampolines nil))
        (push temporary-file-directory load-path)
        (with-temp-file (expand-file-name "python-pytest.el" temporary-file-directory)
          (insert "(defvar python-pytest-use-treesit t)
(defun python-pytest--get-buffer ())
(defun python-pytest--project-root ())
(provide 'python-pytest)"))
        (cl-letf (((symbol-function 'treesit-available-p) (lambda () t))
                  ((symbol-function 'treesit-language-available-p)
                   (lambda (language) (and (eq language 'python) ,(nth 1 case)))))
          (setq python-pytest-use-treesit ,(nth 0 case))
          (python/init-python-pytest)
          (require 'python-pytest)
          (should (eq python-pytest-use-treesit ,(nth 2 case))))))))
