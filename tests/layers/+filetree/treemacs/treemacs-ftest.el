;;; treemacs-ftest.el --- Tests of the treemacs layer -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

;; No Git processes.  A dotfile sets this before treemacs is loaded, too.
(setq treemacs-use-git-mode nil)

(ert-deftest treemacs-window-key-0-selects-treemacs ()
  (require 'winum)
  (let ((winum winum-mode))
    (winum-mode 1)
    (unwind-protect
        (should (eq (key-binding (kbd "M-0")) 'treemacs-select-window))
      (unless winum (winum-mode -1)))))

(defvar treemacs-test--frame-width 200)

(defun treemacs-test--resize (width)
  "Tell the layer that the frame is WIDTH columns wide now."
  (setq treemacs-test--frame-width width)
  (run-hook-with-args 'window-size-change-functions (selected-frame)))

(defun treemacs-test--visible-p ()
  (eq (treemacs-current-visibility) 'visible))

(ert-deftest treemacs-window-hides-in-a-narrow-frame-and-comes-back ()
  (let* ((root (file-name-as-directory
                (file-truename (make-temp-file "treemacs-test" t))))
         (file (expand-file-name "a.el" root))
         (treemacs-auto-hide-min-width 80))
    (write-region "" nil (expand-file-name ".projectile" root))
    (write-region "" nil file)
    (unwind-protect
        (save-window-excursion
          (delete-other-windows)
          (find-file file)
          ;; The size of the frame of a batch Emacs cannot change.
          (cl-letf (((symbol-function 'frame-width)
                     (lambda (&optional _) treemacs-test--frame-width)))
            (setq treemacs-test--frame-width 200)
            ;; The first use loads treemacs.
            (call-interactively (lookup-key spacemacs-default-map (kbd "p t")))
            (should (treemacs-test--visible-p))
            ;; `treemacs-lock-width' is nil, treemacs locks the width by default.
            (should-not (buffer-local-value 'window-size-fixed
                                            (treemacs-get-local-buffer)))
            (should (member root (mapcar (lambda (p)
                                           (file-name-as-directory
                                            (treemacs-project->path p)))
                                         (treemacs-workspace->projects
                                          (treemacs-current-workspace)))))
            (treemacs-test--resize 200)
            ;; Emacs shares a new frame width among all windows.  Treemacs keeps
            ;; the width which the user gave it.
            (let ((window (treemacs-get-local-window)))
              (with-selected-window window (treemacs--set-width 25))
              (treemacs-test--resize 200)
              (with-selected-window window (treemacs--set-width 40))
              (treemacs-test--resize 190)
              (should (= (window-width window) 25)))
            (treemacs-test--resize 90)
            (should-not (treemacs-test--visible-p))
            (treemacs-test--resize 200)
            (should (treemacs-test--visible-p))
            ;; Opened by hand in a narrow frame, it stays open.
            (spacemacs/treemacs-project-toggle)
            (should-not (treemacs-test--visible-p))
            (treemacs-test--resize 90)
            (spacemacs/treemacs-project-toggle)
            (should (treemacs-test--visible-p))
            (treemacs-test--resize 85)
            (should (treemacs-test--visible-p))
            ;; Closed by hand, it does not come back.
            (spacemacs/treemacs-project-toggle)
            (treemacs-test--resize 200)
            (should-not (treemacs-test--visible-p))))
      (when (get-file-buffer file) (kill-buffer (get-file-buffer file)))
      (delete-directory root t))))
