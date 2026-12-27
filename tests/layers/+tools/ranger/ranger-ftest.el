;;; ranger-ftest.el --- Tests of the ranger layer -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'ert)

(defun ranger-test--visit (dir)
  "Visit DIR with `find-file' and return how it is shown."
  (save-window-excursion
    (find-file dir)
    (prog1 (cond ((derived-mode-p 'ranger-mode)
                  (if (r--fget ranger-minimal) 'deer 'ranger))
                 ((derived-mode-p 'dired-mode)
                  ;; The layer hides uninteresting files.
                  (should (bound-and-true-p dired-omit-mode))
                  'dired))
      (if (derived-mode-p 'ranger-mode) (ranger-close) (kill-buffer)))))

(ert-deftest ranger-directories-open-as-configured ()
  (let ((dir (file-truename (make-temp-file "ranger-test" t)))
        (value ranger-override-dired))
    (unwind-protect
        (progn
          ;; At startup, before any command of ranger ran.
          (should (eq (ranger-test--visit dir) 'deer))
          (should (eq (lookup-key evil-motion-state-map "-") 'deer))
          (should (eq (lookup-key spacemacs-default-map "jd") 'deer))
          (should (eq (lookup-key spacemacs-default-map "atrr") 'ranger))
          (dolist (case '((nil . dired) (ranger . ranger) (deer . deer)))
            (setq ranger-override-dired (car case))
            (ranger//apply-override-dired)
            (should (eq (ranger-test--visit dir) (cdr case)))))
      (setq ranger-override-dired value)
      (ranger//apply-override-dired)
      (delete-directory dir t))))

(ert-deftest ranger-toggle-switches-the-view-for-later-directories ()
  (let* ((root (file-name-as-directory
                (file-truename (make-temp-file "ranger-test" t))))
         (dir (file-name-as-directory (expand-file-name "sub" root)))
         (value ranger-override-dired))
    (make-directory dir)
    (unwind-protect
        (save-window-excursion
          (setq ranger-override-dired 'deer)
          (with-temp-buffer
            (setq default-directory dir)
            (switch-to-buffer (current-buffer))
            ;; Outside of a directory, then inside of one.
            (dolist (view '(ranger deer ranger))
              (ranger//toggle-ranger-deer)
              (should (derived-mode-p 'ranger-mode))
              (should (equal (expand-file-name default-directory) dir))
              (should (eq (if (r--fget ranger-minimal) 'deer 'ranger) view))
              (should (eq ranger-override-dired view)))
            (should (eq (lookup-key ranger-mode-map "-") 'ranger-up-directory))
            (ranger-close)))
      (setq ranger-override-dired value)
      (ranger//apply-override-dired)
      (delete-directory root t))))
