;;; nginx-utest.el --- Unit tests for the nginx layer -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(ert-deftest nginx-configuration-files-open-in-nginx-mode-and-indent ()
  (let* ((root (make-temp-file "nginx-utest" t))
         (open (lambda (name)
                 (let ((file (expand-file-name name root)))
                   (make-directory (file-name-directory file) t)
                   (find-file-noselect file)))))
    (unwind-protect
        (progn
          (dolist (name '("nginx.conf" "nginx/sites/example.conf"))
            (with-current-buffer (funcall open name)
              (should (eq major-mode 'nginx-mode))
              (insert "server {\nlisten 80;\n}\n")
              (let ((inhibit-message t))
                (indent-region (point-min) (point-max)))
              (should (string-match-p "\\`server {\n[ \t]+listen 80;\n}\n\\'"
                                      (buffer-string)))
              (set-buffer-modified-p nil)
              (kill-buffer)))
          (with-current-buffer (funcall open "other.conf")
            (should-not (eq major-mode 'nginx-mode))
            (kill-buffer)))
      (delete-directory root t))))

;;; nginx-utest.el ends here
