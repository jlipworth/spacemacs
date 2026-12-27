;;; git-loading-utest.el --- The git layer in a started Spacemacs -*- lexical-binding: t; -*-

;; CI: full configuration

;; No git process is started: what would run one is replaced.

(require 'cl-lib)
(require 'ert)

(defvar git-magit-status-fullscreen)
(defvar magit-buffer-diff-args)
(defvar magit-bury-buffer-function)
(defvar magit-display-buffer-function)
(defvar git-timemachine-mode)
(defvar git-link-open-in-browser)
(defvar git-link-use-commit)

;; Set before anything loads Magit, as `dotspacemacs-configuration-layers' does.
(defconst git-loading-test--loaded-at-start (featurep 'magit))
(defconst git-loading-test--main-keys
  (mapcar (lambda (keys)
            (let ((command (lookup-key spacemacs-default-map (kbd keys))))
              (list keys command (commandp command))))
          '("g s" "g S" "g U" "g m" "g f l")))
(setq git-magit-status-fullscreen t)

(ert-deftest git-configuration-applies-when-magit-is-loaded ()
  (should-not git-loading-test--loaded-at-start)
  (require 'magit)
  (should (eq magit-display-buffer-function
              #'magit-display-buffer-fullframe-status-v1))
  (should (eq (lookup-key magit-status-mode-map (kbd "C-S-w"))
              'spacemacs/magit-toggle-whitespace))
  ;; Confirm and abort a commit message with the major mode leader key.
  (with-temp-buffer
    (text-mode)
    (require 'with-editor)
    (with-editor-mode 1)
    (evil-normal-state)
    (should (eq (key-binding (kbd ", ,")) 'with-editor-finish))
    (should (eq (key-binding (kbd ", c")) 'with-editor-finish))
    (should (eq (key-binding (kbd ", k")) 'with-editor-cancel))
    (should (eq (key-binding (kbd ", a")) 'with-editor-cancel)))
  ;; The same keys choose a commit from a log, or none.
  (with-temp-buffer
    (magit-log-select-mode)
    (evil-normal-state)
    (should (eq (key-binding (kbd ", ,")) 'magit-log-select-pick))
    (should (eq (key-binding (kbd ", c")) 'magit-log-select-pick))
    (should (eq (key-binding (kbd ", k")) 'magit-log-select-quit))
    (should (eq (key-binding (kbd ", a")) 'magit-log-select-quit)))
  ;; Leaving the status buffer brings the windows back.
  (should (eq magit-bury-buffer-function 'magit-restore-window-configuration))
  ;; evil-surround would take the keys which stage single lines.
  (require 'evil-surround)
  (global-evil-surround-mode 1)
  (with-temp-buffer
    (text-mode)
    (should evil-surround-mode))
  (with-temp-buffer
    (magit-status-mode)
    (should-not evil-surround-mode)))

(ert-deftest git-main-keys-work-before-magit-is-loaded ()
  (should-not git-loading-test--loaded-at-start)
  (should (equal git-loading-test--main-keys
                 '(("g s" magit-status t)
                   ("g S" magit-stage-files t)
                   ("g U" magit-unstage-files t)
                   ("g m" magit-dispatch t)
                   ("g f l" magit-log-buffer-file t)))))

(ert-deftest git-commit-messages-show-the-fill-column ()
  (require 'git-commit)
  (should (memq 'display-fill-column-indicator-mode
                (default-value 'git-commit-mode-hook))))

(ert-deftest git-layouts-do-not-save-magit-buffers ()
  (require 'persp-mode)
  (require 'magit)
  (let ((filter (lambda (buffer)
                  (run-hook-with-args-until-success
                   'persp-filter-save-buffers-functions buffer))))
    (with-temp-buffer
      (magit-status-mode)
      (should (funcall filter (current-buffer))))
    (with-temp-buffer
      (text-mode)
      (should-not (funcall filter (current-buffer))))))

(ert-deftest git-toggle-whitespace-keeps-the-other-diff-arguments ()
  (require 'magit)
  (with-temp-buffer
    (setq-local magit-buffer-diff-args '("--stat"))
    (let ((refreshed 0))
      (cl-letf (((symbol-function 'magit-refresh)
                 (lambda () (cl-incf refreshed))))
        (spacemacs/magit-toggle-whitespace)
        (should (equal magit-buffer-diff-args '("-w" "--stat")))
        (spacemacs/magit-toggle-whitespace)
        (should (equal magit-buffer-diff-args '("--stat")))
        (should (= refreshed 2))))))

(ert-deftest git-link-variants-choose-browser-and-commit ()
  "Capital letters only copy the link; `p' links to the commit."
  (require 'git-link)
  (let (seen)
    (cl-letf (((symbol-function 'git-link)
               (lambda () (interactive)
                 (setq seen (list git-link-open-in-browser git-link-use-commit))))
              ((symbol-function 'git-link-commit)
               (lambda () (interactive)
                 (setq seen (list git-link-open-in-browser 'commit)))))
      (pcase-dolist (`(,keys . ,expected)
                     '(("g l l" t nil)
                       ("g l L" nil nil)
                       ("g l p" t t)
                       ("g l P" nil t)
                       ("g l c" t commit)
                       ("g l C" nil commit)))
        (ert-info (keys :prefix "SPC ")
          (let ((git-link-use-commit nil))
            (setq seen nil)
            (call-interactively (lookup-key spacemacs-default-map (kbd keys)))
            (should (equal seen expected))))))))

(ert-deftest git-timemachine-transient-state-loads-on-first-use ()
  (should-not (featurep 'git-timemachine))
  (let ((calls 0))
    (advice-add 'git-timemachine :override
                (lambda (&rest _) (interactive) (cl-incf calls))
                '((name . git-test)))
    (unwind-protect
        (save-window-excursion
          (with-temp-buffer
            (switch-to-buffer (current-buffer))
            (call-interactively (lookup-key spacemacs-default-map (kbd "g t")))
            (should (featurep 'git-timemachine))
            (should (= calls 1))
            (let (moves)
              (cl-letf (((symbol-function 'git-timemachine-show-next-revision)
                         (lambda () (interactive) (push 'next moves)))
                        ((symbol-function 'git-timemachine-show-previous-revision)
                         (lambda () (interactive) (push 'previous moves)))
                        ((symbol-function 'git-timemachine-quit)
                         (lambda () (interactive) (push 'quit moves))))
                (setq-local git-timemachine-mode t)
                (dolist (key '("n" "N" "p" "q"))
                  (call-interactively (key-binding key))))
              ;; Leaving the transient state leaves the old revision, too.
              (should (equal (reverse moves)
                             '(next previous previous quit))))))
      (advice-remove 'git-timemachine 'git-test))))

(ert-deftest git-blame-transient-state-starts-blaming-once ()
  (require 'magit)
  (require 'magit-blame)
  (let ((calls 0))
    (cl-letf (((symbol-function 'magit-blame-addition)
               (lambda (&rest _) (interactive) (cl-incf calls))))
      (dolist (blaming '(nil t))
        (save-window-excursion
          (with-temp-buffer
            (switch-to-buffer (current-buffer))
            (setq-local magit-blame-mode blaming)
            (spacemacs/git-blame-transient-state/body)
            (call-interactively (key-binding "Q"))))))
    (should (= calls 1))))

(ert-deftest git-blame-transient-state-moves-and-quits ()
  (require 'magit-blame)
  (let (calls)
    (cl-letf (((symbol-function 'magit-blame-next-chunk)
               (lambda () (interactive) (push 'next calls)))
              ((symbol-function 'magit-blame-previous-chunk)
               (lambda () (interactive) (push 'previous calls)))
              ((symbol-function 'magit-blame-quit)
               (lambda () (interactive) (push 'quit calls))))
      (save-window-excursion
        (with-temp-buffer
          (switch-to-buffer (current-buffer))
          (setq-local magit-blame-mode t)
          (spacemacs/git-blame-transient-state/body)
          ;; The first `q' closes one of two blames, and the state stays.
          (dolist (key '("n" "p" "q" "n"))
            (call-interactively (key-binding key)))
          (should (equal (reverse calls) '(next previous quit next)))
          (setq-local magit-blame-mode nil)
          (call-interactively (key-binding "q"))
          (should-not hydra-curr-map))))))

(ert-deftest git-files-open-in-git-modes ()
  (pcase-dolist (`(,name . ,mode) '(("/tmp/r/.gitignore" . gitignore-mode)
                                    ("/tmp/r/.git/info/exclude" . gitignore-mode)
                                    ("/tmp/r/.gitconfig" . gitconfig-mode)
                                    ("/tmp/r/.git/config" . gitconfig-mode)
                                    ("/tmp/r/.gitmodules" . gitconfig-mode)
                                    ("/tmp/r/.gitattributes" . gitattributes-mode)))
    (ert-info (name)
      (with-temp-buffer
        (setq buffer-file-name name)
        (set-auto-mode)
        (set-buffer-modified-p nil)
        (should (eq major-mode mode))))))
