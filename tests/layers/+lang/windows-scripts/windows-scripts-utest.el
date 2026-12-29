;;; windows-scripts-utest.el --- Unit tests for the Windows scripts layer -*- lexical-binding: t; -*-

;; Runs in a started Spacemacs, see init.el.
(require 'cl-lib)
(require 'ert)

(defmacro windows-scripts-test--with-file (name text &rest body)
  "Visit a new file NAME with TEXT and run BODY in its buffer."
  (declare (indent 2))
  `(let ((dir (make-temp-file "windows-scripts-utest" t)))
     (unwind-protect
         (save-window-excursion
           (let ((file (expand-file-name ,name dir)))
             (write-region ,text nil file nil 'quiet)
             (find-file file))
           (unwind-protect (progn ,@body)
             (set-buffer-modified-p nil)
             (kill-buffer)))
       (delete-directory dir t))))

(defun windows-scripts-test--leader (keys)
  "Return the command of KEYS after `SPC m' in normal state."
  (evil-normal-state)
  (evil-normalize-keymaps)
  (key-binding (kbd (concat "SPC m " keys))))

(ert-deftest windows-scripts-batch-files-get-bmx ()
  (dolist (name '("a.bat" "a.cmd"))
    (windows-scripts-test--with-file name ""
      (should (eq major-mode 'bat-mode))
      (should bmx-mode)
      (should (equal (car company-backends)
                     '(bmx--company-label-backend bmx--company-variable-backend
                                                  company-files company-capf)))
      (dolist (binding '(("g d" . bmx-navigate-to-symbol-at-point)
                         ("g r" . bmx-find-references-at-point)
                         ("r r" . bmx-rename-symbol-at-point)
                         ("r f" . bmx-fixup-labels-and-variables)
                         ("e b" . bat-run)
                         ("e B" . bat-run-args)
                         ("h h" . bat-cmd-help)
                         ("i t" . bat-template)
                         ("z" . windows-scripts/bat-outline)))
        (should (equal (cons (car binding) (windows-scripts-test--leader (car binding)))
                       binding))
        (should (commandp (cdr binding))))
      ;; These keys are bound before the package is loaded.
      (dolist (state '(evil-insert-state evil-emacs-state))
        (funcall state)
        (dolist (leader '("M-m m " "C-M-m "))
          (should (eq (key-binding (kbd (concat leader "g d")))
                      'bmx-navigate-to-symbol-at-point))
          (should (eq (key-binding (kbd (concat leader "e b"))) 'bat-run)))))))

(ert-deftest windows-scripts-outline-folds-and-returns ()
  (windows-scripts-test--with-file "a.bat" ":one\necho 1\n:two\necho 2\n"
    (dotimes (_ 2)
      (goto-char (point-min))
      (should (eq (windows-scripts-test--leader "z") 'windows-scripts/bat-outline))
      (windows-scripts/bat-outline)
      (should (eq major-mode 'outline-mode))
      (should-not (invisible-p (point-min)))
      (should (invisible-p (save-excursion (search-forward "echo") (point))))
      (should (eq (key-binding (kbd "SPC m z")) 'bat-mode))
      (call-interactively (key-binding [return]))
      (should (eq major-mode 'bat-mode))
      (should-not (invisible-p (save-excursion (search-forward "echo") (point)))))
    ;; Any other way out gives the key back too, with its own binding.
    (dolist (own '(nil ignore))
      (define-key evil-normal-state-local-map (kbd "SPC m z") own)
      (windows-scripts/bat-outline)
      (fundamental-mode)
      (should (eq (lookup-key evil-normal-state-local-map (kbd "SPC m z")) own))
      (should-not (invisible-p (save-excursion (goto-char (point-min))
                                               (search-forward "echo")))))
    ;; Other outline buffers keep their keys.
    (should-not (lookup-key outline-mode-map [return]))
    (should-not (lookup-key outline-mode-map [mouse-1]))))

(ert-deftest windows-scripts-completed-label-is-separated-from-the-next-word ()
  (windows-scripts-test--with-file "a.bat" "call some.exe\n"
    (goto-char 6)
    (insert ":foo")
    (run-hook-with-args 'company-completion-finished-hook ":foo")
    (should (equal (buffer-string) "call :foo some.exe\n"))))

(ert-deftest windows-scripts-powershell-files-and-keys ()
  (should (eq (lookup-key spacemacs-default-map (kbd "a t s p")) 'powershell))
  (should (commandp 'powershell))
  (dolist (name '("a.ps1" "a.psm1"))
    (windows-scripts-test--with-file name ""
      (should (eq major-mode 'powershell-mode))
      (should-not (bound-and-true-p bmx-mode))
      (should (eq (windows-scripts-test--leader "r r") 'powershell-regexp-to-regex)))))

(ert-deftest windows-scripts-dollar-paren-text-object ()
  (windows-scripts-test--with-file "a.ps1" "a $(foo bar) b"
    (evil-normal-state)
    (goto-char 7)
    (execute-kbd-macro (kbd "d i $"))
    (should (equal (buffer-substring-no-properties (point-min) (point-max))
                   "a $() b"))
    (erase-buffer)
    (insert "a $(foo bar) b")
    (goto-char 7)
    (execute-kbd-macro (kbd "d a $"))
    (should (equal (buffer-substring-no-properties (point-min) (point-max))
                   "a  b"))))

(ert-deftest windows-scripts-batch-outline-toggles-back ()
  (let ((text "@echo off\n:foo\necho a\n:bar\necho b\n"))
    (dolist (back '("SPC m z" "<return>"))
      (windows-scripts-test--with-file "a.bat" text
        (evil-normal-state)
        (execute-kbd-macro (kbd "SPC m z"))
        (should (eq major-mode 'outline-mode))
        (execute-kbd-macro (kbd back))
        (should (eq major-mode 'bat-mode))
        (should (equal (buffer-substring-no-properties (point-min) (point-max))
                       text))
        (should-not (cl-loop for pos from (point-min) below (point-max)
                             thereis (invisible-p pos)))))))

;;; windows-scripts-utest.el ends here
