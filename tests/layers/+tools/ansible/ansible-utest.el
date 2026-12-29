;;; ansible-utest.el --- Unit tests for the Ansible layer -*- lexical-binding: t; -*-

;; Runs in a started Spacemacs, see init.el.
(require 'cl-lib)
(require 'ert)

(defvar yaml-mode-local-vars-hook nil)

(defmacro ansible-test--with-file (name &rest body)
  "Visit a new file NAME, which may have directories, and run BODY in it."
  (declare (indent 1))
  `(let ((root (make-temp-file "ansible-utest" t)))
     (unwind-protect
         (save-window-excursion
           (let ((file (expand-file-name ,name root)))
             (make-directory (file-name-directory file) t)
             (find-file file))
           (unwind-protect (progn ,@body)
             (kill-buffer)))
       (delete-directory root t))))

(ert-deftest ansible-enables-in-playbooks-directory ()
  (dolist (case '(("/x/ansible/dns/playbooks/deploy.yml" . t)
                  ("/x/playbooks/deploy.yaml" . t)
                  ("/x/roles/r/tasks/main.yml" . t)
                  ("/x/roles/r/molecule/default/converge.yml" . t)
                  ("/x/ansible_collections/ns/col/extensions/molecule/default/verify.yml" . t)
                  ("/x/ansible_collections/ns/col/playbooks/deploy.yml" . t)
                  ("/x/tasks/install/debian.yml" . t)
                  ("/x/handlers/restart.yml" . t)
                  ("/x/vars/debian.yml" . t)
                  ("/x/defaults/ports.yml" . t)
                  ("/x/meta/argument_specs.yml" . t)
                  ("/x/group_vars/all/vault.yml" . t)
                  ("/x/host_vars/web1.yml" . t)
                  ("/x/roles/requirements.yml" . t)
                  ("/x/site.yml" . t)
                  ("/x/main.yml" . t)
                  ("/x/website.yml" . nil)
                  ("/x/tasks/notes.txt" . nil)
                  ("/x/docs/molecule.yml" . nil)
                  ("/x/k8s/playbooks.yml" . nil)))
    (let ((buffer-file-name (car case)))
      (should (eq (cdr case) (and (spacemacs//ansible-should-enable?) t))))))

;; The layer used to decrypt vault files when they were opened, and erased them.
(ert-deftest ansible-vault-file-stays-as-it-is ()
  (let* ((dir (make-temp-file "ansible-utest" t))
         (file (expand-file-name "group_vars/v.yml" dir))
         (encrypted "$ANSIBLE_VAULT;1.1;AES256\n6162\n")
         (yaml-mode-local-vars-hook
          (cons 'spacemacs/ansible-auto-decrypt-encrypt-vault yaml-mode-local-vars-hook))
         decrypted)
    (unwind-protect
        (cl-letf (((symbol-function 'spacemacs/ansible-auto-decrypt-encrypt-vault)
                   (lambda () (setq decrypted t))))
          (make-directory (file-name-directory file))
          (write-region encrypted nil file nil 'quiet)
          ;; Loading the layer again also removes the hook of the old version.
          (ansible/init-ansible)
          (with-current-buffer (find-file-noselect file)
            (should (bound-and-true-p ansible))
            (should-not decrypted)
            (should (equal (buffer-string) encrypted))
            (goto-char (point-max))
            (insert "# end\n")
            (save-buffer)
            (kill-buffer))
          (with-temp-buffer
            (insert-file-contents file)
            (should (equal (buffer-string) (concat encrypted "# end\n")))))
      (delete-directory dir t))))

(ert-deftest ansible-features-and-keys-only-in-ansible-files ()
  (ansible-test--with-file "playbooks/deploy.yml"
    (should (eq major-mode 'yaml-mode))
    (should (bound-and-true-p ansible))
    (should ansible-doc-mode)
    (should (eq (car company-backends) 'company-ansible))
    (should (eq (key-binding (kbd "M-m m h a")) 'ansible-doc)))
  (ansible-test--with-file "compose/app.yml"
    (should (eq major-mode 'yaml-mode))
    (should-not (bound-and-true-p ansible))
    (should-not (bound-and-true-p ansible-doc-mode))
    (should-not (memq 'company-ansible company-backends))
    (should-not (eq (key-binding (kbd "M-m m h a")) 'ansible-doc))))

(ert-deftest ansible-templates-and-variable-files-get-their-modes ()
  (dolist (case '(("templates/nginx.conf.j2" . jinja2-mode)
                  ("group_vars/all" . yaml-mode)
                  ("host_vars/web1" . yaml-mode)))
    (ansible-test--with-file (car case)
      (should (eq major-mode (cdr case))))))
