;;; sql-utest.el --- Unit tests for the SQL layer -*- lexical-binding: t; -*-

;; Needs only a batch Emacs started with -Q.  The test of the indentation needs
;; `sql-indent' on `load-path' and is skipped without it.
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

;;; sql-utest.el ends here
