;;; yasnippet-load-utest.el --- Tests for spacemacs/load-yasnippet -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with yasnippet and yasnippet-snippets on
;; `load-path'.  Each test spawns a fresh Emacs so `eval-after-load' triggers.

(require 'ert)

(defconst auto-completion-test--funcs-file
  (expand-file-name "../../../../layers/+completion/auto-completion/funcs.el"
                    (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-load-yasnippet-loads-snippet-dirs-once ()
  (let ((script (make-temp-file "yas-load-test-" nil ".el"))
        (state (make-temp-file "yas-load-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'ert)
                (defmacro spacemacs|add-toggle (&rest _) nil)
                (load ,auto-completion-test--funcs-file nil t)
                (load "yasnippet-autoloads" nil t)
                (load "yasnippet-snippets-autoloads" nil t)
                (should-not (featurep 'yasnippet))
                (let ((load-dir-calls 0)
                      (inhibit-message t))
                  (advice-add 'yas--load-snippet-dirs :before
                              (lambda (&rest _) (setq load-dir-calls (1+ load-dir-calls))))
                  (with-temp-buffer
                    (setq major-mode 'latex-mode)
                    (spacemacs/load-yasnippet)
                    (should yas-global-mode)
                    (should yas-minor-mode)
                    (should (member 'yasnippet-snippets-dir yas-snippet-dirs))
                    ;; `yas--load-snippet-dirs' must run once (not twice).
                    (should (= load-dir-calls 1))
                    ;; Snippets for latex-mode must actually be loaded.
                    (should (gethash 'latex-mode yas--tables))
                    (should (> (hash-table-count
                                (yas--table-hash (gethash 'latex-mode yas--tables)))
                               0))
                    ;; Calling again must not reload snippet directories.
                    (spacemacs/load-yasnippet)
                    (should (= load-dir-calls 1)))))
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))
