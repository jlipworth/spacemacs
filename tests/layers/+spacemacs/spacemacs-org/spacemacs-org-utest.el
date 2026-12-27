;;; spacemacs-org-utest.el --- spacemacs-org tests -*- lexical-binding: t; -*-

;; CI: full configuration

;; The suite of the org layer covers the rest of this layer.

(require 'cl-lib)
(require 'ert)

(defmacro org-layer-test--with-file (text &rest body)
  "Run BODY in a selected buffer visiting an Org file containing TEXT."
  (declare (indent 1))
  `(let ((file (make-temp-file "org-layer-test-" nil ".org" ,text)))
     (save-window-excursion
       (unwind-protect
           (progn
             (find-file file)
             ,@body)
         (when-let* ((buffer (find-buffer-visiting file)))
           (with-current-buffer buffer
             (set-buffer-modified-p nil)
             (kill-buffer)))
         (delete-file file)))))

(ert-deftest spacemacs-org-return-follows-a-link-in-normal-state ()
  (let ((target (make-temp-file "org-layer-target-" nil ".txt")))
    (unwind-protect
        (org-layer-test--with-file (format "[[file:%s][go]]\n" target)
          (should org-superstar-mode)
          (evil-normal-state)
          (execute-kbd-macro (kbd "RET"))
          (should (file-equal-p (buffer-file-name (window-buffer)) target)))
      (when-let* ((buffer (find-buffer-visiting target)))
        (kill-buffer buffer))
      (delete-file target))))

(ert-deftest spacemacs-org-keys-of-the-documentation-are-highlighted ()
  (org-layer-test--with-file
      "@@html:<kbd>@@ SPC f @@html:</kbd>@@\n"
    (font-lock-ensure)
    (search-forward "SPC")
    (should (memq 'font-lock-function-name-face
                  (ensure-list (get-text-property (1- (point)) 'face))))))

(ert-deftest spacemacs-org-saving-rebuilds-a-deep-table-of-contents ()
  (org-layer-test--with-file
      (concat "* Contents :TOC:\n\n* One\n** Two\n*** Three\n**** Four\n"
              "***** Five\n")
    (goto-char (point-max))
    (insert "* Added\n")
    (let ((inhibit-message t))
      (save-buffer))
    (goto-char (point-min))
    (should (search-forward "[[#added][Added]]" nil t))
    (goto-char (point-min))
    (should (search-forward "[[#five][Five]]" nil t))))

(ert-deftest spacemacs-org-only-the-documentation-is-prettified ()
  (let ((readme (expand-file-name "layers/+spacemacs/spacemacs-org/README.org"
                                  spacemacs-start-directory)))
    (dolist (pretty '(nil t))
      (let ((dotspacemacs-pretty-docs pretty))
        (save-window-excursion
          (find-file readme)
          (unwind-protect
              (should (eq (bound-and-true-p space-doc-mode) pretty))
            (kill-buffer)))
        (org-layer-test--with-file "* Mine\n"
          (should-not (bound-and-true-p space-doc-mode)))))))
