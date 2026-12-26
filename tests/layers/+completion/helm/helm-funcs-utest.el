;;; helm-funcs-utest.el --- Helm layer tests -*- lexical-binding: t; -*-

;; Run after initializing the Helm layer in an isolated Emacs.

(require 'ert)
(require 'helm)

(defun helm-funcs-test--key (keys)
  (lookup-key spacemacs-default-map (kbd keys)))

(ert-deftest spacemacs-helm-search-current-buffer-keys ()
  (dolist (binding '(("s s" . lazy-helm/spacemacs/helm-occur)
                     ("s S" . lazy-helm/spacemacs/helm-occur-region-or-symbol)))
    (should (eq (helm-funcs-test--key (car binding)) (cdr binding)))
    (should (evil-get-command-property (cdr binding) :jump))))

(ert-deftest spacemacs-helm-search-tool-has-a-command ()
  (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t)))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-file-do" '("rg" "ack" "ag" "grep") nil)
                'spacemacs/helm-file-do-ag))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-files-do" '("rg" "ag") t)
                'spacemacs/helm-files-do-rg-region-or-symbol))
    (should-error (spacemacs//helm-do-search-find-tool
                   "helm-file-do" '("rg") nil)
                  :type 'user-error))
  (cl-letf (((symbol-function 'executable-find)
             (lambda (tool &rest _) (equal tool "ag"))))
    (should (eq (spacemacs//helm-do-search-find-tool
                 "helm-dir-do" '("rg" "ag") nil)
                'spacemacs/helm-dir-do-ag))))

(ert-deftest spacemacs-helm-lazy-commands-keep-the-prefix-argument ()
  (let (received)
    (cl-letf (((symbol-function 'spacemacs/set-leader-keys) #'ignore)
              ((symbol-function 'helm-funcs-test-command)
               (lambda (arg) (interactive "P") (push arg received))))
      (eval '(spacemacs||set-helm-key "o" helm-funcs-test-command) t)
      (let ((prefix-arg '(4)))
        (command-execute 'lazy-helm/helm-funcs-test-command))
      (command-execute 'lazy-helm/helm-funcs-test-command)
      (should (equal received '(nil (4)))))))

(ert-deftest spacemacs-helm-delayed-keys-override-only-the-defaults ()
  (cl-letf (((symbol-function 'dotspacemacs/user-config)
             (lambda ()
               (spacemacs/set-leader-keys
                 "hdk" 'ignore
                 dotspacemacs-emacs-command-key 'ignore))))
    (run-hooks 'emacs-startup-hook))
  (should (eq (helm-funcs-test--key "h d a") 'lazy-helm/helm-apropos))
  ;; A dotfile reload evaluates the default bindings again.
  (spacemacs/set-leader-keys "hda" 'apropos-command)
  (let ((key (helm-funcs-test--key "h d k")))
    (run-hooks 'configuration-layer-post-load-hook)
    (spacemacs/set-leader-keys "hdk" key))
  ;; Installing a layer lazily runs this hook too, but not the user-config.
  (should (eq (helm-funcs-test--key dotspacemacs-emacs-command-key) 'ignore))
  (should (eq (helm-funcs-test--key "h d a") 'lazy-helm/helm-apropos))
  (should (eq (helm-funcs-test--key "h d F") 'lazy-helm/spacemacs/helm-faces))
  (should (eq (helm-funcs-test--key "f e l") 'find-library))
  (should (eq (helm-funcs-test--key "h d t") 'describe-text-properties))
  (should (eq (helm-funcs-test--key "h d T") 'lazy-helm/describe-theme))
  (should (eq (helm-funcs-test--key "h d k") 'ignore)))

(ert-deftest spacemacs-helm-ag-output-uses-a-pipe ()
  (skip-unless (not (memq system-type '(windows-nt ms-dos))))
  (let* ((output "")
         (proc (spacemacs//helm-ag-pipe-output
                (lambda (_dir)
                  (start-file-process
                   "helm-funcs-test" nil "sh" "-c"
                   "test -t 0 && echo tty-in; test -t 1 || echo pipe-out"))
                default-directory)))
    (set-process-filter proc (lambda (_ string)
                               (setq output (concat output string))))
    (while (accept-process-output proc 5))
    (should (equal output "tty-in\npipe-out\n"))))

(ert-deftest spacemacs-helm-sessions-restore-the-display ()
  "The display settings survive nested, resumed and failed sessions."
  (dolist (session '((prepare restore)
                     ;; nested
                     (prepare prepare restore restore)
                     ;; nested resume, which does not run the init hook
                     (prepare restore restore)
                     ;; failed before the cleanup, followed by another session
                     (prepare prepare restore)
                     ;; resumed
                     (restore)))
    (let ((display-buffer-alist '(("a" (display-buffer-same-window))))
          (popwin-mode t)
          spacemacs--helm-display-state)
      (cl-letf (((symbol-function 'popwin-mode)
                 (lambda (&optional arg) (setq popwin-mode (not (eql arg -1))))))
        (dolist (step session)
          (pcase step
            ('prepare (spacemacs//helm-prepare-display)
                      (should-not display-buffer-alist))
            ('restore (spacemacs//helm-restore-display)))))
      (ert-info ((format "%S" session))
        (should popwin-mode)
        (should (equal display-buffer-alist
                       '(("a" (display-buffer-same-window)))))))))

(ert-deftest spacemacs-helm-transient-state-actions ()
  (let (selected)
    (cl-letf (((symbol-function 'helm-select-nth-action)
               (lambda (n) (push n selected))))
      (dotimes (n 10)
        (funcall (intern (format "spacemacs/helm-action-%d" (1+ n))))))
    (should (equal (nreverse selected) (number-sequence 0 9)))))

;;; helm-funcs-utest.el ends here
