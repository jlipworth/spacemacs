;;; latex-figure-utest.el --- Tests for LaTeX figure insertion  -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'spacemacs-latex-figure)

(defvar yank-media--registered-handlers)
(defvar dnd-protocol-alist)

(defconst latex-figure-test--png
  (base64-decode-string
   "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))

(defmacro latex-figure-test--project (&rest body)
  "Run BODY in a chapter of a temporary, local LaTeX project."
  (declare (indent 0))
  `(let* ((tmp (make-temp-file "latex figure " t))
          (root (expand-file-name "paper/" tmp))
          (master (expand-file-name "main.tex" root))
          (image (expand-file-name "images/plot 1_a.png" root))
          (source (expand-file-name "source.png" tmp))
          (target (expand-file-name "images/output.png" root))
          (answers '("\\linewidth" "Results" "fig:results")))
     (unwind-protect
         (with-temp-buffer
           (setq default-directory (expand-file-name "chapter/" root))
           (make-directory default-directory t)
           (make-directory (file-name-directory image))
           (let ((coding-system-for-write 'no-conversion))
             (write-region latex-figure-test--png nil image nil 'silent)
             (copy-file image source))
           (LaTeX-mode)
           (cl-letf (((symbol-function 'spacemacs//latex-master-file)
                      (lambda () master))
                     ((symbol-function 'TeX-read-string)
                      (lambda (&rest _) (or (pop answers) (ert-fail "Extra prompt"))))
                     ((symbol-function 'read-file-name)
                      (lambda (&rest _) target)))
             ,@body))
       (delete-directory tmp t))))

(ert-deftest latex-figure-project-relative-with-caption ()
  (latex-figure-test--project
    (setq target image)
    (buffer-enable-undo)
    (spacemacs/latex-insert-figure)
    (should (equal (buffer-string)
                   (concat "\\begin{figure}\n"
                           "  \\centering\n"
                           "  \\includegraphics[width=\\linewidth]{images/plot 1_a.png}\n"
                           "  \\caption{Results}\n"
                           "  \\label{fig:results}\n"
                           "\\end{figure}")))
    (should-not answers)
    (undo-boundary)
    (undo)
    (should (equal (buffer-string) ""))))

(ert-deftest latex-figure-existing-float-only-inserts-graphics ()
  (latex-figure-test--project
    (dolist (environment '("figure" "figure*" "table" "subfigure" "minipage"))
      (erase-buffer)
      (insert "\\begin{" environment "}\n\\begin{center}\n")
      (setq answers '(""))
      (let ((start (point)))
        (spacemacs/latex-insert-figure image)
        (should (equal (buffer-substring start (point))
                       "\\includegraphics{images/plot 1_a.png}"))))))

(ert-deftest latex-figure-respects-indentation-and-comments ()
  (latex-figure-test--project
    (let ((LaTeX-insert-into-comments t)
          (LaTeX-indent-level 4)
          (indent-tabs-mode nil))
      (insert "% ")
      (spacemacs/latex-insert-figure image)
      (should (equal (buffer-string)
                     (concat "% \\begin{figure}\n"
                             "%     \\centering\n"
                             "%     \\includegraphics[width=\\linewidth]{images/plot 1_a.png}\n"
                             "%     \\caption{Results}\n"
                             "%     \\label{fig:results}\n"
                             "% \\end{figure}"))))))

(ert-deftest latex-figure-skips-input-method-scan-only-when-inactive ()
  (latex-figure-test--project
    (let ((TeX-math-toggle-off-input-method t)
          (current-input-method nil)
          seen)
      (cl-letf (((symbol-function 'LaTeX-insert-environment)
                 (lambda (&rest _) (push TeX-math-toggle-off-input-method seen))))
        (spacemacs/latex-insert-figure image)
        (should TeX-math-toggle-off-input-method)
        (setq answers '("" "") current-input-method "active")
        (spacemacs/latex-insert-figure image)
        (should (equal seen '(t nil)))))))

(ert-deftest latex-figure-graphicspath-stays-in-project ()
  (latex-figure-test--project
    (cl-letf (((symbol-function 'LaTeX-parse-graphicspath)
               (lambda () '("../" "missing/" "images/"))))
      (should (equal (spacemacs//latex-figure-directory master)
                     (file-name-directory image))))))

(ert-deftest latex-figure-external-copy-and-no-caption ()
  (latex-figure-test--project
    (setq answers '(".5\\textwidth" ""))
    (spacemacs/latex-insert-figure source)
    (should (file-exists-p source))
    (should (file-exists-p target))
    (should (string-search "\\includegraphics[width=.5\\textwidth]{images/output.png}"
                           (buffer-string)))
    (should-not (string-match-p "caption\\|label" (buffer-string)))))

(ert-deftest latex-figure-clipboard-scoped-and-binary ()
  (skip-unless (fboundp 'yank-media-handler))
  (require 'yank-media)
  (latex-figure-test--project
    (yank-media-handler 'text/html #'ignore)
    (let ((handlers (copy-tree yank-media--registered-handlers)))
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'image-type-available-p) (lambda (_type) t))
                ((symbol-function 'gui-get-selection)
                 (lambda (_selection type &rest _)
                   (pcase type
                     ('TARGETS [text/html image/png])
                     ('image/png latex-figure-test--png))))
                ;; Emacs 29 reads the data with this function.
                ((symbol-function 'gui-backend-get-selection)
                 (lambda (_selection type)
                   (when (eq type 'image/png) latex-figure-test--png))))
        (spacemacs/latex-insert-figure '(4)))
      (should (equal yank-media--registered-handlers handlers)))
    (should (equal (with-temp-buffer
                     (set-buffer-multibyte nil)
                     (insert-file-contents-literally target)
                     (buffer-string))
                   latex-figure-test--png))))

(ert-deftest latex-figure-no-clipboard-on-terminal ()
  (latex-figure-test--project
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
      (should-error (spacemacs/latex-insert-figure '(4)) :type 'user-error))
    (should (zerop (buffer-size)))
    (should-not (file-exists-p target))))

(ert-deftest latex-figure-invalid-clipboard-does-not-write ()
  (skip-unless (fboundp 'yank-media-handler))
  (latex-figure-test--project
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'image-type-available-p) (lambda (_type) t))
              ((symbol-function 'gui-get-selection)
               (lambda (_selection type &rest _)
                 (pcase type ('TARGETS [image/jpeg]) ('image/jpeg "plain text")))))
      (should-error (spacemacs/latex-insert-figure '(4)) :type 'user-error))
    (should (zerop (buffer-size)))
    (should-not (file-exists-p target))))

(ert-deftest latex-figure-refuses-unsafe-input-or-destination ()
  (latex-figure-test--project
    (dolist (invalid (list image (expand-file-name "outside.png" tmp)
                           (expand-file-name "plot#1.png" root)
                           (expand-file-name "|example.png" root)
                           (expand-file-name "wrong.jpg" root)))
      (setq target invalid)
      (should-error (spacemacs/latex-insert-figure source) :type 'user-error))
    (should-error (spacemacs/latex-insert-figure (concat image ".tex"))
                  :type 'user-error)
    (should-not (file-exists-p (expand-file-name "outside.png" tmp)))
    (should (zerop (buffer-size)))
    (should (equal (length answers) 3))))

(ert-deftest latex-figure-rechecks-destination-after-prompts ()
  (skip-unless (not (eq system-type 'windows-nt)))
  (latex-figure-test--project
    (let ((dir (expand-file-name "new" root)))
      (make-directory dir)
      (setq target (expand-file-name "output.png" dir))
      (cl-letf (((symbol-function 'TeX-read-string)
                 (lambda (&rest _)
                   (unless (file-symlink-p dir)
                     (delete-directory dir)
                     (make-symbolic-link tmp dir))
                   "")))
        (should-error (spacemacs/latex-insert-figure source) :type 'user-error))
      (should-not (file-exists-p target))
      (should (zerop (buffer-size))))))

(ert-deftest latex-figure-rollback-if-copy-fails-or-name-taken ()
  (latex-figure-test--project
    (cl-letf (((symbol-function 'copy-file)
               (lambda (&rest _) (signal 'file-error '("no space")))))
      (should-error (spacemacs/latex-insert-figure source) :type 'file-error))
    (should (zerop (buffer-size)))
    (should-not (file-exists-p target))
    (should-not (directory-files (file-name-directory image) nil "^\\.latex-figure-"))
    ;; A file may have appeared while the user was answering the prompts.
    (write-region "present" nil target nil 'silent)
    (should-error (spacemacs//latex-figure-save target source nil)
                  :type 'file-already-exists)
    (should (equal (with-temp-buffer (insert-file-contents target) (buffer-string))
                   "present"))))

(ert-deftest latex-figure-no-changes-on-cancel-or-read-only ()
  (latex-figure-test--project
    (let ((buffer-read-only t))
      (should-error (spacemacs/latex-insert-figure source) :type 'buffer-read-only))
    (cl-letf (((symbol-function 'TeX-read-string) (lambda (&rest _) (user-error "cancel"))))
      (should-error (spacemacs/latex-insert-figure source) :type 'user-error))
    (should-not (file-exists-p target))
    (should (zerop (buffer-size)))))

(ert-deftest latex-figure-drop-local-and-opt-in ()
  (require 'dnd)
  (latex-figure-test--project
    (let ((old dnd-protocol-alist)
          (global (default-value 'dnd-protocol-alist)))
      (spacemacs/latex-figure-drop-mode 1)
      (spacemacs/latex-figure-drop-mode 1)
      (should (eq (default-value 'dnd-protocol-alist) global))
      (let* ((entry (car dnd-protocol-alist))
             (uri (concat "file://" (string-replace " " "%20" image))))
        (should (string-match-p (car entry) uri))
        (should-not (string-match-p (car entry) "https://example.invalid/demo.png"))
        (should-not (string-match-p (car entry) "file:///paper.tex"))
        (if (fboundp 'dnd-handle-multiple-urls)
            (save-window-excursion
              (set-window-buffer (selected-window) (current-buffer))
              (should (eq (dnd-handle-multiple-urls
                           (selected-window) (list uri) 'move)
                          'copy)))
          (should (eq (funcall (cdr entry) uri 'move) 'copy)))
        (should (string-search "\\includegraphics" (buffer-string)))
        (should (file-exists-p image)))
      (spacemacs/latex-figure-drop-mode -1)
      (should (equal dnd-protocol-alist old))
      (when (eq old global)
        (should-not (local-variable-p 'dnd-protocol-alist))))))

;;; latex-figure-utest.el ends here
