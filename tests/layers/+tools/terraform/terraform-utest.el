;;; terraform-utest.el --- Unit tests for the Terraform layer -*- lexical-binding: t; -*-

;; Runs in a started Spacemacs, see init.el.  No Terraform command is run.
(require 'cl-lib)
(require 'ert)

(defmacro terraform-test--with-file (name &rest body)
  "Visit a new file NAME and run BODY in its buffer."
  (declare (indent 1))
  `(let ((dir (make-temp-file "terraform-utest" t)))
     (unwind-protect
         (save-window-excursion
           (find-file (expand-file-name ,name dir))
           (unwind-protect (progn ,@body)
             (set-buffer-modified-p nil)
             (kill-buffer)))
       (delete-directory dir t))))

(ert-deftest terraform-files-complete-with-company-terraform ()
  (let (lsp)
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (setq lsp t))))
      (dolist (name '("main.tf" "prod.tfvars"))
        (terraform-test--with-file name
          (should (eq major-mode 'terraform-mode))
          (should (memq 'company-terraform company-backends)))))
    (should-not lsp)))

(ert-deftest terraform-lsp-backend-starts-lsp-and-completes-with-capf ()
  (require 'company)
  (let ((terraform-backend 'lsp)
        (company-backends-terraform-mode-raw spacemacs-default-company-backends)
        (company-backends-terraform-mode nil)
        (lsp 0))
    (terraform/post-init-company)
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (cl-incf lsp))))
      (terraform-test--with-file "main.tf"
        (should (equal (car company-backends) 'company-capf))
        (should-not (memq 'company-terraform company-backends))))
    (should (= lsp 1))))

(ert-deftest terraform-formats-on-save-only-when-asked ()
  (terraform-test--with-file "main.tf"
    (should-not (bound-and-true-p terraform-format-on-save-mode)))
  (let ((hook (copy-sequence (bound-and-true-p terraform-mode-hook)))
        (terraform-auto-format-on-save t)
        command)
    (unwind-protect
        (progn
          (terraform/init-terraform-mode)
          (terraform-test--with-file "main.tf"
            (insert "a   =  1\n")
            (cl-letf (((symbol-function 'call-process-region)
                       (lambda (_start _end program _delete buffer _display &rest args)
                         (setq command (cons program args))
                         (with-current-buffer buffer (insert "a = 1\n"))
                         0)))
              (save-buffer))
            (should (equal command '("terraform" "fmt" "-no-color" "-")))
            (should (equal (buffer-string) "a = 1\n"))))
      (setq terraform-mode-hook hook))))

(ert-deftest terraform-backend-follows-the-lsp-layer ()
  "The lsp layer makes `lsp' the default, and `lsp' pulls in the lsp layer."
  (let ((dir (configuration-layer/get-layer-path 'terraform))
        (backend terraform-backend))
    (unwind-protect
        (dolist (used '(nil t))
          (let (declared)
            (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                       (lambda (_) used))
                      ((symbol-function 'configuration-layer/declare-layer-dependencies)
                       (lambda (layers) (setq declared layers))))
              (makunbound 'terraform-backend)
              (load (concat dir "config.el") nil t)
              (should (eq terraform-backend (if used 'lsp 'company-terraform)))
              (load (concat dir "layers.el") nil t))
            (should (equal declared (and used '(lsp))))))
      (setq terraform-backend backend))))

;;; terraform-utest.el ends here
