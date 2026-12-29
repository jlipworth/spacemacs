;;; core-keybindings-ftest.el --- Tests for the leader keys -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(defun core-keybindings-test--load (&rest forms)
  "Load a file with FORMS, like a package."
  (let ((file (make-temp-file "core-keybindings" nil ".el")))
    (unwind-protect
        (progn
          (with-temp-file file (dolist (form forms) (prin1 form (current-buffer))))
          (load file nil t))
      (delete-file file))))

(defun core-keybindings-test--states ()
  "Return the commands of `SPC m t a' and its variants in each state."
  (cl-loop for (state . keys) in '((evil-normal-state "SPC m t a" ", t a")
                                   (evil-insert-state "M-m m t a" "C-M-m t a")
                                   (evil-emacs-state "M-m m t a" "C-M-m t a"))
           do (funcall state)
           append (mapcar (lambda (key) (key-binding (kbd key))) keys)))

(ert-deftest core-keybindings-minor-mode-keys-survive-loading-the-mode ()
  (let ((mode 'core-keybindings-test-mode))
    (autoload mode "core-keybindings-test")
    (spacemacs/set-leader-keys-for-minor-mode mode "ta" #'ignore)
    (with-temp-buffer
      (evil-local-mode 1)
      (should-not (memq #'ignore (core-keybindings-test--states)))
      ;; Another file may define only the variable.
      (core-keybindings-test--load `(defvar ,mode nil))
      (core-keybindings-test--load
       `(defvar ,(intern (format "%s-map" mode))
          (define-keymap "C-c z" #'forward-char))
       `(define-minor-mode ,mode "Test." :lighter nil))
      (funcall mode 1)
      (should (equal (core-keybindings-test--states) (make-list 6 #'ignore)))
      (should (eq (key-binding (kbd "C-c z")) #'forward-char))
      ;; Keys that are added later, as by a reload of the dotfile.
      (spacemacs/set-leader-keys-for-minor-mode mode "tb" #'forward-line)
      (evil-insert-state)
      (should (eq (key-binding (kbd "C-M-m t b")) #'forward-line))
      (core-keybindings-test--load '(ignore))
      (should (= 2 (cl-count mode minor-mode-map-alist :key #'car)))
      (funcall mode -1)
      (should-not (memq #'ignore (core-keybindings-test--states))))))

(ert-deftest core-keybindings-minor-mode-keys-are-added-once-by-nested-loads ()
  (let ((mode 'core-keybindings-test-nested-mode))
    (spacemacs/set-leader-keys-for-minor-mode mode "ty" #'ignore)
    (letrec ((load-another (lambda (_file)
                             (remove-hook 'after-load-functions load-another)
                             (core-keybindings-test--load '(ignore)))))
      ;; It runs before the function that adds the keys.
      (add-hook 'after-load-functions load-another)
      (core-keybindings-test--load `(define-minor-mode ,mode "Test.")))
    (should (= 1 (cl-count mode minor-mode-map-alist :key #'car)))))

(ert-deftest core-keybindings-minor-mode-keeps-its-initial-value ()
  (custom-set-variables '(core-keybindings-test-saved-mode t))
  (dolist (mode '(core-keybindings-test-saved-mode core-keybindings-test-on-mode))
    (spacemacs/set-leader-keys-for-minor-mode mode "tz" #'ignore))
  (core-keybindings-test--load
   '(define-minor-mode core-keybindings-test-saved-mode "Test." :global t)
   '(define-minor-mode core-keybindings-test-on-mode "Test." :init-value t))
  (should (default-value 'core-keybindings-test-saved-mode))
  (should (default-value 'core-keybindings-test-on-mode)))

(ert-deftest core-keybindings-describe-key-works-before-the-mode-is-loaded ()
  (spacemacs/set-leader-keys-for-minor-mode 'core-keybindings-test-unloaded-mode
    "ta" #'ignore)
  (require 'window-purpose nil t)       ; an interactive session has it
  (save-window-excursion
    (describe-key (kbd "C-f"))
    (with-current-buffer (help-buffer)
      (should (string-match-p "C-f runs the command" (buffer-string))))))

;;; core-keybindings-ftest.el ends here
