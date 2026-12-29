;;; fasd-utest.el --- Unit tests for the fasd layer -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'dired)

(load (expand-file-name "../../../../layers/+tools/fasd/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(defvar fasd-enable-initial-prompt)

(defun fasd-test--open (file layouts)
  "Open FILE; LAYOUTS is an alist of layout names and visited files.
Return the layout switched to, the layouts offered, and the different
names of which the project root was looked up."
  (let ((fasd-enable-initial-prompt nil)
        buffers switched offered asked)
    (unwind-protect
        (cl-letf* ((persps (mapcar
                            (lambda (layout)
                              (cons (car layout)
                                    (mapcar (lambda (name)
                                              (let ((buffer (generate-new-buffer "fasd-test")))
                                                (push buffer buffers)
                                                (with-current-buffer buffer
                                                  (setq buffer-file-name name
                                                        buffer-file-truename
                                                        (and name (string-replace
                                                                   "/p/a/link" "/p/b/real" name))))
                                                buffer))
                                            (cdr layout))))
                            layouts))
                   ((symbol-function 'shell-command-to-string) (lambda (_) (concat file "\n")))
                   ((symbol-function 'completing-read)
                    (lambda (prompt choices &rest _)
                      (when (string-prefix-p "Select layout" prompt)
                        (setq offered choices))
                      (car choices)))
                   ((symbol-function 'projectile-project-root)
                    (lambda (name)
                      (push name asked)
                      (and (string-match "\\`/p/[^/]+/" name) (match-string 0 name))))
                   ;; The first layout is always nil.
                   ((symbol-function 'persp-persps) (lambda () (cons nil persps)))
                   ((symbol-function 'persp-buffers) #'cdr)
                   ((symbol-function 'persp-name) #'car)
                   ((symbol-function 'persp-add-new) #'list)
                   ((symbol-function 'persp-switch) (lambda (name) (setq switched name)))
                   ((symbol-function 'find-file) #'ignore)
                   ((symbol-function 'delete-other-windows) #'ignore)
                   ((symbol-function 'run-at-time) #'ignore)
                   ((symbol-function 'spacemacs/layouts-transient-state/body) #'ignore))
          (fasd-find-file-make-persp)
          (list switched offered (delete-dups asked)))
      (dolist (buffer buffers)
        (with-current-buffer buffer (setq buffer-file-name nil))
        (kill-buffer buffer)))))

(ert-deftest fasd-opens-the-layout-of-the-project ()
  (let ((layouts '(("one" "/p/a/1.el" "/p/a/2.el")
                   ("two" nil "/p/b/src/1.el" "/p/b/src/2.el")
                   ("three" "/p/a/3.el" "/p/b/4.el"))))
    (should (equal (butlast (fasd-test--open "/p/a/x.el" (butlast layouts))) '("one" nil)))
    (should (equal (butlast (fasd-test--open "/p/b/x.el" layouts)) '("two" ("two" "three"))))
    (should (equal (butlast (fasd-test--open "/p/new/x.el" layouts)) '("new" nil)))
    (should (equal (butlast (fasd-test--open "/other/x.el" layouts)) '("x.el" nil)))))

;; The project of a link is the one of its target.
(ert-deftest fasd-finds-the-layout-of-a-linked-file ()
  (should (equal (butlast (fasd-test--open "/p/b/x.el" '(("one" "/p/a/link.el"))))
                 '("one" nil))))

;; Projectile caches the root of each name, but searches for every new one.
(ert-deftest fasd-asks-for-the-project-of-directories-not-of-files ()
  (should (equal (nth 2 (fasd-test--open "/p/b/x.el"
                                         '(("one" "/p/a/1.el" "/p/a/2.el" "/p/a/3.el")
                                           ("two" "/p/b/1.el" "/p/c/1.el"))))
                 '("/p/b/" "/p/a/" "/p/b/x.el"))))

;;; fasd-utest.el ends here
