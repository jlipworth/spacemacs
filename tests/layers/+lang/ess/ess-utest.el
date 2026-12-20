;;; ess-utest.el --- Unit tests for the ESS (R) layer -*- lexical-binding: t; -*-

;; Run in an isolated batch Emacs with ESS on `load-path'.
(require 'cl-lib)
(require 'ert)

(defconst ess-test--layer-dir
  (expand-file-name "../../../../layers/+lang/ess/"
                    (file-name-directory (or load-file-name buffer-file-name))))

(defun ess-test--run-isolated (form)
  "Run FORM in a fresh isolated `emacs -Q --batch' process with `load-path'."
  (let ((script (make-temp-file "ess-utest-" nil ".el"))
        (state (make-temp-file "ess-utest-state-" t)))
    (unwind-protect
        (progn
          (with-temp-file script
            (insert ";;; -*- lexical-binding: t; -*-\n")
            (prin1
             `(progn
                (setq load-path ',load-path
                      user-emacs-directory ,(file-name-as-directory state)
                      temporary-file-directory ,(file-name-as-directory state)
                      native-comp-jit-compilation nil)
                (require 'cl-lib)
                (require 'ert)
                (require 'use-package)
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

(ert-deftest ess-init-avoids-ess-site-double-load-and-binds-maps ()
  (ess-test--run-isolated
   `(let ((loaded-files nil)
          (registered-repls nil)
          (major-mode-bindings nil)
          (declared-prefixes nil))
      (defmacro spacemacs|define-jump-handlers (mode &rest handlers)
        `(defvar ,(intern (format "spacemacs-jump-handlers-%S" mode)) ',handlers))
      (defun configuration-layer/layer-used-p (_layer) t)
      (defun evil-set-initial-state (_mode _state) nil)
      (defun spacemacs/register-repl (feature fn &optional tag)
        (push (list feature fn tag) registered-repls))
      (defun spacemacs/declare-prefix-for-mode (mode prefix name)
        (push (list mode prefix name) declared-prefixes))
      (defun spacemacs/set-leader-keys-for-major-mode (mode &rest bindings)
        (push (cons mode bindings) major-mode-bindings))
      (add-hook 'after-load-functions
                (lambda (file) (push (file-name-base file) loaded-files)))
      (load ,(expand-file-name "config.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "funcs.el" ess-test--layer-dir) nil t)
      (load ,(expand-file-name "packages.el" ess-test--layer-dir) nil t)
      (setq ess-assign-key "\M--")
      (ess/init-ess)
      (should-not (featurep 'ess))
      (should-not ess-use-toolbar)
      (should (equal (car registered-repls)
                     '(ess-r-mode spacemacs/ess-start-repl "ess")))
      ;; Loading `ess-r-mode' must not load `ess-site' or recursively double-load.
      (require 'ess-r-mode)
      (should-not (featurep 'ess-site))
      (should-not (featurep 'ess-sas-d))
      (should-not (featurep 'ess-bugs-d))
      (should-not (featurep 'essd-els))
      (should-not (featurep 'ess-toolbar))
      (should (= 1 (cl-count "ess-r-mode" loaded-files :test #'equal)))
      (should (= 1 (cl-count "ess-mode" loaded-files :test #'equal)))
      ;; Keymaps bound via targeted `with-eval-after-load' blocks.
      (should (eq (lookup-key ess-mode-map (kbd "s-<return>")) #'ess-eval-line))
      (should (eq (lookup-key ess-r-mode-map ess-assign-key) #'ess-insert-assign))
      (should (eq (lookup-key inferior-ess-r-mode-map ess-assign-key)
                  #'ess-insert-assign))
      (should (eq (lookup-key inferior-ess-mode-map (kbd "C-j"))
                  #'comint-next-input))
      (should (eq (lookup-key inferior-ess-mode-map (kbd "C-k"))
                  #'comint-previous-input))
      (should (assq 'ess-r-mode major-mode-bindings))
      (should (assq 'inferior-ess-r-mode major-mode-bindings))
      (should-not (assq 'ess-julia-mode major-mode-bindings)))))
