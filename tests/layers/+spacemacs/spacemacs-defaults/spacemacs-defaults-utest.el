;;; spacemacs-defaults-utest.el --- Tests for spacemacs-defaults -*- lexical-binding: t; -*-

;; CI: full configuration

;; The configuration, key bindings, packages, toggles, line numbers and the text
;; and region functions of the layer.  The buffer, file and window functions of
;; funcs.el are tested in spacemacs-defaults-files-utest.el.

(require 'cl-lib)
(require 'ert)

;; Missing in an Emacs without graphics.
(defvar frame-alpha-lower-limit)
(require 'display-line-numbers)

(defmacro defaults-test--in-buffer (mode text &rest body)
  "Run BODY in a displayed buffer in MODE holding TEXT, with point at the start."
  (declare (indent 2))
  `(save-window-excursion
     (let ((buffer (generate-new-buffer "defaults-test")))
       (unwind-protect
           (progn
             (switch-to-buffer buffer)
             (funcall ,mode)
             (insert ,text)
             (goto-char (point-min))
             ,@body)
         (with-current-buffer buffer (set-buffer-modified-p nil))
         (kill-buffer buffer)))))

(defmacro defaults-test--with-file (var name text &rest body)
  "Bind VAR to a new file called NAME holding TEXT, run BODY and clean up."
  (declare (indent 3))
  `(let* ((dir (file-truename (make-temp-file "defaults-test" t)))
          (,var (expand-file-name ,name dir)))
     (unwind-protect
         (progn
           (write-region ,text nil ,var nil 'silent)
           ,@body)
       (dolist (buffer (buffer-list))
         (when (string-prefix-p dir (or (buffer-file-name buffer) ""))
           (with-current-buffer buffer (set-buffer-modified-p nil))
           (kill-buffer buffer)))
       (delete-directory dir t))))

(defun defaults-test--select (from to)
  "Make the text between FROM and TO the active region."
  (transient-mark-mode 1)
  (goto-char from)
  (push-mark (point) t t)
  (goto-char to))

(defun defaults-test--leader (keys)
  "Call the command of the leader KEYS as the user would."
  (let ((command (lookup-key spacemacs-default-map (kbd keys))))
    (should (commandp command))
    (setq this-command command)
    (call-interactively command)))


;; Line numbers

(ert-deftest spacemacs-defaults-line-numbers-follow-the-dotfile-setting ()
  (dolist (case '((nil      t        nil)
                  (t        t        t)
                  (relative relative t)
                  (visual   visual   t)
                  ((:relative t) relative t)
                  ((:visual t :relative t) visual t)
                  ((:size-limit-kb 100) t t)))
    (cl-destructuring-bind (setting type enabled) case
      (let ((dotspacemacs-line-numbers setting))
        (ert-info ((format "setting %S" setting))
          (should (eq (spacemacs/line-numbers-type) type))
          (with-temp-buffer
            (emacs-lisp-mode)
            (should (eq (and (spacemacs/enable-line-numbers-p) t) enabled)))
          (with-temp-buffer
            (fundamental-mode)
            (should-not (spacemacs/enable-line-numbers-p))))))))

(ert-deftest spacemacs-defaults-global-line-numbers-respect-mode-and-size ()
  (let ((dotspacemacs-line-numbers '(:size-limit-kb 1))
        (display-line-numbers-type 'relative))
    (unwind-protect
        (progn
          (global-display-line-numbers-mode 1)
          (with-temp-buffer
            (emacs-lisp-mode)
            (should display-line-numbers-mode)
            (should (eq display-line-numbers 'relative)))
          (with-temp-buffer
            (special-mode)
            (should-not display-line-numbers-mode))
          (with-temp-buffer
            (insert (make-string 1000 ?a))
            (emacs-lisp-mode)
            (should display-line-numbers-mode))
          (with-temp-buffer
            (insert (make-string 1001 ?a))
            (emacs-lisp-mode)
            (should-not display-line-numbers-mode)))
      (global-display-line-numbers-mode -1))))

(ert-deftest spacemacs-defaults-line-number-toggles ()
  (let ((dotspacemacs-line-numbers 'visual))
    (defaults-test--in-buffer #'emacs-lisp-mode "(a)\n"
      (dolist (case '(("t n a" t) ("t n r" relative) ("t n v" visual)
                      ("t n n" visual)))
        (cl-destructuring-bind (keys type) case
          (ert-info (keys)
            (display-line-numbers-mode -1)
            (defaults-test--leader keys)
            (should display-line-numbers-mode)
            (should (eq display-line-numbers type))
            (defaults-test--leader keys)
            (should-not display-line-numbers-mode))))
      ;; Switching from one kind to another keeps the numbers on.
      (defaults-test--leader "t n a")
      (defaults-test--leader "t n r")
      (should (eq display-line-numbers 'relative)))))


;; Toggles

(ert-deftest spacemacs-defaults-buffer-toggles ()
  (defaults-test--in-buffer #'emacs-lisp-mode "abc\n"
    ;; `whitespace-mode' does nothing in batch Emacs.
    (let ((truncate-lines nil)
          (noninteractive nil))
      (dolist (case '(("t l" truncate-lines)
                      ("t F" auto-fill-function)
                      ("t w" whitespace-mode)
                      ("t h s" font-lock-mode)
                      ("t z" column-number-indicator-zero-based)
                      ("t m T" hidden-mode-line-mode)))
        (cl-destructuring-bind (keys variable) case
          (ert-info (keys)
            (let ((before (and (boundp variable) (symbol-value variable) t)))
              (defaults-test--leader keys)
              (should (eq (and (symbol-value variable) t) (not before)))
              (defaults-test--leader keys)
              (should (eq (and (symbol-value variable) t) before)))))))))

(ert-deftest spacemacs-defaults-camel-case-motion-toggle ()
  (defaults-test--in-buffer #'emacs-lisp-mode "fooBarBaz qux\n"
    (evil-normal-state)
    (execute-kbd-macro "w")
    (should (looking-at-p "qux"))
    (defaults-test--leader "t c")
    (goto-char (point-min))
    (execute-kbd-macro "w")
    (should (looking-at-p "BarBaz"))
    (defaults-test--leader "t c")
    (goto-char (point-min))
    (execute-kbd-macro "w")
    (should (looking-at-p "qux"))))

(ert-deftest spacemacs-defaults-visual-line-navigation-toggle ()
  (defaults-test--in-buffer #'text-mode "abc\n"
    (evil-normal-state)
    (should (eq (key-binding "j") 'evil-next-line))
    (defaults-test--leader "t L")
    (should visual-line-mode)
    (should (eq (key-binding "j") 'evil-next-visual-line))
    (should (eq (key-binding "k") 'evil-previous-visual-line))
    (defaults-test--leader "t L")
    (should-not visual-line-mode)
    (should (eq (key-binding "j") 'evil-next-line))))

(ert-deftest spacemacs-defaults-transparency-toggles-and-limits ()
  (let ((dotspacemacs-active-transparency 80)
        (dotspacemacs-inactive-transparency 70)
        (dotspacemacs-background-transparency 60)
        (frame-alpha-lower-limit 20)
        (frame (selected-frame)))
    (unwind-protect
        (progn
          (modify-frame-parameters frame '((alpha) (alpha-background)))
          (spacemacs/toggle-transparency)
          (should (equal (frame-parameter frame 'alpha) '(80 . 70)))
          (should (equal (frame-parameter frame 'alpha-background) 80))
          (spacemacs/increase-transparency)
          (should (equal (frame-parameter frame 'alpha) '(75 . 65)))
          (dotimes (_ 20) (spacemacs/increase-transparency))
          (should (equal (frame-parameter frame 'alpha) '(20 . 20)))
          (spacemacs/toggle-transparency)
          (should (equal (frame-parameter frame 'alpha) '(100 . 100)))
          (spacemacs/decrease-transparency)
          (should (equal (frame-parameter frame 'alpha) '(100 . 100)))
          (spacemacs/toggle-background-transparency)
          (should (equal (frame-parameter frame 'alpha-background) 60))
          (spacemacs/toggle-background-transparency)
          (should (equal (frame-parameter frame 'alpha-background) 100)))
      (modify-frame-parameters frame '((alpha) (alpha-background))))))


;; Configuration

(ert-deftest spacemacs-defaults-local-vars-hook-sees-local-variables ()
  (let* ((seen nil)
         (record (lambda () (push fill-column seen))))
    (add-hook 'emacs-lisp-mode-local-vars-hook record)
    (unwind-protect
        (defaults-test--with-file file "a.el" ";; -*- fill-column: 42 -*-\n"
          (find-file-noselect file)
          (should (equal seen '(42))))
      (remove-hook 'emacs-lisp-mode-local-vars-hook record))))

(ert-deftest spacemacs-defaults-programming-and-text-buffers ()
  (let ((dotspacemacs-show-trailing-whitespace t))
    (with-temp-buffer
      (emacs-lisp-mode)
      (should goto-address-prog-mode)
      (should bug-reference-prog-mode)
      (should show-trailing-whitespace))
    (with-temp-buffer
      (text-mode)
      (should goto-address-mode)
      (should show-trailing-whitespace))
    (with-temp-buffer
      (org-mode)
      (should-not goto-address-mode))
    (with-temp-buffer
      (special-mode)
      (should-not show-trailing-whitespace))
    ;; `conf-mode' does not derive from `text-mode' but behaves like it.
    (defaults-test--with-file file "a.conf" "a=1\n"
      (with-current-buffer (find-file-noselect file)
        (should (derived-mode-p 'conf-mode))
        (should show-trailing-whitespace))))
  (let ((dotspacemacs-show-trailing-whitespace nil))
    (with-temp-buffer
      (emacs-lisp-mode)
      (should-not show-trailing-whitespace))))

(ert-deftest spacemacs-defaults-diff-buffers-show-whitespace ()
  (with-temp-buffer
    ;; `whitespace-mode' does nothing in batch Emacs.
    (let ((noninteractive nil))
      (diff-mode))
    (should whitespace-mode)
    (should (memq 'tabs whitespace-style))
    (should (memq 'trailing whitespace-style))
    (should-not (memq 'lines-tail whitespace-style))))

(ert-deftest spacemacs-defaults-auto-save-locations ()
  ;; Loading config.el again is what reloading the dotfile does.
  (let ((config (locate-library
                 (expand-file-name "layers/+spacemacs/spacemacs-defaults/config.el"
                                   spacemacs-start-directory)))
        (save-names
         (lambda (file)
           (with-temp-buffer
             (setq buffer-file-name file)
             (prog1 (make-auto-save-file-name)
               (setq buffer-file-name nil))))))
    (should config)
    (unwind-protect
        (progn
          (let ((dotspacemacs-auto-save-file-location 'cache))
            (load config nil t)
            (should auto-save-default)
            (should (file-in-directory-p
                     (funcall save-names "/tmp/a/file.txt")
                     (concat spacemacs-auto-save-directory "site/"))))
          (let ((dotspacemacs-auto-save-file-location nil))
            (load config nil t)
            (should-not auto-save-default)
            (should-not auto-save-list-file-prefix))
          (auto-save-visited-mode -1)
          (let ((dotspacemacs-auto-save-file-location 'original))
            (load config nil t)
            (should auto-save-visited-mode)
            (should (equal (funcall save-names "/tmp/a/file.txt")
                           "/tmp/a/#file.txt#"))
            ;; Remote files never leave auto-save files on the remote host.
            (should (file-in-directory-p
                     (funcall save-names "/ssh:host:/tmp/file.txt")
                     (concat spacemacs-auto-save-directory "dist/")))))
      (auto-save-visited-mode -1)
      (load config nil t))))


;; The core macro behind all toggles

(ert-deftest spacemacs-defaults-toggle-with-a-prefix-turns-on-and-off ()
  (let ((spacemacs-toggles spacemacs-toggles))
    (defvar defaults-test--toggle nil)
    (setq defaults-test--toggle nil)
    (eval '(spacemacs|add-toggle defaults-test
             :status defaults-test--toggle
             :prefix argument
             :on (setq defaults-test--toggle (list argument))
             :off (setq defaults-test--toggle nil))
          t)
    (spacemacs/toggle-defaults-test-on)
    (should (equal defaults-test--toggle '(nil)))
    (spacemacs/toggle-defaults-test-off)
    (should-not defaults-test--toggle)
    (spacemacs/toggle-defaults-test 4)
    (should (equal defaults-test--toggle '(4)))))


;; Deferred packages

(ert-deftest spacemacs-defaults-recentf-starts-with-the-first-file ()
  (require 'recentf)
  (let ((recentf-save-file (make-temp-file "defaults-test-recentf"))
        (recentf-list nil)
        (recentf-exclude (copy-sequence recentf-exclude))
        (spacemacs-recentf-exclude-not-modified '("\\.agenda\\'"))
        (was-on recentf-mode))
    (unwind-protect
        (let ((recentf-auto-cleanup 'never))
          (recentf-mode -1)
          (setq recentf-list nil)
          (defaults-test--with-file file "a.txt" "a\n"
            (find-file-noselect file)
            (should recentf-mode)
            (should (member (recentf-expand-file-name file) recentf-list)))
          (defaults-test--with-file file "b.agenda" "b\n"
            (with-current-buffer (find-file-noselect file)
              (should-not (member (recentf-expand-file-name file) recentf-list))
              (insert "changed")
              (save-buffer)
              (should-not (buffer-modified-p))
              (insert "again")
              (recentf-add-file buffer-file-name)
              (should (member (recentf-expand-file-name file) recentf-list))))
          (should-not (recentf-include-p
                       (recentf-expand-file-name
                        (expand-file-name "x" spacemacs-cache-directory))))
          (should-not (recentf-include-p "/tmp/repo/.git/COMMIT_EDITMSG")))
      (recentf-mode (if was-on 1 -1))
      (delete-file recentf-save-file))))

(ert-deftest spacemacs-defaults-files-open-at-the-last-place ()
  (let (save-place-alist)
    (defaults-test--with-file file "a.txt" "one\ntwo\n"
      (with-current-buffer (find-file-noselect file)
        (goto-char 5)
        (kill-buffer))
      (with-current-buffer (find-file-noselect file)
        (should (= (point) 5))))))

(ert-deftest spacemacs-defaults-buffers-follow-their-files ()
  (should global-auto-revert-mode)
  (defaults-test--with-file file "a.txt" "old\n"
    (let* ((buffer (find-file-noselect file))
           (directory (file-name-directory file))
           (dired (dired-noselect directory)))
      (write-region "new text\n" nil file nil 'silent)
      (write-region "" nil (expand-file-name "b.txt" directory) nil 'silent)
      (dolist (changed (list file directory))
        (set-file-times changed (time-add nil 10)))
      (unwind-protect
          (let (auto-revert-use-notify) ; compare the times, wait for nothing
            (auto-revert-buffers)
            (should (equal (with-current-buffer buffer (buffer-string))
                           "new text\n"))
            (with-current-buffer dired
              (goto-char (point-min))
              (should (search-forward "b.txt" nil t))))
        (kill-buffer dired)))))

(ert-deftest spacemacs-defaults-savehist-keeps-plain-kill-ring ()
  (let ((savehist-file (make-temp-file "defaults-test-savehist"))
        (kill-ring (list (propertize "styled" 'face 'bold) "plain"))
        (saved nil))
    (unwind-protect
        (progn
          (should savehist-mode)
          (savehist-save)
          (with-temp-buffer
            (insert-file-contents savehist-file)
            (should-not (search-forward "#(" nil t))
            (goto-char (point-min))
            (should (re-search-forward "^(setq kill-ring " nil t))
            (goto-char (match-beginning 0))
            (setq saved (nth 2 (read (current-buffer)))))
          (should (equal saved ''("styled" "plain")))
          ;; The kill ring in use keeps its properties.
          (should (get-text-property 0 'face (car kill-ring))))
      (delete-file savehist-file))))

(ert-deftest spacemacs-defaults-dired-extensions-load-with-dired ()
  (defaults-test--with-file file "a.txt" "a\n"
    (let ((buffer (dired-noselect (file-name-directory file))))
      (unwind-protect
          (save-window-excursion
            (switch-to-buffer buffer)
            (should (featurep 'dired-x))
            (should (commandp (lookup-key dired-mode-map (kbd "* ."))))
            (should (eq (key-binding "n") 'evil-ex-search-next))
            (should (eq (key-binding "N") 'evil-ex-search-previous)))
        (kill-buffer buffer)))))

(ert-deftest spacemacs-defaults-uniquify-names-files-by-directory ()
  (defaults-test--with-file one "same.txt" "1\n"
    (defaults-test--with-file two "same.txt" "2\n"
      (let ((first (find-file-noselect one))
            (second (find-file-noselect two)))
        (dolist (buffer (list first second))
          (should (equal (buffer-name buffer)
                         (format "same.txt<%s>"
                                 (file-name-nondirectory
                                  (directory-file-name
                                   (file-name-directory
                                    (buffer-file-name buffer))))))))))))

(ert-deftest spacemacs-defaults-compilation-keys-after-load ()
  (require 'compile)
  (defaults-test--in-buffer #'compilation-mode ""
    (should (eq (key-binding "r") 'recompile))
    (evil-motion-state)
    (should (eq (key-binding "gf") 'find-file-at-point))
    ;; `g' no longer recompiles, it is the prefix of Evil again.
    (should-not (eq (key-binding "gg") 'recompile))
    (should-not (lookup-key compilation-mode-map "g"))))

(ert-deftest spacemacs-defaults-custom-buffers-start-in-normal-state ()
  (require 'cus-edit)
  (save-window-excursion
    (customize-option 'fill-column)
    (let ((buffer (current-buffer)))
      (unwind-protect
          (progn
            (should (eq major-mode 'Custom-mode))
            (should (eq evil-state 'normal))
            (should (eq (key-binding "q") 'Custom-buffer-done))
            (should (eq (key-binding "u") 'Custom-goto-parent))
            (should (eq (key-binding (kbd "RET")) 'spacemacs/custom-newline)))
        (kill-buffer buffer)))))

(ert-deftest spacemacs-defaults-return-searches-in-a-custom-search-field ()
  (require 'wid-edit)
  (let (searched)
    (dolist (case '(("Search for options" t) ("Value of the option" nil)))
      (cl-destructuring-bind (help searches) case
        (with-temp-buffer
          (setq searched nil)
          (widget-create 'editable-field
                         :help-echo help
                         :action (lambda (&rest _) (setq searched t)))
          (widget-setup)
          (goto-char (point-min))
          (if searches
              (spacemacs/custom-newline (point))
            ;; Outside a search box it is `Custom-newline', which refuses to
            ;; break a single line field.
            (ignore-errors (spacemacs/custom-newline (point))))
          (should (eq searched searches)))))))

(ert-deftest spacemacs-defaults-ediff-restores-the-windows ()
  (require 'ediff)
  (let ((one (generate-new-buffer "defaults-test-one"))
        (two (generate-new-buffer "defaults-test-two")))
    (unwind-protect
        (save-window-excursion
          (with-current-buffer one (insert "a\nb\n"))
          (with-current-buffer two (insert "a\nc\n"))
          (delete-other-windows)
          (switch-to-buffer "*scratch*")
          (split-window-below)
          (let ((windows (mapcar #'window-buffer (window-list))))
            (ediff-buffers one two)
            (should-not (equal (mapcar #'window-buffer (window-list)) windows))
            ;; Side by side, in the same frame.
            (should (window-combined-p (get-buffer-window one) t))
            (cl-letf (((symbol-function 'y-or-n-p) #'always))
              (with-current-buffer
                  (car (buffer-local-value 'ediff-this-buffer-ediff-sessions one))
                (ediff-quit nil)))
            (should (equal (mapcar #'window-buffer (window-list)) windows))))
      (kill-buffer one)
      (kill-buffer two))))


;; Key bindings

(ert-deftest spacemacs-defaults-leader-u-repeats-as-universal-argument ()
  (defaults-test--in-buffer #'fundamental-mode ""
    (evil-normal-state)
    (execute-kbd-macro (kbd "SPC u SPC u i x <escape>"))
    (should (equal (buffer-string) (make-string 16 ?x)))))

(ert-deftest spacemacs-defaults-split-and-focus ()
  (save-window-excursion
    (dolist (case '((split-window-below-and-focus above)
                    (split-window-right-and-focus left)))
      (cl-destructuring-bind (command side) case
        (delete-other-windows)
        (let ((old (selected-window)))
          (funcall command)
          (should-not (eq (selected-window) old))
          (should (eq (window-in-direction side) old)))))))


;; Text and region functions

(ert-deftest spacemacs-defaults-align-a-block-without-a-region ()
  (defaults-test--in-buffer #'fundamental-mode
      "head\na = 1\nlonger = 2\nb = 3\ntail = x\n\nc = 4\n"
    (search-forward "longer")
    (deactivate-mark)
    (spacemacs/align-repeat-equal (point) (point) nil)
    (should (equal (buffer-string)
                   "head\na      = 1\nlonger = 2\nb      = 3\ntail   = x\n\nc = 4\n")))
  ;; By its key, in a buffer where no mark was ever set.
  (defaults-test--in-buffer #'fundamental-mode "a = 1\nlonger = 2"
    (should-not (mark t))
    (search-forward "1")
    (defaults-test--leader "x a =")
    (should (equal (buffer-string) "a      = 1\nlonger = 2")))
  (defaults-test--in-buffer #'fundamental-mode ""
    (defaults-test--leader "x a =")
    (should (equal (buffer-string) ""))))

(ert-deftest spacemacs-defaults-align-before-or-after-the-separator ()
  (dolist (case '((spacemacs/align-repeat-comma nil
                   "a, b\nccc, d\n" "a,   b\nccc, d\n")
                  (spacemacs/align-repeat-comma t
                   "a, b\nccc, d\n" "a   , b\nccc , d\n")
                  (spacemacs/align-repeat-equal nil
                   "a = 1\nccc = 2\n" "a   = 1\nccc = 2\n")
                  (spacemacs/align-repeat-math-oper nil
                   "1 + 2\n100 / 3\n" "1   + 2\n100 / 3\n")
                  (spacemacs/align-repeat-math-oper nil
                   "1 * 2\n100 - 3\n" "1   * 2\n100 - 3\n")
                  (spacemacs/align-repeat-bar nil
                   "a|b\nccc|d\n" "a   |b\nccc |d\n")))
    (cl-destructuring-bind (command switch text expected) case
      (ert-info ((format "%s %s" command switch))
        (defaults-test--in-buffer #'fundamental-mode text
          (defaults-test--select (point-min) (point-max))
          (funcall command (point-min) (point-max) switch)
          (should (equal (buffer-string) expected)))))))

(ert-deftest spacemacs-defaults-align-decimal-columns ()
  (defaults-test--in-buffer #'fundamental-mode "a  1.5\nb   100.25\n"
    (spacemacs/align-repeat-decimal (point-min) (point-max))
    (let (columns)
      (goto-char (point-min))
      (while (search-forward "." nil t)
        (push (current-column) columns))
      (should (= (length columns) 2))
      (should (apply #'= columns)))))

(ert-deftest spacemacs-defaults-duplicate-line-or-region ()
  (cl-flet ((run (text position count)
              (defaults-test--in-buffer #'emacs-lisp-mode text
                (deactivate-mark)
                (goto-char position)
                (spacemacs/duplicate-line-or-region count)
                (list (buffer-string) (line-number-at-pos) (current-column)))))
    (should (equal (run "(a)\n(b)\n" 2 1) '("(a)\n(a)\n(b)\n" 2 1)))
    (should (equal (run "(a)\n(b)\n" 2 nil) '("(a)\n(a)\n(b)\n" 2 1)))
    (should (equal (run "(a)\n(b)\n" 2 2) '("(a)\n(a)\n(a)\n(b)\n" 2 1)))
    ;; The last line has no newline to copy.
    (should (equal (run "(a)" 2 1) '("(a)\n(a)" 2 1)))
    ;; A negative count comments the original out.
    (should (equal (run "(a)\n" 2 -1) '(";; (a)\n(a)\n" 2 1))))
  (defaults-test--in-buffer #'fundamental-mode "abcdef"
    (defaults-test--select 2 4)
    (spacemacs/duplicate-line-or-region 2)
    (should (equal (buffer-string) "abcbcbcdef"))))

(ert-deftest spacemacs-defaults-kill-back-to-indentation ()
  (defaults-test--in-buffer #'fundamental-mode "    foo bar\n"
    (search-forward "foo ")
    (spacemacs/kill-back-to-indentation)
    (should (equal (buffer-string) "    bar\n"))
    (should (equal (current-kill 0 t) "foo "))))

(ert-deftest spacemacs-defaults-sort-lines ()
  (defaults-test--in-buffer #'fundamental-mode "b\na\nc\n"
    (deactivate-mark)
    (defaults-test--leader "x l s")
    (should (equal (buffer-string) "a\nb\nc\n"))
    (defaults-test--leader "x l S")
    (should (equal (buffer-string) "c\nb\na\n")))
  ;; Only the region is sorted.
  (defaults-test--in-buffer #'fundamental-mode "c\nb\na\n"
    (defaults-test--select 1 5)
    (spacemacs/sort-lines)
    (should (equal (buffer-string) "b\nc\na\n"))))

(ert-deftest spacemacs-defaults-sort-lines-by-column ()
  (let ((text "x 2 p\ny 1 q\n"))
    (defaults-test--in-buffer #'fundamental-mode text
      (evil-normal-state)
      (search-forward "x ")
      (execute-kbd-macro (kbd "C-v j SPC x l c"))
      (should (equal (buffer-string) "y 1 q\nx 2 p\n")))
    (defaults-test--in-buffer #'fundamental-mode text
      (deactivate-mark)
      (should-error (spacemacs/sort-lines-by-column))
      (should (equal (buffer-string) text))
      ;; Whole lines are not a column.
      (defaults-test--select (point-min) (point-max))
      (should-error (spacemacs/sort-lines-by-column))
      (should (equal (buffer-string) text)))))

(ert-deftest spacemacs-defaults-count-words-analysis ()
  (with-temp-buffer
    (insert "d b a, b. c a b\n")
    (should (equal (spacemacs/count-words-analysis (point-min) (point-max))
                   '(("b" . 3) ("a" . 2) ("c" . 1) ("d" . 1))))))

(ert-deftest spacemacs-defaults-randomize-keeps-the-text ()
  (random "spacemacs")
  (pcase-dolist (`(,command ,selected ,separator)
                 '((spacemacs/randomize-words "one, two; three" "[,;] ")
                   (spacemacs/randomize-lines "1\n2\n3\n4\n5\n6\n" "\n")))
    (ert-info ((symbol-name command))
      (with-temp-buffer
        (insert "before.\n" selected "\nafter\n")
        (let ((start 9)
              (end (+ 9 (length selected)))
              (parts (split-string selected separator t))
              (size (buffer-size))
              results)
          (dotimes (_ 20)
            (goto-char end)
            (funcall command start end)
            ;; Only the selected text changes, and nothing gets lost.
            (should (= (buffer-size) size))
            (should (string-prefix-p "before.\n" (buffer-string)))
            (should (string-suffix-p "\nafter\n" (buffer-string)))
            (let ((text (buffer-substring start end)))
              (should (equal (replace-regexp-in-string "\\w" "" text)
                             (replace-regexp-in-string "\\w" "" selected)))
              (push (split-string text separator t) results)
              (should (equal (sort (copy-sequence (car results)) #'string<)
                             (sort (copy-sequence parts) #'string<)))))
          ;; Reversing the text each time would give two orders.
          (should (> (length (delete-dups (copy-sequence results))) 2))
          ;; The first and the last part move too.
          (should (cdr (delete-dups (mapcar #'car results))))
          (should (cdr (delete-dups (mapcar (lambda (r) (car (last r))) results)))))))))

(ert-deftest spacemacs-defaults-indent-region-or-buffer ()
  (let ((messy "(a\nb)\n(c   \nd)\n"))
    (dolist (keys '("j =" "j +"))
      (ert-info (keys)
        (defaults-test--in-buffer #'emacs-lisp-mode messy
          (deactivate-mark)
          (defaults-test--leader keys)
          ;; The whole buffer, without trailing whitespace.
          (should (equal (buffer-string) "(a\n b)\n(c\n d)\n")))
        (defaults-test--in-buffer #'emacs-lisp-mode messy
          (defaults-test--select 1 7)
          (defaults-test--leader keys)
          (should (equal (buffer-substring 1 8) "(a\n b)\n"))
          (should (string-suffix-p "\nd)\n" (buffer-string))))))))

(ert-deftest spacemacs-defaults-yank-indents-by-major-mode ()
  (cl-flet ((yank-into (mode &optional argument)
              (let (kill-ring kill-ring-yank-pointer
                    (interprogram-paste-function nil))
                (defaults-test--in-buffer mode "(a\n"
                  (goto-char (point-max))
                  (kill-new "b)\n")
                  (yank argument)
                  (buffer-string)))))
    (should (equal (yank-into #'emacs-lisp-mode) "(a\n b)\n"))
    (should (equal (yank-into #'emacs-lisp-mode '(4)) "(a\nb)\n"))
    (should (equal (yank-into #'fundamental-mode) "(a\nb)\n"))
    (let ((spacemacs-yank-indent-threshold 2))
      (should (equal (yank-into #'emacs-lisp-mode) "(a\nb)\n")))
    (let ((spacemacs-indent-sensitive-modes '(emacs-lisp-mode)))
      (should (equal (yank-into #'emacs-lisp-mode) "(a\nb)\n")))))

(ert-deftest spacemacs-defaults-insert-lines-keeping-point ()
  (dolist (case '(("i j" "(progn\n  ab\n\n\n  cd)\n")
                  ("i J" "(progn\n  ab\n\n\n  cd)\n")
                  ("i k" "(progn\n\n\n  ab\n  cd)\n")
                  ("i K" "(progn\n\n\n  ab\n  cd)\n")))
    (cl-destructuring-bind (keys expected) case
      (ert-info (keys)
        (defaults-test--in-buffer #'emacs-lisp-mode "(progn\n  ab\n  cd)\n"
          (evil-normal-state)
          (search-forward "a")
          (execute-kbd-macro (kbd (concat "2 SPC " keys)))
          (should (equal (buffer-string) expected))
          (should (looking-at-p "b$")))))))

(ert-deftest spacemacs-defaults-join-and-split-lines ()
  (defaults-test--in-buffer #'emacs-lisp-mode "(a\nb\nc)\n"
    (spacemacs/evil-goto-next-line-and-indent 2)
    (should (equal (buffer-string) "(a\n b\n c)\n"))
    (should (looking-at-p "c)")))
  (defaults-test--in-buffer #'emacs-lisp-mode "(a \"one two\")\n"
    (smartparens-mode 1)
    (search-forward "one ")
    (spacemacs/split-and-new-line)
    (should (equal (buffer-string) "(a \"one \"\n   \"two\")\n"))))

(ert-deftest spacemacs-defaults-push-mark-before-line-jumps ()
  (defaults-test--in-buffer #'fundamental-mode "abc def\n"
    (evil-normal-state)
    (goto-char 4)
    (defaults-test--leader "j $")
    (should (looking-at-p "f$"))
    (should (= (mark t) 4))
    (defaults-test--leader "j 0")
    (should (bobp))
    (should (= (mark t) 7))))

(ert-deftest spacemacs-defaults-line-ending-conversion ()
  (defaults-test--with-file file "a.txt" "a\nb\n"
    (cl-flet ((bytes () (with-temp-buffer
                          (set-buffer-multibyte nil)
                          (insert-file-contents-literally file)
                          (buffer-string))))
      (with-current-buffer (find-file-noselect file)
        (spacemacs/unix2dos)
        (save-buffer)
        (should (equal (bytes) "a\r\nb\r\n"))
        (spacemacs/dos2unix)
        (save-buffer)
        (should (equal (bytes) "a\nb\n"))))))

(ert-deftest spacemacs-defaults-narrow-to-defun-in-an-indirect-buffer ()
  (defaults-test--in-buffer #'emacs-lisp-mode
      "(defun one ()\n  1)\n\n(defun two ()\n  2)\n"
    (let ((base (current-buffer)))
      (search-forward "2")
      (which-function-mode 1)
      (unwind-protect
          (progn
            (defaults-test--leader "n F")
            (let ((indirect (window-buffer)))
              (should-not (eq indirect base))
              (should (eq (buffer-base-buffer indirect) base))
              (with-current-buffer indirect
                (should (string-match-p "::two" (buffer-name)))
                (should (equal (string-trim (buffer-string))
                               "(defun two ()\n  2)")))
              (with-current-buffer base
                (should-not (buffer-narrowed-p)))
              (kill-buffer indirect)))
        (which-function-mode -1)))))

(ert-deftest spacemacs-defaults-narrow-to-a-visual-selection-in-an-indirect-buffer ()
  (defaults-test--in-buffer #'fundamental-mode "one\ntwo\nthree\n"
    (let ((base (current-buffer)))
      (evil-normal-state)
      (execute-kbd-macro (kbd "V j SPC n R"))
      (let ((indirect (window-buffer)))
        (should (eq (buffer-base-buffer indirect) base))
        (unwind-protect
            (progn
              (should (equal (with-current-buffer indirect (buffer-string))
                             "one\ntwo\n"))
              ;; Else Evil fails after each command, as the region has moved to
              ;; the other buffer.
              (with-current-buffer base
                (should (eq evil-state 'normal))
                (should-not (buffer-narrowed-p))))
          (kill-buffer indirect)))
      ;; A block cannot be shown alone.
      (switch-to-buffer base)
      (evil-normal-state)
      (goto-char (point-min))
      (evil-visual-block)
      (should-error (spacemacs/narrow-to-region-indirect-buffer)
                    :type 'user-error)
      (evil-normal-state))))

;;; spacemacs-defaults-utest.el ends here
