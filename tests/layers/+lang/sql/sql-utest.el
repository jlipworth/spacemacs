;;; sql-utest.el --- Unit tests for the SQL layer -*- lexical-binding: t; -*-

;; Needs a batch Emacs started with -Q, with `use-package' and `sqlup-mode' on
;; `load-path'.  The test of the indentation needs `sql-indent' and is skipped
;; without it.  The fake sqlfmt needs `/bin/sh', the fake sqls Python and
;; `lsp-mode'.
(require 'cl-lib)
(require 'ert)
(require 'sql)
(require 'use-package)

(defconst sql-test--root
  (expand-file-name "../../../../" (file-name-directory
                                    (or load-file-name buffer-file-name))))

(defvar sql-test--keys nil)
(defvar sql-test--flycheck-modes nil)
(defvar lsp-navigation 'both)
(defvar evil-state 'normal)
(defvar sqlfmt-executable)
(defvar sqlfmt-options)
(defvar lsp--cur-workspace)
(defvar lsp-restart)
(defvar lsp-sqls-connections)
(defvar lsp-sqls-workspace-config-path)

(defun sql-test--record-keys (mode &rest keys)
  "Record KEYS as the leader keys of MODE."
  (cl-loop for (key command) on keys by #'cddr
           do (push (list mode key command) sql-test--keys)))

(defun sql-test--keys (mode)
  "Return an alist of the leader keys of MODE, without prefixes."
  (cl-loop for (m key command) in sql-test--keys
           when (and (eq m mode) (symbolp command))
           collect (cons key command)))

(defmacro spacemacs|define-jump-handlers (&rest _) nil)
(defmacro spacemacs|hide-lighter (&rest _) nil)
(defalias 'configuration-layer/layer-used-p #'always)
(defalias 'configuration-layer/package-used-p #'ignore)
(defalias 'configuration-layer/package-usedp #'ignore)
(defalias 'spacemacs/register-repl #'ignore)
(defalias 'spacemacs/declare-prefix-for-mode #'ignore)
(defalias 'spacemacs/set-leader-keys-for-major-mode #'sql-test--record-keys)
(defalias 'spacemacs/set-leader-keys-for-minor-mode #'sql-test--record-keys)
(defun spacemacs/enable-flycheck (mode) (push mode sql-test--flycheck-modes))
(unless (fboundp 'evil-insert-state)
  (defun evil-insert-state () (setq-local evil-state 'insert)))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name file (concat sql-test--root "layers/+lang/sql/")) nil t))
(load (concat sql-test--root "layers/+tools/lsp/funcs.el") nil t)

(defun sql-test--bind-keys (backend)
  "Bind the keys of the layer for BACKEND and return them as an alist."
  (let ((sql-backend backend)
        (sql-mode-hook nil)
        (sql-interactive-mode-hook nil))
    (setq sql-test--keys nil)
    (sql/init-sql)
    (sql-test--keys 'sql-mode)))

(ert-deftest sql-keys-are-not-shadowed-by-lsp ()
  (let ((keys (sql-test--bind-keys 'lsp)))
    (spacemacs/lsp-bind-keys)
    (let ((lsp-keys (sql-test--keys 'lsp-mode)))
      (should (assoc "bs" lsp-keys))
      (should-not (cl-intersection (mapcar #'car keys) (mapcar #'car lsp-keys)
                                   :test #'equal)))
    (should (rassq 'sql-set-sqli-buffer keys))))

(ert-deftest sql-keys-stay-without-lsp ()
  (should (eq (cdr (assoc "bs" (sql-test--bind-keys 'company-sql)))
              'sql-set-sqli-buffer)))

(ert-deftest sql-send-line-and-focus-moves-to-the-next-line ()
  (let ((sqli (generate-new-buffer "*sql-test-sqli*"))
        sent)
    (unwind-protect
        (save-window-excursion
          (with-temp-buffer
            (switch-to-buffer (current-buffer))
            (let ((sql-mode-hook nil)) (sql-mode))
            (insert "select 1;\n\n-- comment\nselect 2;\n")
            (goto-char (point-min))
            (setq-local sql-buffer (buffer-name sqli))
            (let ((source (current-buffer)))
              (cl-letf (((symbol-function 'sql-buffer-live-p) #'always)
                        ((symbol-function 'comint-set-process-mark) #'ignore)
                        ((symbol-function 'sql-input-sender)
                         (lambda (_ string) (push string sent))))
                (spacemacs/sql-send-line-and-next-and-focus))
              (should (equal sent '("select 1;")))
              (should (eq (window-buffer) sqli))
              (should (eq (current-buffer) sqli))
              (should (eq evil-state 'insert))
              (with-current-buffer source
                (should (eq evil-state 'normal))
                (should (looking-at-p "select 2;"))))))
      (kill-buffer sqli))))

(ert-deftest sql-flycheck-is-enabled ()
  (setq sql-test--flycheck-modes nil)
  (should (memq 'flycheck sql-packages))
  (sql/post-init-flycheck)
  (should (equal sql-test--flycheck-modes '(sql-mode))))

(ert-deftest sql-indent-parses-little-text-per-statement ()
  (skip-unless (require 'sql-indent nil t))
  (let ((sql-mode-hook nil)
        (sqlind-minor-mode-hook nil)
        (parsed 0)
        (parse (symbol-function 'parse-partial-sexp)))
    (sql/init-sql-indent)
    (with-temp-buffer
      (dotimes (i 1000)
        (insert (format "insert into t (id, name)\n  values (%d, 'some text');\n" i)))
      (sql-mode)
      (should sqlind-minor-mode)
      (syntax-ppss)
      (cl-letf (((symbol-function 'parse-partial-sexp)
                 (lambda (from to &rest args)
                   (cl-incf parsed (max 0 (- to from)))
                   (apply parse from to args))))
        (sqlind-indent-line))
      ;; About 27 million characters with the default `syntax-ppss-max-span'.
      (should (< 0 parsed 8000000)))))

;;; Backends

(ert-deftest sql-lsp-starts-only-for-the-lsp-backend ()
  (let (sql-mode-hook sql-interactive-mode-hook (started 0))
    (sql/init-sql)
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (cl-incf started))))
      (dolist (expected '((company-sql . 0) (lsp . 1)))
        (let ((sql-backend (car expected)))
          (with-temp-buffer (sql-mode)))
        (should (= started (cdr expected)))))))

(ert-deftest sql-packages-and-backend-follow-the-configuration ()
  (cl-flet ((used (package)
              (and (eval (plist-get (cdr (assq package sql-packages)) :toggle) t)
                   t)))
    (dolist (value '(t nil))
      (let ((sql-capitalize-keywords value)
            (sql-auto-indent (not value)))
        (should (eq (used 'sqlup-mode) value))
        (should (eq (used 'sql-indent) (not value))))))
  (let ((old sql-backend))
    (unwind-protect
        (dolist (expected '((always . lsp) (ignore . company-sql)))
          (makunbound 'sql-backend)
          (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                     (car expected)))
            (load (concat sql-test--root "layers/+lang/sql/config.el") nil t))
          (should (eq sql-backend (cdr expected))))
      (setq sql-backend old))))

(ert-deftest sql-sqls-is-set-up-before-sql-is-loaded ()
  "Org starts the server for its blocks without loading `sql'."
  (skip-unless (locate-library "lsp-sqls"))
  (require 'lsp-mode)
  (require 'lsp-sqls)
  (let ((set-up 0)
        sql-mode-hook sql-interactive-mode-hook lsp-sqls-workspace-config-path)
    ;; Not `let': `features' is no special variable.
    (cl-letf (((symbol-value 'features) (remq 'sql features))
              ((symbol-function 'spacemacs//sql-setup-sqls)
               (lambda () (cl-incf set-up))))
      (dolist (expected '((workspace . "workspace") (root . "root") (nil . nil)))
        (let ((sql-lsp-sqls-workspace-config-path (car expected)))
          (sql/init-sql))
        (should (equal lsp-sqls-workspace-config-path (cdr expected)))))
    (should (= set-up 3))))

(ert-deftest sql-sqls-set-up-ignores-local-settings ()
  "`lsp-sqls' is loaded in the first SQL buffer, with its local variables."
  (skip-unless (locate-library "lsp-sqls"))
  (require 'lsp-mode)
  (require 'lsp-sqls)
  (let ((lsp-sqls-workspace-config-path "workspace")
        (sql-lsp-sqls-workspace-config-path 'root)
        sql-mode-hook sql-interactive-mode-hook)
    (cl-letf (((symbol-function 'spacemacs//sql-setup-sqls) #'ignore))
      (with-temp-buffer
        (setq-local lsp-sqls-workspace-config-path "local"
                    sql-lsp-sqls-workspace-config-path nil)
        (sql/init-sql)
        (should (equal lsp-sqls-workspace-config-path "local")))
      (should (equal lsp-sqls-workspace-config-path "root")))))

;; Like sqls, the server keeps the first configuration.
(defconst sql-test--fake-sqls "
import json, sys
config = None
def send(message):
    data = json.dumps(dict(message, jsonrpc='2.0')).encode()
    sys.stdout.buffer.write(b'Content-Length: %d\\r\\n\\r\\n' % len(data) + data)
    sys.stdout.buffer.flush()
while True:
    length = 0
    while (line := sys.stdin.buffer.readline()).strip():
        if line.lower().startswith(b'content-length:'):
            length = int(line.split(b':')[1])
    if not line:
        break
    message = json.loads(sys.stdin.buffer.read(length))
    if message['method'] == 'workspace/didChangeConfiguration' and not config:
        config = message['params']['settings']['db']
    elif 'id' in message:
        send({'id': message['id'], 'result':
              {'capabilities': {}} if message['method'] == 'initialize' else config or 'none'})
")

(ert-deftest sql-each-project-uses-its-own-connection ()
  (skip-unless (and (locate-library "lsp-sqls") (executable-find "python3")))
  (require 'lsp-mode)
  (defvar lsp--session)
  (defvar lsp-auto-configure)
  (defvar lsp-auto-guess-root)
  (defvar lsp-clients)
  (defvar lsp-enabled-clients)
  (defvar lsp-session-file)
  (defvar lsp-sqls-server)
  (dolist (path '(workspace root))
    (let* ((root (file-name-as-directory (file-truename (make-temp-file "sql-test" t))))
           (default-directory root)
           (sql-lsp-sqls-workspace-config-path path)
           (lsp-session-file (concat root "session"))
           (lsp-clients (make-hash-table :test 'eql))
           (lsp-enabled-clients '(sqls))
           (projects (mapcar (lambda (name) (concat root name)) '("one" "two" "three")))
           (lsp--session (make-lsp-session :folders projects))
           (lsp-auto-guess-root nil)
           (lsp-auto-configure nil)
           (lsp-restart 'ignore)
           (server (concat root "sqls"))
           (sql-mode-hook nil)
           (sql-interactive-mode-hook nil)
           buffers)
      (unwind-protect
          (progn
            (write-region (concat "#!/usr/bin/env python3" sql-test--fake-sqls)
                          nil server)
            (set-file-modes server #o755)
            ;; The session was saved while all projects shared one server.
            (puthash 'sqls (copy-sequence projects)
                     (lsp-session-server-id->folders lsp--session))
            (sql/init-sql)
            (load "lsp-sqls" nil t)
            (setq lsp-sqls-server server)
            (dolist (project projects)
              (make-directory (concat project "/.sqls") t)
              (unless (string-suffix-p "three" project)
                (write-region (format "{\"db\": \"%s\"}" (file-name-base project))
                              nil (concat project "/.sqls/config.json")))
              (write-region "select 1;\n" nil (concat project "/a.sql"))
              ;; Opens the next file before the server of this one is ready.
              (push (find-file-noselect (concat project "/a.sql")) buffers)
              (set-buffer (car buffers))
              (sql-mode)
              (setq default-directory root) ; as after M-x cd
              (lsp))
            ;; Closed before its server is ready, and opened again below.
            (let ((buffer (nth 1 buffers)))
              (set-buffer (car buffers))
              (kill-buffer buffer))
            (with-timeout (20 (error "The servers did not start"))
              (while (cl-notevery (lambda (workspace)
                                    (eq 'initialized (lsp--workspace-status workspace)))
                                  (lsp--session-workspaces lsp--session))
                (accept-process-output nil 0.05)))
            (setf (nth 1 buffers) (find-file-noselect (concat (nth 1 projects) "/a.sql")))
            (with-current-buffer (nth 1 buffers) (sql-mode) (lsp))
            (should (equal (mapcar (lambda (buffer)
                                     (with-current-buffer buffer
                                       (lsp-request "workspace/executeCommand"
                                                    '(:command "showTables"))))
                                   (reverse buffers))
                           '("one" "two" "none"))))
        (dolist (workspace (lsp--session-workspaces lsp--session))
          (let ((process (lsp--workspace-cmd-proc workspace)))
            (set-process-sentinel process #'ignore)
            (delete-process process)))
        (dolist (buffer buffers)
          (with-current-buffer buffer
            (set-buffer-modified-p nil)
            (let (kill-buffer-hook) (kill-buffer))))
        (delete-directory root t)))))

(ert-deftest sql-org-blocks-use-the-project-of-their-file ()
  (skip-unless (locate-library "lsp-sqls"))
  (require 'lsp-mode)
  (require 'lsp-sqls)
  (let ((lsp--cur-workspace
         (make-lsp--workspace
          :root "/b" :buffers (list (list :buffer (current-buffer)
                                          :buffer-file-name "/b/sub/a.sql"))))
        (default-directory "/a/"))
    (dolist (expected '(("workspace" . "/b/sub/") ("root" . "/b/")))
      (let ((lsp-sqls-workspace-config-path (car expected)))
        (should (equal (spacemacs//sql-sqls-configure-in-project
                        (lambda () default-directory))
                       (cdr expected)))))))

(ert-deftest sql-org-blocks-use-the-settings-of-the-org-buffer ()
  (skip-unless (locate-library "lsp-sqls"))
  (require 'lsp-mode)
  (require 'lsp-sqls)
  (let ((lsp-sqls-workspace-config-path "root")
        (lsp-sqls-connections nil))
    (with-temp-buffer
      (setq-local lsp-sqls-connections '(org)
                  lsp-sqls-workspace-config-path "workspace")
      (let ((lsp--cur-workspace
             (make-lsp--workspace
              :root "/b" :buffers (list (list :buffer (current-buffer)
                                              :buffer-file-name "/b/sub/a.sql")))))
        (with-temp-buffer
          (should (equal (spacemacs//sql-sqls-configure-in-project
                          (lambda () (list lsp-sqls-connections default-directory)))
                         '((org) "/b/sub/"))))))))

(ert-deftest sql-sqls-settings-are-those-of-the-starting-buffer ()
  (skip-unless (locate-library "lsp-sqls"))
  (require 'lsp-mode)
  (require 'lsp-sqls)
  (let ((lsp-sqls-workspace-config-path "root")
        (lsp-sqls-connections nil)
        (starting (generate-new-buffer "a.sql")))
    (cl-flet ((settings ()
                (with-temp-buffer       ; a buffer of another project
                  (setq-local lsp-sqls-connections '(other)
                              lsp-sqls-workspace-config-path nil)
                  (let ((lsp--cur-workspace
                         (make-lsp--workspace :root "/b" :buffers (list starting))))
                    (spacemacs//sql-sqls-configure-in-project
                     (lambda ()
                       (list lsp-sqls-connections lsp-sqls-workspace-config-path)))))))
      (should (equal (settings) '(nil "workspace")))
      (with-current-buffer starting
        (setq-local lsp-sqls-connections '(own)
                    lsp-sqls-workspace-config-path nil))
      (should (equal (settings) '((own) nil)))
      (kill-buffer starting)
      (should (equal (settings) '(nil "workspace"))))))

;;; SQLi

(ert-deftest sql-send-commands-focus-the-repl-only-when-asked ()
  ;; "sb" is the command of sql.el, which follows this variable.
  (setq sql-pop-to-buffer-after-send-region t)
  (let ((keys (sql-test--bind-keys 'company-sql))
        (sqli (generate-new-buffer "*sql-test-sqli*"))
        sent)
    (unwind-protect
        (cl-letf (((symbol-function 'sql-buffer-live-p) #'always)
                  ((symbol-function 'comint-set-process-mark) #'ignore)
                  ((symbol-function 'sql-input-sender)
                   (lambda (_ string) (push string sent))))
          (pcase-dolist (`(,stay ,focus ,text)
                         '(("sb" "sB" "select 1;\n\nselect 2;\n")
                           ("sf" "sF" "select 1;")
                           ("sr" "sR" "select 1;")))
            (dolist (key (list stay focus))
              (let ((command (cdr (assoc key keys))))
                (save-window-excursion
                  (with-temp-buffer
                    (switch-to-buffer (current-buffer))
                    (let ((sql-mode-hook nil)) (sql-mode))
                    (insert "select 1;\n\nselect 2;\n")
                    (goto-char (point-min))
                    (set-mark 10)
                    (setq-local sql-buffer (buffer-name sqli))
                    (setq sent nil)
                    (with-current-buffer sqli (setq-local evil-state 'normal))
                    (let ((source (current-buffer)))
                      (call-interactively command)
                      (should (equal (mapcar #'string-trim sent)
                                     (list (string-trim text))))
                      (should (eq (window-buffer)
                                  (if (equal key focus) sqli source)))
                      (should (eq (buffer-local-value 'evil-state sqli)
                                  (if (equal key focus) 'insert 'normal))))))))))
      (kill-buffer sqli))))

(ert-deftest sql-send-string-focuses-the-repl-only-when-asked ()
  (let ((keys (sql-test--bind-keys 'company-sql)))
    (dolist (expected '(("sq" . nil) ("sQ" . t)))
      (with-temp-buffer
        (let ((focus 'unknown))
          (cl-letf (((symbol-function 'sql-send-string)
                     (lambda (&rest _)
                       (interactive)
                       (setq focus sql-pop-to-buffer-after-send-region))))
            (call-interactively (cdr (assoc (car expected) keys))))
          (should (eq focus (cdr expected)))
          (should (eq (eq evil-state 'insert) (cdr expected))))))))

(ert-deftest sql-results-are-not-wrapped ()
  (let (sql-mode-hook sql-interactive-mode-hook)
    (sql/init-sql)
    (with-temp-buffer
      (setq truncate-lines nil)
      (run-hooks 'sql-interactive-mode-hook)
      (should truncate-lines))))

(ert-deftest sql-start-offers-the-products-with-a-program ()
  (let (offered product started)
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt table pred &rest _)
                 (setq offered (all-completions "" table pred))
                 "Postgres"))
              ((symbol-function 'sql-set-product)
               (lambda (value) (setq product value)))
              ((symbol-function 'sql-product-interactive)
               (lambda (&rest _) (setq started t))))
      (call-interactively #'spacemacs/sql-start)
      (should (eq product 'postgres))
      (should started)
      (should (member "SQLite" offered))
      ;; ANSI is a dialect, there is no program to run.
      (should-not (member "ANSI" offered))
      ;; All dialects can be chosen for highlighting.
      (call-interactively #'spacemacs/sql-highlight)
      (should (member "ANSI" offered)))))

;;; Formatting and capitalization

(add-to-list 'load-path (concat sql-test--root "layers/+lang/sql/local/sqlfmt"))

(ert-deftest sql-sqlfmt-replaces-only-what-it-formats ()
  (should-not (featurep 'sqlfmt))
  (setq sql-test--keys nil)
  (sql/init-sqlfmt)
  (should (commandp (cdr (assoc "=r" (sql-test--keys 'sql-mode)))))
  (let* ((format-buffer (cdr (assoc "==" (sql-test--keys 'sql-mode))))
         (dir (make-temp-file "sql-utest-" t))
         (sqlfmt-executable (expand-file-name "sqlfmt" dir))
         (sqlfmt-options '("--use-spaces")))
    (unwind-protect
        (progn
          (write-region (concat "#!/bin/sh\n[ \"$1\" = --use-spaces ] || exit 2\n"
                                "grep -q broken && exit 1\necho FORMATTED\n")
                        nil sqlfmt-executable nil 'quiet)
          (set-file-modes sqlfmt-executable #o755)
          (with-temp-buffer
            (insert "one\ntwo\n")
            ;; The first use loads the package.
            (call-interactively format-buffer)
            (should (equal (buffer-string) "FORMATTED\n"))
            (erase-buffer)
            (insert "one\ntwo\nthree\n")
            (let ((transient-mark-mode t))
              (goto-char 5)
              (set-mark 9)
              (activate-mark)
              (call-interactively #'sqlfmt-region))
            (should (equal (buffer-string) "one\nFORMATTED\nthree\n"))
            ;; A failure leaves the text alone.
            (erase-buffer)
            (insert "broken\n")
            (should-error (sqlfmt-buffer))
            (should (equal (buffer-string) "broken\n"))))
      (when (get-buffer "*sqlfmt*") (kill-buffer "*sqlfmt*"))
      (delete-directory dir t))))

(ert-deftest sql-keywords-are-capitalized-while-typing ()
  (require 'sqlup-mode)
  (let (sql-mode-hook
        sql-interactive-mode-hook
        (sql-capitalize-keywords-disable-interactive t)
        (sqlup-blacklist nil))
    (sql/init-sqlup-mode)
    (should-not sql-interactive-mode-hook)
    (save-window-excursion
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        (sql-mode)
        (execute-kbd-macro "select name from t; ")
        ;; "name" is in `sql-capitalize-keywords-blacklist'.
        (should (equal (buffer-string) "SELECT name FROM t; "))))
    (let ((sql-capitalize-keywords-disable-interactive nil))
      (sql/init-sqlup-mode))
    (should (equal sql-interactive-mode-hook '(sqlup-mode)))))

;;; sql-utest.el ends here
