;;; git-utest.el --- Unit tests for the git layer -*- lexical-binding: t; -*-

;; Run in an isolated `emacs -Q --batch'.  Magit itself is not needed.
(require 'cl-lib)
(require 'ert)

(defmacro spacemacs|transient-state-format-hint (&rest _))

(dolist (file '("config.el" "funcs.el"))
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
