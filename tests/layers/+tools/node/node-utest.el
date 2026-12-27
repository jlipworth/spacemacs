;;; node-utest.el --- node layer tests -*- lexical-binding: t; -*-

;; The dotfile of this folder turns `node-add-modules-path' on.  The test of the
;; json layer covers the default, which is off.

(require 'cl-lib)
(require 'ert)

(ert-deftest node-modules-of-the-project-are-found-first ()
  (let* ((project (file-name-as-directory
                   (file-truename (make-temp-file "node-test-" t))))
         (bin (expand-file-name "node_modules/.bin" project))
         (file (expand-file-name "src/a.json" project)))
    (unwind-protect
        (progn
          (make-directory bin t)
          (make-directory (file-name-directory file))
          (write-region "{}" nil file)
          ;; npm answers with the folder of the project of the buffer.
          (cl-letf (((symbol-function 'shell-command-to-string)
                     (lambda (_command)
                       (concat (expand-file-name
                                "node_modules/.bin"
                                (locate-dominating-file default-directory
                                                        "node_modules"))
                               "\n"))))
            (with-current-buffer (find-file-noselect file)
              (unwind-protect
                  (progn
                    (should (local-variable-p 'exec-path))
                    (should (equal (car exec-path) bin)))
                (kill-buffer))))
          ;; Other buffers keep their path.
          (should-not (member bin (default-value 'exec-path))))
      (delete-directory project t))))
