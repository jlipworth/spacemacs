;;; git-utest.el --- Unit tests for the git layer -*- lexical-binding: t; -*-

;; Run in an isolated `emacs -Q --batch'.  Magit itself is not needed.
(require 'cl-lib)
(require 'ert)

;; What the layer needs from Spacemacs
(require 'use-package)
(defmacro spacemacs|transient-state-format-hint (&rest _))
(defmacro spacemacs|define-transient-state (&rest _))
(defvar git-test--evilified nil)
(defmacro evilified-state-evilify-map (map &rest args)
  (let ((body `(push ',map git-test--evilified)))
    (if-let* ((feature (plist-get args :eval-after-load)))
        `(with-eval-after-load ',feature ,body)
      body)))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name
         (concat "../../../../layers/+source-control/git/" file)
         (file-name-directory (or load-file-name buffer-file-name)))
        nil t))

(defun git-test--delta (diff colorize)
  "Show DIFF in a buffer with COLORIZE in place of delta.
Return the text, whether Magit's colors are hidden, and point.  Text outside
the narrowed diff must survive."
  (with-temp-buffer
    (setq-local face-remapping-alist
                (list '(default . bold) '(magit-diff-added . default)))
    (insert "before\nafter")
    (goto-char (point-min))
    (forward-line)
    (let ((start (point)))
      (insert diff)
      (save-restriction
        (narrow-to-region start (point))
        (goto-char (point-min))
        (spacemacs//magit-delta-keep-text colorize)
        (should (assq 'default face-remapping-alist))
        (prog1 (list (buffer-string)
                     (and (assq 'magit-diff-added face-remapping-alist) t)
                     (= (point) (point-min)))
          (widen)
          (should (string-prefix-p "before\n" (buffer-string)))
          (should (string-suffix-p "after" (buffer-string))))))))

(ert-deftest git-delta-colors-are-used-when-the-text-is-unchanged ()
  (should (equal (git-test--delta
                  "+one\n" (lambda ()
                             (put-text-property (point-min) (point-max)
                                                'face 'bold)))
                 '("+one\n" t t))))

(ert-deftest git-delta-must-not-change-the-text-of-a-diff ()
  (should (equal (git-test--delta
                  "+a long line\n+two\r\n"
                  (lambda ()
                    (delete-region (point-min) (point-max))
                    (insert "+a lo→\n+two\n")))
                 '("+a long line\n+two\r\n" nil t))))

(ert-deftest git-delta-is-not-run-for-large-diffs ()
  (let* ((calls 0)
         (count (lambda () (cl-incf calls)))
         (git-magit-delta-max-size 5))
    (should (equal (git-test--delta "+123\n" count) '("+123\n" t t)))
    (should (= calls 1))
    (should (equal (git-test--delta "+1234\n" count) '("+1234\n" nil t)))
    (should (= calls 1))
    (let (git-magit-delta-max-size)
      (should (equal (git-test--delta "+1234\n" count) '("+1234\n" t t)))
      (should (= calls 2)))))

(ert-deftest git-delta-leaves-logs-with-diffs-alone ()
  (with-temp-buffer
    (setq-local face-remapping-alist (list '(magit-diff-added . default)))
    (insert "* commit\n+one\n")
    (goto-char (point-min))
    (forward-line)
    (let ((point (point)))
      (spacemacs//magit-delta-keep-text (lambda () (error "Delta was called")))
      (should (= (point) point))
      (should (equal (buffer-string) "* commit\n+one\n"))
      (should-not face-remapping-alist))))

(defvar magit-delta-mode)

(ert-deftest git-delta-refresh-restores-only-the-face-remappings ()
  "Enabling `magit-delta-mode' again loses the user's `magit-diff-refine-hunk'."
  (let ((remappings '((magit-diff-added . default)
                      (magit-diff-removed . default)
                      (default . bold))))
    (cl-letf (((symbol-function 'magit-delta-mode)
               (lambda (&rest _) (error "Mode was enabled again"))))
      (dolist (enabled '(t nil))
        (with-temp-buffer
          (setq-local magit-delta-mode enabled)
          (setq-local face-remapping-alist (copy-sequence remappings))
          (insert "+one\n")
          (goto-char (point-min))
          ;; Two diffs in one refresh, like unstaged and staged changes
          (let ((git-magit-delta-max-size 1))
            (spacemacs//magit-delta-keep-text #'ignore)
            (spacemacs//magit-delta-keep-text #'ignore))
          (should (equal face-remapping-alist '((default . bold))))
          (dotimes (_ 2)
            (spacemacs//magit-delta-hide-magit-colors)
            (should (= (length face-remapping-alist) (if enabled 3 1)))
            (should (seq-set-equal-p face-remapping-alist
                                     (if enabled remappings
                                       '((default . bold)))))))))))

(defvar spacemacs-useless-buffers-regexp)

(ert-deftest git-magit-buffers-are-useless-only-when-asked ()
  (cl-letf (((symbol-function 'spacemacs/declare-prefix) #'ignore)
            ((symbol-function 'spacemacs/set-leader-keys) #'ignore))
    (dolist (useless '(t nil))
      (let ((after-load-alist nil)
            (features (cl-set-difference features '(magit magit-repos)))
            (git-magit-buffers-useless useless)
            (spacemacs-useless-buffers-regexp nil))
        (git/init-magit)
        (dolist (name '("magit: repo" "magit-diff: repo"))
          (should (eq useless
                      (and (seq-some (lambda (regexp) (string-match-p regexp name))
                                     spacemacs-useless-buffers-regexp)
                           t))))))))

(ert-deftest git-repository-list-keys-do-not-need-magit ()
  "`magit-list-repositories' loads only `magit-repos'."
  (let ((after-load-alist nil)
        (features (cl-set-difference features '(magit magit-repos)))
        (git-test--evilified nil))
    (cl-letf (((symbol-function 'spacemacs/declare-prefix) #'ignore)
              ((symbol-function 'spacemacs/set-leader-keys) #'ignore))
      (git/init-magit))
    (should-not git-test--evilified)
    (provide 'magit-repos)
    (should (equal git-test--evilified '(magit-repolist-mode-map)))))
