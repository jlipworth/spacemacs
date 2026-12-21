;;; ocaml-navigation-ftest.el --- OCaml editing in Dune projects -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert-x)

(defun ocaml-test--require-merlin (&rest commands)
  "Skip if the test toolchain lacks Merlin or any of its COMMANDS."
  (unless (and (executable-find "ocamlmerlin") (executable-find "sh"))
    (ert-skip "Requires ocamlmerlin and sh"))
  (when commands
    (with-temp-buffer
      (call-process "ocamlmerlin" nil t nil "single" "-commands-help")
      (dolist (command commands)
        (goto-char (point-min))
        (unless (search-forward command nil t)
          (ert-skip (format "Merlin does not support %s" command)))))))

(ert-deftest ocaml-alternate-other-window-and-interface-preview ()
  (ocaml-test--require-merlin)
  (ert-with-temp-directory root
    (let* ((default-directory root)
           (intf (expand-file-name "demo.mli" root))
           source alternate preview)
      (with-temp-file "dune-project" (insert "(lang dune 2.0)\n"))
      (with-temp-file "dune" (insert "(library (name demo))\n"))
      (with-temp-file "helper.ml" (insert "let base = 40\n"))
      (with-temp-file "demo.ml" (insert "let answer = Helper.base + 2\n"))
      (with-temp-file intf (insert "val answer : int\n"))
      (should (zerop (call-process "dune" nil nil nil "build")))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer (setq source (find-file-noselect "demo.ml")))
            (let ((source-window (selected-window)))
              (call-interactively (lookup-key spacemacs-tuareg-mode-map (kbd "gA")))
              (setq alternate (current-buffer))
              (should (file-equal-p intf buffer-file-name))
              (should (eq source (window-buffer source-window)))
              (should-error (spacemacs/ocaml-preview-interface) :type 'user-error)
              (goto-char (point-max))
              (insert "(* work in progress *)")
              (select-window source-window))
            (goto-char (point-max))
            (insert "let unsaved = Helper.base\n")
            (let ((text (buffer-string)))
              (save-restriction
                (narrow-to-region (line-beginning-position 0) (point-max))
                (call-interactively (lookup-key spacemacs-tuareg-mode-map (kbd "hi")))
                (setq preview (current-buffer)))
              (should buffer-read-only)
              (should-not buffer-file-name)
              (should-not (bound-and-true-p merlin-mode))
              (should (string-match-p "val answer : int" (buffer-string)))
              (should (string-match-p "val unsaved : int" (buffer-string)))
              (execute-kbd-macro (kbd "q"))
              (should-not (buffer-live-p preview))
              (should (eq (window-buffer) source))
              ;; Keep a preview the user has explicitly edited.
              (setq preview (spacemacs/ocaml-preview-interface))
              (let ((inhibit-read-only t)) (insert "(* draft *)\n"))
              (execute-kbd-macro (kbd "q"))
              (should (eq (window-buffer) source))
              (should (buffer-live-p preview))
              (should (buffer-modified-p preview))
              (should (equal text (with-current-buffer source (buffer-string))))
              (with-current-buffer alternate
                (should (string-match-p "work in progress" (buffer-string))))
              (with-temp-buffer
                (insert-file-contents intf)
                (should (equal (buffer-string) "val answer : int\n")))))
        (dolist (buffer (list preview alternate source))
          (when (buffer-live-p buffer)
            (with-current-buffer buffer (set-buffer-modified-p nil))
            (kill-buffer buffer)))))))
