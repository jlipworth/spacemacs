;;; ansible-utest.el --- Unit tests for the Ansible layer -*- lexical-binding: t; -*-

;; Run with `emacs -Q --batch'; no packages are needed.
(require 'ert)

(dolist (file '("config.el" "funcs.el"))
  (load (expand-file-name (concat "../../../../layers/+tools/ansible/" file)
                          (file-name-directory (or load-file-name buffer-file-name)))
        nil t))

(ert-deftest ansible-enables-in-playbooks-directory ()
  (dolist (case '(("/x/ansible/dns/playbooks/deploy.yml" . t)
                  ("/x/roles/r/tasks/main.yml" . t)
                  ("/x/k8s/playbooks.yml" . nil)))
    (let ((buffer-file-name (car case)))
      (should (eq (cdr case) (and (spacemacs//ansible-should-enable?) t))))))
