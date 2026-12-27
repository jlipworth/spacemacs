;;; auto-completion-utest.el --- Auto-completion layer tests -*- lexical-binding: t; -*-

;; Run after initializing the auto-completion layer in an isolated Emacs.

(require 'ert)

(defun auto-completion-test--expand (mode smartparens)
  "Return `smartparens-mode' inside and after a snippet in a MODE buffer.
SMARTPARENS non-nil means to enable it first."
  (with-temp-buffer
    (funcall mode)
    (spacemacs/load-yasnippet)
    (smartparens-mode (if smartparens 1 -1))
    (yas-expand-snippet "a ${1:b} c$0")
    (yas--post-command-handler)
    (let ((inside smartparens-mode))
      (yas-next-field)
      (yas--post-command-handler)
      (list inside smartparens-mode))))

(ert-deftest spacemacs-snippets-restore-smartparens-per-buffer ()
  (require 'hippie-exp)
  (require 'smartparens)
  (should (equal (auto-completion-test--expand 'emacs-lisp-mode t) '(nil t)))
  (should (equal (auto-completion-test--expand 'text-mode nil) '(nil nil)))
  (should (equal (auto-completion-test--expand 'emacs-lisp-mode t) '(nil t))))

(ert-deftest spacemacs-nested-snippets-restore-smartparens ()
  (require 'hippie-exp)
  (require 'smartparens)
  (with-temp-buffer
    (emacs-lisp-mode)
    (spacemacs/load-yasnippet)
    (smartparens-mode 1)
    (yas-expand-snippet "a ${1:b} c$0")
    (yas-expand-snippet "d ${1:e} f$0")
    (should-not smartparens-mode)
    (yas-next-field)
    (yas--post-command-handler)
    (should-not smartparens-mode)
    (goto-char (point-max))
    (yas--post-command-handler)
    (should smartparens-mode)))

(ert-deftest spacemacs-snippets-work-without-smartparens-loaded ()
  (with-temp-buffer
    (text-mode)
    (setq spacemacs--smartparens-enabled-initially nil)
    (let ((loaded (boundp 'smartparens-mode))
          (value (bound-and-true-p smartparens-mode)))
      (unwind-protect
          (progn
            (when loaded (makunbound 'smartparens-mode))
            (spacemacs//smartparens-disable-before-expand-snippet)
            (spacemacs//smartparens-restore-after-exit-snippet))
        (when loaded (setq smartparens-mode value))))))

(ert-deftest spacemacs-company-popup-keeps-C-k-in-insert-state ()
  (require 'company)
  (let ((binding (lookup-key evil-insert-state-map (kbd "C-k"))))
    (unwind-protect
        (progn
          ;; Killing a buffer that shows a popup starts without an end.
          (run-hook-with-args 'company-completion-started-hook nil)
          (run-hook-with-args 'company-completion-started-hook nil)
          (run-hook-with-args 'company-completion-cancelled-hook nil)
          (should (eq (lookup-key evil-insert-state-map (kbd "C-k")) binding)))
      (define-key evil-insert-state-map (kbd "C-k") binding))))

(defun auto-completion-test--sorted-backend (command &rest _)
  (pcase command
    ('prefix "a")
    ('candidates (list "ac" "ab"))
    ('sorted t)))

(ert-deftest spacemacs-snippets-keep-the-order-of-the-backend ()
  (require 'company)
  (with-temp-buffer
    (emacs-lisp-mode)
    (spacemacs/load-yasnippet)
    (yas-define-snippets 'emacs-lisp-mode '(("aa" "text" "aa")))
    (let* ((auto-completion-enable-snippets-in-popup t)
           (company-backend (spacemacs//show-snippets-in-company
                             'auto-completion-test--sorted-backend)))
      (insert "a")
      (let ((candidates (company-calculate-candidates "a" nil "")))
        (should (equal (seq-take candidates 2) '("ac" "ab")))
        (should (member "aa" (nthcdr 2 candidates))))
      ;; An existing group with snippets is left alone.
      (should (equal (spacemacs//show-snippets-in-company company-backend)
                     company-backend)))))

(ert-deftest spacemacs-text-mode-does-not-load-the-tag-backends ()
  (require 'company)
  (let (backends)
    (cl-letf (((symbol-function 'company-init-backend)
               (lambda (backend) (push backend backends))))
      (with-temp-buffer
        (text-mode)
        (should company-mode)))
    (setq backends (flatten-tree backends))
    (should (memq 'company-files backends))
    (should (memq 'company-dabbrev backends))
    ;; Users can enable this one with `company-dabbrev-code-modes'.
    (should (memq 'company-dabbrev-code backends))
    (should-not (seq-intersection backends '(company-etags company-gtags)))))

(ert-deftest spacemacs-text-mode-backends-are-set-before-company-loads ()
  ;; The emoji layer adds its backend to `text-mode' without loading Company.
  (let ((raw company-backends-text-mode-raw)
        (hook text-mode-hook))
    (unwind-protect
        (progn
          (makunbound 'company-backends-text-mode-raw)
          (cl-letf (((symbol-function 'spacemacs//auto-completion-call-when-idle)
                     #'ignore)
                    ;; Do not run `:config', as if Company were not loaded.
                    ((symbol-function 'eval-after-load) #'ignore))
            (auto-completion/init-company))
          (eval '(spacemacs|add-company-backends
                   :backends company-emoji :modes text-mode)
                t)
          (let ((backends (flatten-tree company-backends-text-mode-raw)))
            (should (memq 'company-emoji backends))
            (should-not (seq-intersection backends
                                          '(company-etags company-gtags)))))
      (setq company-backends-text-mode-raw raw
            text-mode-hook hook))))

(ert-deftest spacemacs-company-RET-and-TAB-follow-the-layer-variables ()
  (require 'company)
  (dolist (case '((complete complete company-complete-selection
                            company-complete-selection nil)
                  (complete cycle company-complete-selection
                            company-complete-common-or-cycle
                            spacemacs//company-complete-common-or-cycle-backward)
                  (nil nil nil nil nil)))
    (pcase-let* ((`(,return ,tab ,on-return ,on-tab ,on-backtab) case)
                 (company-active-map (make-sparse-keymap))
                 (auto-completion-return-key-behavior return)
                 (auto-completion-tab-key-behavior tab))
      (spacemacs//auto-completion-set-RET-key-behavior 'company)
      (spacemacs//auto-completion-set-TAB-key-behavior 'company)
      (ert-info ((format "%S" case))
        (dolist (key (list [return] (kbd "RET")))
          (should (eq (lookup-key company-active-map key) on-return)))
        (dolist (key (list [tab] (kbd "TAB")))
          (should (eq (lookup-key company-active-map key) on-tab)))
        (dolist (key (list [backtab] (kbd "S-<tab>")))
          (should (eq (lookup-key company-active-map key) on-backtab)))))))

(ert-deftest spacemacs-company-popup-has-the-keys-of-the-layer ()
  ;; The keys which loading Company sets up from the default settings.
  (require 'company)
  (pcase-dolist (`(,key . ,command)
                 '(("TAB" . company-complete-common-or-cycle)
                   ("<backtab>"
                    . spacemacs//company-complete-common-or-cycle-backward)
                   ("RET" . company-complete-selection)
                   ("C-j" . company-select-next)
                   ("C-k" . company-select-previous)
                   ("C-l" . company-complete-selection)))
    (ert-info (key)
      (should (eq (lookup-key company-active-map (kbd key)) command))))
  (should (= (default-value 'company-minimum-prefix-length)
             auto-completion-minimum-prefix-length))
  (should (= (default-value 'company-idle-delay) auto-completion-idle-delay)))

(defun auto-completion-test--words (command &optional arg &rest _)
  (pcase command
    ('prefix (company-grab-symbol))
    ('candidates (all-completions arg '("alphabet" "alphanumeric")))))

(defvar auto-completion-test--backends '(auto-completion-test--words)
  "The backends of the buffer in which the popup opens.")

(defun auto-completion-test--type (delay &rest keys)
  "Type KEYS in a buffer with a completion popup for \"al\".
DELAY is the time allowed between the keys of the sequence.  `wait' in KEYS
lets 0.3 seconds pass, and `block' too, but without running timers."
  (save-window-excursion
    (with-temp-buffer
      (switch-to-buffer (current-buffer))
      (text-mode)
      (evil-local-mode 1)
      (evil-insert-state)
      (company-mode 1)
      (setq-local company-backends auto-completion-test--backends)
      (insert "al")
      (evil-local-set-key 'insert [begin-popup]
                          (lambda () (interactive)
                            (company-begin-backend 'auto-completion-test--words)))
      (evil-local-set-key 'insert [wait]
                          (lambda () (interactive) (sleep-for 0.3)))
      (evil-local-set-key 'insert [block]
                          (lambda () (interactive)
                            (let ((end (+ (float-time) 0.3)))
                              (while (< (float-time) end)))))
      (let ((auto-completion-complete-with-key-sequence-delay delay)
            ;; Forget the timers which are still waiting at the end.
            (timer-list (copy-sequence timer-list)))
        ;; In one macro: a new one would close the popup.
        (execute-kbd-macro (vconcat [begin-popup] keys)))
      (company-abort)
      (buffer-substring-no-properties (point-min) (point-max)))))

(ert-deftest spacemacs-key-sequence-completes-the-selection ()
  (require 'company)
  ;; init.el sets the sequence.
  (let ((company-idle-delay nil)
        ;; Emacs 31 would draw the popup in a child frame, which needs a terminal.
        (company-frontends nil)
        (previous (lookup-key evil-insert-state-map "k")))
    ;; The same pause is short for one delay and long for another.
    (dolist (case '((60 (?j ?k) "alphabet")
                    (60 (?j wait ?k) "alphabet")
                    (0.1 (?j wait ?k) "aljk")
                    (0.1 (?j block ?k) "aljk")
                    (0.1 (?j wait) "alj")))
      (pcase-let ((`(,delay ,keys ,text) case))
        (ert-info ((format "%S" case))
          (should (equal (apply #'auto-completion-test--type delay keys) text))
          ;; The second key has its own meaning again.
          (should (eq (lookup-key evil-insert-state-map "k") previous)))))
    ;; A popup opened by hand may have a prefix which is too short to open it.
    (let ((company-minimum-prefix-length 3))
      (should (equal (auto-completion-test--type 60 ?j ?k) "alphabet"))
      ;; Only the backend of the popup completes, whatever the others offer.
      (let (finished)
        (cl-letf (((symbol-function 'auto-completion-test--other)
                   (lambda (command &rest _)
                     (pcase command
                       ('prefix (company-grab-symbol))
                       ('candidates '("alphabet"))
                       ('post-completion (setq finished t))))))
          (let ((auto-completion-test--backends '(auto-completion-test--other)))
            (should (equal (auto-completion-test--type 60 ?j ?k) "alphabet")))
          (should-not finished))))))

(define-derived-mode auto-completion-test-mode prog-mode "Test")

(ert-deftest spacemacs-company-backends-are-set-per-mode ()
  (require 'company)
  (let ((spacemacs-default-company-backends '(company-keywords company-files))
        (auto-completion-enable-snippets-in-popup nil)
        (auto-completion-test-mode-hook nil)
        (default-prefix (default-value 'company-minimum-prefix-length)))
    (eval '(spacemacs|add-company-backends
             :backends company-capf
             :modes auto-completion-test-mode
             :variables company-minimum-prefix-length 7)
          t)
    (with-temp-buffer
      (auto-completion-test-mode)
      (should company-mode)
      (should (equal company-backends
                     '(company-capf company-keywords company-files)))
      (should (= company-minimum-prefix-length 7)))
    (should (= (default-value 'company-minimum-prefix-length) default-prefix))
    (let ((auto-completion-enable-snippets-in-popup t))
      (with-temp-buffer
        (auto-completion-test-mode)
        (should (equal (car company-backends)
                       '(company-capf :with company-yasnippet :separate)))))
    (eval '(spacemacs|disable-company auto-completion-test-mode) t)
    (with-temp-buffer
      (auto-completion-test-mode)
      (should-not company-mode))))

(ert-deftest spacemacs-private-snippets-win-over-bundled-ones ()
  (require 'yasnippet)
  (require 'yasnippet-snippets)
  (let* ((root (file-name-as-directory (make-temp-file "snippets-test" t)))
         (dir (expand-file-name "one" root))
         (other (expand-file-name "two" root))
         (saved yas-snippet-dirs))
    (unwind-protect
        (progn
          ;; The last one replaces a snippet of the layer.
          (dolist (spec `((,dir "kbd" "from-one") (,other "nth" "from-two")
                          (,dir "newp" "from-one" "new-package")))
            (pcase-let ((`(,top ,key ,text ,name) spec))
              (let ((modes (expand-file-name "emacs-lisp-mode" top)))
                (make-directory modes t)
                ;; The name of the bundled snippet with this key.
                (write-region (format "# name: %s\n# key: %s\n# --\n%s"
                                      (or name key) key text)
                              nil (expand-file-name key modes)))))
          (pcase-dolist (`(,value . ,expected)
                         `((,dir . ("from-one" nil "from-one"))
                           ((,dir ,other) . ("from-one" "from-two" "from-one"))))
            (let ((auto-completion-private-snippets-directory value))
              (setq yas-snippet-dirs nil)
              (auto-completion/init-yasnippet)
              (yasnippet-snippets-initialize)
              (yas-reload-all t)
              (cl-loop for key in '("kbd" "nth" "newp")
                       for text in expected
                       do (with-temp-buffer
                            (emacs-lisp-mode)
                            (yas-minor-mode 1)
                            (insert key)
                            (should (yas-expand))
                            (if text
                                (should (equal (buffer-string) text))
                              ;; The bundled snippet.
                              (should (string-prefix-p "(nth " (buffer-string)))))))))
      (setq yas-snippet-dirs saved)
      (yas-reload-all)
      (delete-directory root t))))
