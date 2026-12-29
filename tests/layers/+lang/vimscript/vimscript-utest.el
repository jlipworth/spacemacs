;;; vimscript-utest.el --- Unit tests for the vimscript layer -*- lexical-binding: t; -*-

;; Runs in a started Spacemacs, see init.el.  No language server is run.
(require 'cl-lib)
(require 'ert)

(defmacro vimscript-test--with-file (name &rest body)
  "Visit a new file NAME and run BODY in its buffer."
  (declare (indent 1))
  `(let ((dir (make-temp-file "vimscript-utest" t)))
     (unwind-protect
         (save-window-excursion
           (find-file (expand-file-name ,name dir))
           (unwind-protect (progn ,@body)
             (kill-buffer)))
       (delete-directory dir t))))

(ert-deftest vimscript-files-open-in-their-modes ()
  (dolist (case '((vimrc-mode "a.vim" ".vimrc" "_vimrc" ".gvimrc")
                  (dactyl-mode "a.penta" "a.vimp" ".pentadactylrc" "_pentadactylrc"
                               ".vimperatorrc" "_vimperatorrc")))
    (dolist (name (cdr case))
      (vimscript-test--with-file name
        (should (equal (list name major-mode) (list name (car case))))))))

(ert-deftest vimscript-buffers-have-no-number-highlighting-or-rainbow-parens ()
  (vimscript-test--with-file "a.el"
    (should highlight-numbers-mode)
    (should (bound-and-true-p rainbow-delimiters-mode)))
  (vimscript-test--with-file ".vimrc"
    (should-not (bound-and-true-p highlight-numbers-mode))
    (should-not (bound-and-true-p rainbow-delimiters-mode))
    (should (memq major-mode flycheck-global-modes))))

(ert-deftest vimscript-starts-lsp-only-with-the-lsp-backend ()
  (require 'company)
  (let ((lsp 0))
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (cl-incf lsp))))
      (vimscript-test--with-file "a.vim")
      (should (= lsp 0))
      (let ((vimscript-backend 'lsp)
            (hook (copy-sequence vimrc-mode-hook)))
        (unwind-protect
            (progn
              (vimscript/post-init-company)
              (vimscript-test--with-file "a.vim"
                ;; The package runs its mode hook twice.
                (should (> lsp 0))
                (should (equal (car company-backends) 'company-capf))))
          (setq vimrc-mode-hook hook))))))

;; The default backend is named after a package which does not exist.
(ert-deftest vimscript-completes-words-without-lsp ()
  (require 'company)
  (vimscript-test--with-file "a.vim"
    (should company-mode)
    (insert "let long_name = 1\necho long_n")
    (company-manual-begin)
    (should (member "long_name" company-candidates))
    (company-abort)))

(ert-deftest vimscript-backend-follows-the-lsp-layer ()
  "The lsp layer makes `lsp' the default, and `lsp' pulls in the lsp layer."
  (let ((dir (configuration-layer/get-layer-path 'vimscript))
        (backend vimscript-backend))
    (unwind-protect
        (dolist (used '(nil t))
          (let (declared)
            (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                       (lambda (_) used))
                      ((symbol-function 'configuration-layer/declare-layer-dependencies)
                       (lambda (layers) (setq declared layers))))
              (makunbound 'vimscript-backend)
              (load (concat dir "config.el") nil t)
              (should (eq vimscript-backend (if used 'lsp 'company-vimscript)))
              (load (concat dir "layers.el") nil t))
            (should (equal declared (and used '(lsp))))))
      (setq vimscript-backend backend))))

;;; vimscript-utest.el ends here
