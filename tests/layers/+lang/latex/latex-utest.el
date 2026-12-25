;;; latex-utest.el --- Unit tests for the LaTeX layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with AUCTeX on `load-path'.
(require 'cl-lib)
(require 'ert)
(require 'tex)
(require 'latex)

(defvar latex-test--recorded-company-backends nil)

(defmacro spacemacs|add-company-backends (&rest props)
  `(push ',props latex-test--recorded-company-backends))

(defmacro spacemacs|define-jump-handlers (mode)
  `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) nil))

(unless (fboundp 'configuration-layer/layer-used-p)
  (defun configuration-layer/layer-used-p (_layer) nil))

(unless (fboundp 'configuration-layer/package-used-p)
  (defun configuration-layer/package-used-p (_pkg) t))

(defconst latex-test--layer-dir
  (expand-file-name "../../../../layers/+lang/latex/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(load (expand-file-name "config.el" latex-test--layer-dir) nil t)
(load (expand-file-name "funcs.el" latex-test--layer-dir) nil t)

(defvar lsp-auto-configure)
(defvar lsp-client-packages)

(ert-deftest latex-backend-defers-the-standard-client-and-skips-unnamed-buffers ()
  (with-temp-buffer
    (let ((latex-backend 'lsp)
          (lsp-auto-configure t)
          (lsp-client-packages '(lsp-latex))
          requested)
      (cl-letf (((symbol-function 'require) (lambda (lib &rest _) (push lib requested)))
                ((symbol-function 'lsp-deferred) (lambda () (push 'start requested))))
        (spacemacs//latex-setup-backend)
        (should-not requested)
        (setq buffer-file-name "/test.tex")
        (spacemacs//latex-setup-backend)
        (should (equal requested '(start lsp-mode)))
        (setq lsp-client-packages nil requested nil)
        (spacemacs//latex-setup-backend)
        (should (equal requested '(start lsp-latex lsp-mode)))
        (setq lsp-auto-configure nil lsp-client-packages '(lsp-latex) requested nil)
        (spacemacs//latex-setup-backend)
        (should (equal requested '(start lsp-latex lsp-mode)))
        (setq latex-backend 'company-auctex requested nil)
        (spacemacs//latex-setup-backend)
        (should-not requested)))))

(ert-deftest latex-build-prefers-native-latexmk-and-preserves-custom-commands ()
  (let ((latex-build-command "LatexMk")
        (TeX-command-list '(("LaTeXMk" "latexmk") ("LaTeX" "latex"))))
    (should (equal (spacemacs//latex-build-command) "LaTeXMk"))
    (push '("LatexMk" "custom") TeX-command-list)
    (should (equal (spacemacs//latex-build-command) "LatexMk"))
    (setq TeX-command-list '(("LaTeX" "latex")))
    (should (equal (spacemacs//latex-build-command) "LaTeX"))
    (setq latex-build-command "Bad command")
    (should-error (latex/build) :type 'user-error)))

(ert-deftest latex-build-saves-and-compiles-the-same-master ()
  (with-temp-buffer
    (LaTeX-mode)
    (setq-local buffer-file-name (expand-file-name "chapter.tex")
                TeX-master "../main")
    (let ((latex-build-command "LatexMk")
          (TeX-command-list '(("LaTeXMk" "latexmk")))
          saved)
      (cl-letf (((symbol-function 'TeX-save-document)
                 (lambda (file) (should-not TeX-save-query) (setq saved file)))
                ((symbol-function 'TeX-command)
                 (lambda (name fn confirm)
                   (should (equal name "LaTeXMk"))
                   (should (equal (funcall fn) saved))
                   (should (= confirm -1))
                   'started)))
        (should (eq (latex/build) 'started))
        (should (equal saved "../main"))))))

(ert-deftest latex-build-leaves-an-active-watcher-in-charge ()
  (require 'spacemacs-latex-build)
  (let ((latex-build-command "LaTeX")
        saved)
    (cl-letf (((symbol-function 'TeX-master-file) (lambda () "../paper"))
              ((symbol-function 'TeX-save-document) (lambda (name) (setq saved name)))
              ((symbol-function 'TeX-command) (lambda (&rest _) (ert-fail "Second build")))
              ((symbol-function 'spacemacs//latex-continuous-process) (lambda () 'busy)))
      (latex/build)
      (should (equal saved "../paper")))))

(ert-deftest latex-refresh-skips-missing-and-failed-output ()
  (let ((target (make-temp-file "latex-refresh-" nil ".pdf"))
        (compilation-in-progress '(unrelated current))
        (output (current-buffer))
        (status 12)
        refreshes)
    (unwind-protect
        (cl-letf (((symbol-function 'processp) (lambda (p) (memq p '(unrelated current))))
                  ((symbol-function 'process-buffer) (lambda (p) (and (eq p 'current) output)))
                  ((symbol-function 'process-status) (lambda (_) 'exit))
                  ((symbol-function 'process-exit-status) (lambda (_) status))
                  ((symbol-function 'TeX-revert-document-buffer)
                   (lambda (file) (push file refreshes))))
          (spacemacs//latex-refresh-output target)
          (should-not refreshes)
          (setq status 0)
          (spacemacs//latex-refresh-output target)
          (should (equal refreshes (list target)))
          (delete-file target)
          (spacemacs//latex-refresh-output target)
          (should (equal refreshes (list target))))
      (when (file-exists-p target) (delete-file target)))))

(ert-deftest latex-autofill-short-circuits-below-fill-column ()
  (with-temp-buffer
    (LaTeX-mode)
    (setq-local fill-column 70)
    (insert "\\begin{document}\nshort line ")
    (let ((env-calls 0)
          (fill-calls 0))
      (cl-letf (((symbol-function 'LaTeX-backward-up-environment)
                 (lambda (&rest _) (cl-incf env-calls) nil))
                ((symbol-function 'do-auto-fill)
                 (lambda () (cl-incf fill-calls))))
        (latex//autofill))
      (should (= env-calls 0))
      (should (= fill-calls 0)))))

(ert-deftest latex-autofill-fills-in-nested-fillable-envs ()
  (with-temp-buffer
    (LaTeX-mode)
    (setq-local fill-column 40)
    (insert "\\begin{document}\n"
            "\\begin{itemize}\n"
            "\\begin{enumerate}\n"
            "\\item This is a long line that definitely exceeds forty columns here ")
    (let ((fill-calls 0))
      (cl-letf (((symbol-function 'do-auto-fill)
                 (lambda () (cl-incf fill-calls))))
        (latex//autofill))
      (should (= fill-calls 1)))))

(ert-deftest latex-autofill-inhibits-inside-nested-nofill-env ()
  (with-temp-buffer
    (LaTeX-mode)
    (setq-local fill-column 40)
    (insert "\\begin{document}\n"
            "\\begin{equation}\n"
            "\\begin{aligned}\n"
            "a + b + c + d + e + f + g + h + i + j + k + l + m + n ")
    (let ((fill-calls 0))
      (cl-letf (((symbol-function 'do-auto-fill)
                 (lambda () (cl-incf fill-calls))))
        (latex//autofill))
      (should (= fill-calls 0)))))

(ert-deftest latex-autofill-subfile-without-document-env ()
  (with-temp-buffer
    (LaTeX-mode)
    (setq-local fill-column 40)
    (insert "\\begin{itemize}\n"
            "\\item Long subfile line exceeding forty columns without begin document ")
    (let ((fill-calls 0))
      (cl-letf (((symbol-function 'do-auto-fill)
                 (lambda () (cl-incf fill-calls))))
        (latex//autofill))
      (should (= fill-calls 1)))
    (let ((latex-nofill-env '("document"))
          (fill-calls 0))
      (cl-letf (((symbol-function 'do-auto-fill)
                 (lambda () (cl-incf fill-calls))))
        (latex//autofill))
      (should (= fill-calls 0)))))

(ert-deftest latex-auto-fill-mode-toggles-on-and-off ()
  (with-temp-buffer
    (LaTeX-mode)
    (should-not auto-fill-function)
    ;; Hook-style call (no arg) enables it.
    (latex/auto-fill-mode)
    (should (eq auto-fill-function 'latex//autofill))
    ;; Interactive call toggles it off, then back on.
    (call-interactively #'latex/auto-fill-mode)
    (should-not auto-fill-function)
    (call-interactively #'latex/auto-fill-mode)
    (should (eq auto-fill-function 'latex//autofill))
    ;; Explicit negative arg disables it.
    (latex/auto-fill-mode -1)
    (should-not auto-fill-function)))

(ert-deftest latex-setup-company-omits-auctex-and-math-under-lsp ()
  (let ((latex-backend 'lsp)
        (latex-test--recorded-company-backends nil))
    (cl-letf (((symbol-function 'configuration-layer/package-used-p) (lambda (_) t)))
      (spacemacs//latex-setup-company))
    (let ((flat (flatten-tree latex-test--recorded-company-backends)))
      (should (memq 'company-capf flat))
      (should (memq 'company-reftex-labels flat))
      (should (memq 'company-reftex-citations flat))
      (should-not (memq 'company-auctex-macros flat))
      (should-not (memq 'company-math-symbols-unicode flat)))))

(ert-deftest latex-setup-company-includes-auctex-and-math-without-lsp ()
  (let ((latex-backend 'company-auctex)
        (latex-test--recorded-company-backends nil))
    (cl-letf (((symbol-function 'configuration-layer/package-used-p) (lambda (_) t)))
      (spacemacs//latex-setup-company))
    (let ((flat (flatten-tree latex-test--recorded-company-backends)))
      (should-not (memq 'company-capf flat))
      (should (memq 'company-reftex-labels flat))
      (should (memq 'company-auctex-macros flat))
      (should (memq 'company-math-symbols-unicode flat)))))

(ert-deftest latex-config-short-circuits-xetex-executable-find ()
  (let ((config-file (expand-file-name "config.el" latex-test--layer-dir))
        (probed nil))
    (let ((latex-build-engine nil))
      (makunbound 'latex-build-engine)
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'ignore)
                ((symbol-function 'executable-find)
                 (lambda (cmd &rest _)
                   (push cmd probed)
                   nil)))
        (load config-file nil t)
        (should (eq latex-build-engine 'default))
        (should-not (member "xetex" probed))))))

(ert-deftest latex-enable-evil-tex-avoids-global-text-object-pollution ()
  (let ((script (make-temp-file "latex-evil-tex-test-" nil ".el"))
        (state (make-temp-file "latex-evil-tex-state-" t))
        (funcs-file (expand-file-name "funcs.el" latex-test--layer-dir)))
    (unwind-protect
        (progn
          (with-temp-file script
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'ert)
                (require 'evil)
                (require 'tex)
                (require 'latex)
                (defmacro spacemacs|add-company-backends (&rest _) nil)
                (defun configuration-layer/package-used-p (pkg)
                  (eq pkg 'evil-surround))
                (load ,funcs-file nil t)
                (load "evil-tex-autoloads" nil t)
                (should-not (featurep 'evil-surround))
                (should-not (featurep 'evil-tex))
                (with-temp-buffer
                  (LaTeX-mode)
                  (spacemacs//latex-enable-evil-tex)
                  (should (featurep 'evil-surround))
                  (should (featurep 'evil-tex))
                  (should evil-tex-mode)
                  ;; Global Evil text-object map must not be polluted by evil-tex.
                  (should-not (eq (lookup-key evil-inner-text-objects-map "e")
                                  'evil-tex-inner-env))
                  (should (eq (lookup-key evil-tex-inner-text-objects-map "e")
                              'evil-tex-inner-env))))
             (current-buffer)))
          (with-temp-buffer
            (let ((status (call-process
                           (expand-file-name invocation-name invocation-directory)
                           nil t nil "-Q" "--batch" "-l" script)))
              (ert-info ((buffer-string))
                (should (eql status 0))))))
      (delete-file script)
      (delete-directory state t))))
