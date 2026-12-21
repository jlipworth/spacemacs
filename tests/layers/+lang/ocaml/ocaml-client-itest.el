;;; ocaml-client-itest.el --- Optional live ocamllsp tests -*- lexical-binding: t; -*-

(require 'ert-x)

(defun ocaml-client--connect ()
  "Connect the selected client without waiting for an interactive display."
  (pcase ocaml-backend
    ('lsp (unless (bound-and-true-p lsp-managed-mode) (lsp)))
    ('eglot
     (require 'eglot)
     (unless (eglot-managed-p) (call-interactively #'eglot))))
  (with-timeout (15 (ert-fail "Timed out waiting for ocamllsp"))
    (while (not (or (bound-and-true-p lsp-managed-mode)
                    (and (fboundp 'eglot-managed-p) (eglot-managed-p))))
      (accept-process-output nil 0.1))))

(defun ocaml-client--disconnect-eglot ()
  "Shut down only the test project's Eglot server."
  (when-let* (((fboundp 'eglot-current-server)) (server (eglot-current-server)))
    (if (>= emacs-major-version 31)
        (eglot-shutdown server)
      ;; Older bundled Eglot sends null parameters for shutdown.
      ;; ocamllsp 1.27 expects omitted parameters or an empty array.
      (setf (eglot--shutdown-requested server) t)
      (unwind-protect
          (progn
            (jsonrpc-request server :shutdown [] :timeout 3)
            (jsonrpc-notify server :exit [])
            (with-timeout (2 nil)
              (while (jsonrpc-running-p server) (accept-process-output nil 0.05))))
        (jsonrpc-shutdown server)))))

(defun ocaml-client--hints ()
  "Request parameter types to verify the server received its settings."
  (let ((range '(:start (:line 0 :character 0) :end (:line 2 :character 0))))
    (if (eq ocaml-backend 'lsp)
        (lsp-request "textDocument/inlayHint"
                     (list :textDocument (lsp--text-document-identifier) :range range))
      (jsonrpc-request (eglot-current-server) :textDocument/inlayHint
                       (list :textDocument (eglot--TextDocumentIdentifier) :range range)))))

(ert-deftest ocaml-client-serves-hints-and-unsaved-signatures ()
  (should (executable-find "ocamllsp"))
  (ert-with-temp-directory root
    (let ((default-directory root) (enable-local-variables :all)
          source preview other definition)
      (with-temp-file "dune-project" (insert "(lang dune 3.0)\n"))
      (with-temp-file "dune" (insert "(library (name demo))\n"))
      (with-temp-file ".dir-locals.el"
        (insert "((nil . ((eglot-workspace-configuration . "
                "(:inlayHints (:hintFunctionParams t))))))\n"))
      (with-temp-file "support.ml" (insert "let x = 40\n"))
      (with-temp-file "demo.ml"
        (insert "let scale x = x + Support.x\nlet answer = scale 2\n"))
      (should (zerop (call-process "dune" nil nil nil "build")))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer (setq source (find-file-noselect "demo.ml")))
            (should (eq ocaml-backend (intern (getenv "OCAML_TEST_CLIENT"))))
            (should-not (bound-and-true-p merlin-mode))
            (ocaml-client--connect)
            (evil-normal-state)
            ;; Tuareg binds bare "=" for indentation. A connected client
            ;; should still own the formatting prefix in both leader maps.
            (dolist (key '("SPC m = b" "M-m m = b"))
              (should (eq (key-binding (kbd key))
                          (if (eq ocaml-backend 'lsp)
                              #'lsp-format-buffer #'eglot-format-buffer))))
            (should (memq (key-binding (kbd "SPC m r r"))
                          (if (eq ocaml-backend 'lsp)
                              '(lsp-rename) '(eglot-rename refactor-rename))))
            (with-timeout (5 (ert-fail "Missing ocamllsp parameter hints"))
              (while (zerop (length (ocaml-client--hints))) (accept-process-output nil 0.1)))
            (let* ((mode (if (eq ocaml-backend 'lsp)
                             'lsp-inlay-hints-mode 'eglot-inlay-hints-mode))
                   (enabled (symbol-value mode)))
              (execute-kbd-macro (kbd "SPC m T i"))
              (should-not (eq enabled (symbol-value mode))))
            (goto-char (point-min))
            (search-forward "Support.")
            (should (eq (key-binding (kbd "SPC m g d")) #'xref-find-definitions))
            (execute-kbd-macro (kbd "SPC m g g"))
            (setq definition (current-buffer))
            (should (file-equal-p buffer-file-name (expand-file-name "support.ml" root)))
            (ocaml-client--connect)
            (execute-kbd-macro (kbd "SPC m g b"))
            (should (eq (current-buffer) source))
            (save-window-excursion
              (let ((original (selected-window)))
                (execute-kbd-macro (kbd "SPC m g G"))
                (should (eq definition (window-buffer)))
                (should (eq source (window-buffer original)))))
            (should (bound-and-true-p company-mode))
            (should (memq 'company-capf (flatten-list company-backends)))
            (goto-char (point-min))
            (search-forward "let ")
            (if (eq ocaml-backend 'lsp) (lsp-rename "compute") (eglot-rename "compute"))
            (should (string-match-p "let compute x" (buffer-string)))
            (should (string-match-p "let answer = compute 2" (buffer-string)))
            ;; Eglot normally adopts all matching documents in a project.
            (with-temp-file "other.ml"
              (insert "(* -*- ocaml-backend: merlin; -*- *)\nlet offset = 2\n"))
            (setq other (find-file-noselect "other.ml"))
            (with-current-buffer other
              (should (bound-and-true-p merlin-mode))
              (should (bound-and-true-p company-mode))
              (should (memq 'merlin-company-backend (flatten-list company-backends)))
              (when (executable-find "ocamlmerlin")
                (goto-char (point-max))
                (let ((start (point)))
                  (unwind-protect
                      (progn
                        (insert "let probe = offs")
                        (should (member "offset" (merlin-company-backend 'candidates "offs"))))
                    (delete-region start (point-max))
                    (set-buffer-modified-p nil))))
              (should-not (bound-and-true-p lsp-managed-mode))
              (should-not (and (fboundp 'eglot-managed-p) (eglot-managed-p)))
              (should (eq (car spacemacs-jump-handlers) 'spacemacs/merlin-locate)))
            (goto-char (point-max))
            (insert "let recent = comp")
            (should (member "compute" (company-capf 'candidates "comp" "")))
            (insert "ute Support.x\n")
            (execute-kbd-macro (kbd "SPC m h i"))
            (setq preview (current-buffer))
            (should buffer-read-only)
            (should-not buffer-file-name)
            (should-not (bound-and-true-p merlin-mode))
            (should-not (bound-and-true-p lsp-managed-mode))
            (should-not (and (fboundp 'eglot-managed-p) (eglot-managed-p)))
            (should (string-match-p "val answer : int" (buffer-string)))
            (should (string-match-p "val recent : int" (buffer-string)))
            (execute-kbd-macro (kbd "q"))
            (should-not (buffer-live-p preview))
            (should (eq (window-buffer) source))
            (should-not (file-exists-p (expand-file-name "demo.mli" root))))
        (when (buffer-live-p source)
          (save-window-excursion
            (switch-to-buffer source)
            (set-buffer-modified-p nil)
            (when (eq ocaml-backend 'eglot) (ocaml-client--disconnect-eglot))))
        ;; lsp-mode shuts down when the last document closes. Closing the
        ;; server first can race with didClose on the second buffer.
        (dolist (buffer (list preview other definition source))
          (when (buffer-live-p buffer) (kill-buffer buffer)))))))

;;; ocaml-client-itest.el ends here
