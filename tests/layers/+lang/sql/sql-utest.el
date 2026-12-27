;;; sql-utest.el --- Unit tests for the SQL layer -*- lexical-binding: t; -*-

;; Needs a batch Emacs started with -Q, with `use-package' and `sqlup-mode' on
;; `load-path'.  The test of the indentation needs `sql-indent' and is skipped
;; without it.  The fake sqlfmt needs `/bin/sh'.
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

(ert-deftest sql-sqls-workspace-config-path-is-passed-to-the-server ()
  (defvar lsp-sqls-workspace-config-path)
  (let (sql-mode-hook sql-interactive-mode-hook lsp-sqls-workspace-config-path)
    (dolist (expected '((workspace . "workspace") (root . "root") (nil . nil)))
      (let ((sql-lsp-sqls-workspace-config-path (car expected)))
        (sql/init-sql))
      (should (equal lsp-sqls-workspace-config-path (cdr expected))))))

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
