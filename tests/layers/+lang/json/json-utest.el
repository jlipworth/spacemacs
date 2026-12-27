;;; json-utest.el --- json layer tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(defmacro json-test--in-file (name text &rest body)
  "Run BODY in a selected buffer visiting a new file NAME containing TEXT."
  (declare (indent 2))
  `(let ((dir (file-name-as-directory (make-temp-file "json-test-" t))))
     (save-window-excursion
       (unwind-protect
           (progn
             (write-region ,text nil (expand-file-name ,name dir))
             (find-file (expand-file-name ,name dir))
             ,@body)
         (dolist (buffer (buffer-list))
           (when (and (buffer-file-name buffer)
                      (file-in-directory-p (buffer-file-name buffer) dir))
             (with-current-buffer buffer
               (set-buffer-modified-p nil)
               (kill-buffer))))
         (delete-directory dir t)))))

(ert-deftest json-file-names-pick-the-mode ()
  (json-test--in-file "a.json" "{}" (should (eq major-mode 'json-mode)))
  (json-test--in-file "a.jsonc" "// c\n{}" (should (eq major-mode 'jsonc-mode))))

(ert-deftest json-keys-format-with-web-beautify-by-default ()
  (dolist (name '("a.json" "a.jsonc"))
    (json-test--in-file name "{}"
      (evil-normal-state)
      ;; Both web-beautify and json-reformat bind this key in json-mode.
      (should (eq (key-binding ",==") 'web-beautify-js))
      (should (eq (key-binding ",Th") 'spacemacs/json-navigator-dwim))
      (should (eq (key-binding ",hp") (if (equal name "a.json")
                                          'jsons-print-path
                                        'spacemacs/jsonc-print-path))))))

(ert-deftest json-commands-ignore-the-comments-of-jsonc ()
  (require 'json-navigator)
  (json-test--in-file "a.jsonc"
      "// c\n{ // version 2, \"x\"\n \"url\": \"http://a\", /* 3 src/*.js\n 4 */ \"b\": [1, 25]}\n"
    (let ((text (buffer-string)) kill-ring (inhibit-message t))
      (search-forward "25")
      (backward-char)
      (spacemacs/jsonc-print-path)
      (should (equal (car kill-ring) "[\"b\"][1]"))
      (setq-local jsons-path-printer 'jsons-print-path-jq)
      (spacemacs/jsonc-print-path)
      (should (equal (car kill-ring) ".b[1]"))
      (let (shown)
        (cl-letf (((symbol-function 'json-navigator-display-tree)
                   (lambda (json) (push json shown))))
          (spacemacs/json-navigator-dwim nil)
          (goto-char (point-min))
          (spacemacs/json-navigator-dwim '(4)))
        (should (equal shown (make-list 2 '((url . "http://a") (b . [1 25]))))))
      (should (equal (buffer-string) text)))))

(ert-deftest json-reformat-buffer-or-region ()
  (json-test--in-file "a.json" "{\"a\":1}"
    (let ((js-indent-level 3))
      (spacemacs/json-reformat-dwim nil)
      (should (equal (buffer-string) "{\n   \"a\": 1\n}"))))
  (json-test--in-file "a.json" "{\"a\":1}"
    (spacemacs/json-reformat-dwim 1)
    (should (equal (buffer-string) "{\n \"a\": 1\n}")))
  (json-test--in-file "a.json" "[{\"a\":1}]"
    (let ((js-indent-level 2)
          (transient-mark-mode t))
      (goto-char 2)
      (push-mark 9 t t)
      (spacemacs/json-reformat-dwim nil)
      (should (equal (buffer-string) "[{\n  \"a\": 1\n}]"))))
  ;; A universal argument decodes the escapes in strings.
  (dolist (case '((nil . "\"x\\ny\"") ((4) . "\"x\ny\"")))
    (json-test--in-file "a.json" "{\"a\":\"x\\ny\"}"
      (spacemacs/json-reformat-dwim (car case))
      (should (string-search (cdr case) (buffer-string))))))

(ert-deftest json-navigator-shows-buffer-or-region ()
  (let (ranges)
    (cl-letf (((symbol-function 'json-navigator-navigate-region)
               (lambda (start end) (push (list start end) ranges)))
              ((symbol-function 'json-navigator-navigate-after-point)
               (lambda () (interactive) (push 'after ranges))))
      (with-temp-buffer
        (insert "[1, [2]]")
        (let ((transient-mark-mode t))
          (spacemacs/json-navigator-dwim nil)
          (goto-char 5)
          (push-mark 8 t t)
          (spacemacs/json-navigator-dwim nil)
          (spacemacs/json-navigator-dwim '(4)))))
    (should (equal (nreverse ranges) '((1 9) (5 8) after)))))

(defun json-test--format-on-save ()
  "Change and save a JSON file, and return the formatter commands run."
  (let (commands)
    (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) "found"))
              ((symbol-function 'shell-command-on-region)
               (lambda (_start _end command &rest _) (push command commands) 0)))
      (json-test--in-file "a.json" "{}"
        (goto-char (point-max))
        (insert "\n")
        (let ((inhibit-message t))
          (save-buffer))))
    commands))

(ert-deftest json-web-beautify-formats-on-save-only-when-asked ()
  (require 'json-mode) ; else its hook cannot be bound below
  (dolist (on-save '(nil t))
    (let ((json-fmt-tool 'web-beautify)
          (json-fmt-on-save on-save)
          (json-mode-hook json-mode-hook)
          (spacemacs--web-beautify-modes spacemacs--web-beautify-modes))
      (json/pre-init-web-beautify)
      (let ((commands (json-test--format-on-save)))
        (if on-save
            (should (string-match-p "\\`js-beautify " (car commands)))
          (should-not commands))))))

(ert-deftest json-prettier-parses-as-json ()
  (require 'json-mode)
  (require 'prettier-js)
  (dolist (on-save '(nil t))
    (let ((json-fmt-tool 'prettier)
          (json-fmt-on-save on-save)
          (json-mode-hook json-mode-hook)
          (spacemacs--prettier-modes nil))
      (defvar spacemacs--prettier-modes)
      (json/pre-init-prettier-js)
      (should (equal (sort (copy-sequence spacemacs--prettier-modes)
                           #'string<)
                     '(json-mode jsonc-mode)))
      ;; Whatever the file name is.
      (dolist (name '("a.json" "a.jsonc" ".babelrc"))
        (json-test--in-file name "{}"
          (unless (derived-mode-p 'json-mode) (json-mode))
          (should (equal prettier-js-args '("--parser=json")))
          (should (eq (bound-and-true-p prettier-js-mode) on-save)))))))

(ert-deftest json-backend-starts-lsp-only-when-chosen ()
  (dolist (backend '(company-json lsp))
    (let ((json-backend backend)
          (started 0))
      (cl-letf (((symbol-function 'lsp-deferred)
                 (lambda () (cl-incf started))))
        (json-test--in-file "a.json" "{}"
          (should (= started (if (eq backend 'lsp) 1 0))))))))

;; The default is off.  `node-utest.el' turns it on.
(ert-deftest json-node-modules-are-not-run-by-default ()
  "Running the programs of a project is a security liability."
  (let (commands)
    (cl-letf (((symbol-function 'shell-command-to-string)
               (lambda (command) (push command commands) "")))
      (json-test--in-file "a.json" "{}"
        (should-not commands)))))
