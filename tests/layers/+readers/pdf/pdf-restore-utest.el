;;; pdf-restore-utest.el --- PDF page persistence tests -*- lexical-binding: t; -*-

;; Run in isolated batch Emacs with use-package, pdf-tools and pdf-view-restore.
(require 'cl-lib)
(require 'ert)
(require 'use-package)
(require 'pdf-tools)
(require 'pdf-view-restore)

(let ((layer (expand-file-name "../../../../layers/+readers/pdf/"
                               (file-name-directory load-file-name))))
  (load (expand-file-name "funcs.el" layer) nil t)
  (load (expand-file-name "packages.el" layer) nil t))
(pdf/init-pdf-view-restore)

(defmacro pdf-test--with-view (&rest body)
  "Use real page hooks and storage without rendering or starting epdfinfo."
  (declare (indent 0))
  `(let* ((dir (file-name-as-directory (make-temp-file "pdf-test-" t)))
          (pdf-view-restore-filename ".pdf-view-restore")
          (use-file-base-name-flag t))
     (unwind-protect
         (with-temp-buffer
           (setq default-directory dir
                 buffer-file-name (expand-file-name "paper.pdf" dir)
                 major-mode 'pdf-view-mode)
           (image-mode-setup-winprops)
           (setf (pdf-view-current-page t) 1)
           (cl-letf (((symbol-function 'pdf-cache-number-of-pages) (lambda () 3)))
             ,@body))
       (delete-directory dir t))))

(ert-deftest pdf-restore-checks-saved-page ()
  (dolist (page '(2 4 -1 0 "2" nil))
    (pdf-test--with-view
      (pdf-view-restore-set-page page)
      (pdf-view-restore-mode 1)
      (should (= (pdf-view-current-page) (if (eq page 2) 2 1)))
      (should-not spacemacs--pdf-restore-timer))))

(ert-deftest pdf-restore-skips-unnamed-pdfs ()
  (pdf-test--with-view
    (setq buffer-file-name nil)
    (pdf-view-restore-mode 1)
    (pdf-view-goto-page 2 t)
    (should-not spacemacs--pdf-restore-timer)
    (should-not (file-exists-p pdf-view-restore-filename))))

(ert-deftest pdf-restore-coalesces-page-turns-in-the-originating-buffer ()
  (pdf-test--with-view
    (let ((pdf-view-restore-filename (expand-file-name "custom" dir))
          (use-file-base-name-flag nil))
      (pdf-view-restore-mode 1)
      (pdf-view-goto-page 2 t)
      (let ((timer spacemacs--pdf-restore-timer)
            (owner (current-buffer)))
        (should (timerp timer))
        (pdf-view-goto-page 3 t)
        (pdf-view-restore-mode 1)
        (should (= (pdf-view-restore-get-page) 3))
        (should (eq timer spacemacs--pdf-restore-timer))
        (should-not (file-exists-p pdf-view-restore-filename))
        (with-temp-buffer (spacemacs//pdf-restore-flush owner))
        (should-not (memq timer timer-idle-list))
        (should-not spacemacs--pdf-restore-position)
        (should (equal (pdf-view-restore-unserialize)
                       (list (cons buffer-file-name 3))))))))

(ert-deftest pdf-restore-disable-flushes-and-stops-saving ()
  (pdf-test--with-view
    (pdf-view-restore-mode 1)
    (pdf-view-goto-page 2 t)
    (pdf-view-restore-mode -1)
    (pdf-view-goto-page 3 t)
    (should (= (pdf-view-restore-get-page) 2))
    (should-not spacemacs--pdf-restore-timer)
    (pdf-view-restore-mode 1)
    (should (= (pdf-view-current-page) 2))))

(ert-deftest pdf-restore-flushes-on-teardown ()
  (dolist (hook '(kill-buffer-hook change-major-mode-hook kill-emacs-hook))
    (pdf-test--with-view
      (pdf-view-restore-mode 1)
      (pdf-view-goto-page 2 t)
      (if (eq hook 'kill-emacs-hook)
          (spacemacs//pdf-restore-flush-all)
        (run-hooks hook))
      (should (= (pdf-view-restore-get-page) 2))
      (should-not spacemacs--pdf-restore-timer))))

(ert-deftest pdf-restore-does-not-save-a-position-under-a-new-name ()
  (pdf-test--with-view
    (pdf-view-restore-mode 1)
    (pdf-view-goto-page 2 t)
    (setq buffer-file-name (expand-file-name "other.pdf" dir))
    (run-hooks 'after-set-visited-file-name-hook)
    (should-not spacemacs--pdf-restore-timer)
    (should-not (file-exists-p pdf-view-restore-filename))
    (pdf-view-goto-page 3 t)
    (spacemacs//pdf-restore-flush)
    (should (equal (pdf-view-restore-unserialize) '(("other" . 3))))))

(ert-deftest pdf-restore-shrinking-document-keeps-valid-windows ()
  (pdf-test--with-view
    (pdf-view-restore-mode 1)
    (pdf-view-goto-page 3 t)
    (setq image-mode-winprops-alist
          (copy-tree '((t (page . 1)) (left (page . 3)) (right (page . 2)))))
    (cl-letf (((symbol-function 'pdf-cache-number-of-pages) (lambda () 2)))
      (spacemacs//pdf-clamp-pages-after-revert)
      (should (equal image-mode-winprops-alist
                     '((t (page . 1)) (left (page . 2)) (right (page . 2)))))
      (spacemacs//pdf-restore-flush)
      (should (= (pdf-view-restore-get-page) 2)))))

(ert-deftest pdf-restore-shrinking-document-corrects-a-flushed-page ()
  (pdf-test--with-view
    (pdf-view-restore-mode 1)
    (pdf-view-goto-page 3 t)
    (spacemacs//pdf-restore-flush)
    (should (= 3 (pdf-view-restore-get-page)))
    (cl-letf (((symbol-function 'pdf-cache-number-of-pages) (lambda () 2)))
      (spacemacs//pdf-clamp-pages-after-revert)
      (should (timerp spacemacs--pdf-restore-timer))
      (spacemacs//pdf-restore-flush)
      (should (= 2 (pdf-view-restore-get-page))))))

(ert-deftest pdf-restore-first-page-revert-skips-page-count-query ()
  (pdf-test--with-view
    (let ((queries 0))
      (cl-letf (((symbol-function 'pdf-cache-number-of-pages)
                 (lambda () (cl-incf queries))))
        (spacemacs//pdf-clamp-pages-after-revert)
        (should (zerop queries))))))

;;; pdf-restore-utest.el ends here
