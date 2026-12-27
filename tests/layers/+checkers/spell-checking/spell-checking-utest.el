;;; spell-checking-utest.el --- Tests for the spell-checking layer -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)

(defconst spell-checking-test--root
  (expand-file-name "../../../../"
                    (file-name-directory (or load-file-name buffer-file-name))))

(add-to-list 'load-path (expand-file-name "core/" spell-checking-test--root))
(add-to-list 'load-path (expand-file-name "core/libs/" spell-checking-test--root))
(require 'use-package)
(require 'core-funcs)
(defun spacemacs//create-key-binding-form (&rest _))
(require 'core-toggle)
(defmacro spacemacs|diminish (&rest _))
(defun spacemacs/declare-prefix (&rest _))
(defvar spell-checking-test--keys nil)
(defun spacemacs/set-leader-keys (&rest bindings)
  (setq spell-checking-test--keys (append bindings spell-checking-test--keys)))
(defvar spell-checking-test--state nil)
(defmacro spacemacs|define-transient-state (_name &rest props)
  `(setq spell-checking-test--state ',props))

(dolist (file '("config.el" "funcs.el" "packages.el"))
  (load (expand-file-name (concat "layers/+checkers/spell-checking/" file)
                          spell-checking-test--root)
        nil t))
(setq spell-checking-enable-by-default nil)
(spell-checking/init-flyspell)

(defconst spell-checking-test--undefined
  (cl-remove-if
   (lambda (command)
     (or (commandp command)
         ;; defined by other packages
         (string-match-p "correct\\|transient-state" (symbol-name command))))
   (cl-remove-if #'stringp spell-checking-test--keys))
  "Commands of the layer that do not exist before Flyspell is loaded.")

(defconst spell-checking-test--add-word-error
  ;; there is no word at point, so no spell checker is needed
  (with-temp-buffer
    (condition-case err
        (ignore (spacemacs/add-word-to-dict-session))
      (error err)))
  "Error from adding a word before Flyspell is loaded.")

(ert-deftest spell-checking-keys-work-before-flyspell-is-loaded ()
  (should spell-checking-test--keys)
  (should-not spell-checking-test--undefined)
  (should-not spell-checking-test--add-word-error))

(defun spell-checking-test--commands (leader-key key)
  "Return the commands of LEADER-KEY and of KEY in the transient state."
  (list (cadr (member leader-key spell-checking-test--keys))
        (nth 1 (assoc key (spacemacs/mplist-get-values
                           spell-checking-test--state :bindings)))))

(defmacro spell-checking-test--with-flyspell (&rest body)
  "Run BODY without a spell checker; `mode' records how Flyspell was started."
  (declare (indent 0))
  `(progn
     (require 'flyspell)
     (let (mode)
       (cl-letf (((symbol-function 'flyspell-mode)
                  (lambda (&optional arg)
                    (interactive)
                    (setq mode 'all
                          flyspell-mode (not (and (numberp arg) (< arg 0))))))
                 ((symbol-function 'flyspell-prog-mode)
                  (lambda () (setq mode 'prog flyspell-mode t)))
                 ((symbol-function 'flyspell-mode-off)
                  (lambda () (setq flyspell-mode nil))))
         ,@body))))

(ert-deftest spell-checking-transient-state-checks-only-comments-in-code ()
  (spell-checking-test--with-flyspell
    (let ((enter (plist-get spell-checking-test--state :on-enter)))
      (with-temp-buffer
        (prog-mode)
        (eval enter t)
        (should flyspell-mode)
        (should (eq mode 'prog)))
      (with-temp-buffer
        (text-mode)
        (eval enter t)
        (should flyspell-mode)
        (should (eq mode 'all))))))

(ert-deftest spell-checking-transient-state-t-toggles ()
  (spell-checking-test--with-flyspell
    (let ((toggle (cadr (spell-checking-test--commands "" "t"))))
      (with-temp-buffer
        (text-mode)
        (call-interactively toggle)
        (should flyspell-mode)
        (call-interactively toggle)
        (should-not flyspell-mode)))))

(ert-deftest spell-checking-transient-state-Q-always-disables ()
  (spell-checking-test--with-flyspell
    (let ((quit (nth 1 (assoc "Q" (spacemacs/mplist-get-values
                                   spell-checking-test--state :bindings)))))
      (dolist (enabled '(t nil))
        (with-temp-buffer
          (setq-local flyspell-mode enabled)
          (cl-letf (((symbol-function 'flyspell-mode)
                     (lambda (&optional _) (interactive)
                       (setq flyspell-mode (not flyspell-mode)))))
            (call-interactively quit))
          (should-not flyspell-mode))))))

;; Defined by ispell and flyspell, which the tests load.
(defvar ispell-filter)
(defvar ispell-local-dictionary)
;; Hooks of modes which are not loaded, to bind them dynamically.
(defvar markdown-mode-hook)
(defvar flyspell-mode-hook)
(defvar flyspell-correct-interface)
(defvar auto-dictionary-mode-hook)

(ert-deftest spell-checking-is-on-by-default-only-when-enabled ()
  (dolist (enabled '(t nil))
    (let ((spell-checking-enable-by-default enabled)
          (text-mode-hook nil)
          (prog-mode-hook nil)
          (markdown-mode-hook nil))
      (spell-checking/init-flyspell)
      ;; What the language layers call for their modes.
      (spell-checking/add-flyspell-hook 'markdown-mode-hook)
      (spell-checking-test--with-flyspell
        (pcase-dolist (`(,buffer-mode . ,checked)
                       '((text-mode . all) (prog-mode . prog)))
          (with-temp-buffer
            (setq mode nil)
            (funcall buffer-mode)
            (should (eq mode (and enabled checked)))))
        (setq mode nil)
        (run-hooks 'markdown-mode-hook)
        (should (eq mode (and enabled 'all)))))))

(defmacro spell-checking-test--with-speller (answer &rest body)
  "Run BODY with a spell checker which answers ANSWER for every word.
`sent' lists what was sent to it, without a spell checker process."
  (declare (indent 1))
  `(progn
     (require 'flyspell)
     (let (sent)
       (cl-letf (((symbol-function 'ispell-set-spellchecker-params) #'ignore)
                 ((symbol-function 'flyspell-accept-buffer-local-defs) #'ignore)
                 ((symbol-function 'ispell-accept-buffer-local-defs) #'ignore)
                 ((symbol-function 'ispell-send-string)
                  (lambda (string) (setq sent (append sent (list string)))))
                 ((symbol-function 'accept-process-output)
                  (lambda (&rest _) (setq ispell-filter (list "" ,answer)))))
         ,@body))))

(ert-deftest spell-checking-add-word-at-point-to-a-dictionary ()
  (pcase-dolist (`(,command . ,line)
                 (cl-loop for (leader-key key line) in '(("Sas" "S" "@wrod\n")
                                                         ("Sag" "G" "*wrod\n"))
                          nconc (mapcar (lambda (command) (cons command line))
                                        (spell-checking-test--commands
                                         leader-key key))))
    (spell-checking-test--with-speller "# wrod 0"
      (with-temp-buffer
        (text-mode)
        (insert "a wrod here")
        (goto-char 5)
        (call-interactively command)
        ;; The prefix keeps the word from being read as a command.
        (should (member "^wrod\n" sent))
        (should (member line sent))
        ;; This writes the personal dictionary to its file.
        (should (eq (equal line "*wrod\n")
                    (and (member "#\n" (member line sent)) t)))
        ;; The buffer is not changed, and point stays.
        (should (equal (buffer-string) "a wrod here"))
        (should (= (point) 5))))))

(ert-deftest spell-checking-add-word-to-the-buffer-dictionary ()
  (spell-checking-test--with-speller "# wrod 0"
    (with-temp-buffer
      (text-mode)
      (insert "a wrod here\n")
      (goto-char 5)
      (let ((commands (spell-checking-test--commands "Sab" "B")))
        (should (equal commands (make-list 2 'spacemacs/add-word-to-dict-buffer)))
        (call-interactively (car commands)))
      (should (string-match-p "LocalWords: +wrod" (buffer-string)))
      (should-not (member "*wrod\n" sent)))))

(ert-deftest spell-checking-does-not-add-a-known-word ()
  (spell-checking-test--with-speller "*"
    (with-temp-buffer
      (text-mode)
      (insert "word")
      (goto-char 2)
      (should (equal (cadr (should-error (spacemacs/add-word-to-dict-global)))
                     "word is already in dictionary"))
      (should-not (member "*word\n" sent)))))

(ert-deftest spell-checking-change-dictionary-prefers-auto-dictionary ()
  (let (called)
    (cl-letf (((symbol-function 'ispell-change-dictionary)
               (lambda (&rest _) (interactive) (push 'ispell called)))
              ((symbol-function 'adict-change-dictionary) nil))
      (spell-checking/change-dictionary)
      (cl-letf (((symbol-function 'adict-change-dictionary)
                 (lambda (&rest _) (push 'adict called))))
        (spell-checking/change-dictionary)))
    (should (equal called '(adict ispell)))))

(ert-deftest spell-checking-auto-dictionary-keeps-a-local-dictionary ()
  "A dictionary set for the buffer wins over the guessed one."
  (let ((flyspell-mode-hook nil)
        (auto-dictionary-mode-hook nil)
        used)
    (spell-checking/init-auto-dictionary)
    (should (memq 'auto-dictionary-mode flyspell-mode-hook))
    (cl-letf (((symbol-function 'adict-change-dictionary)
               (lambda (dictionary) (push dictionary used))))
      (with-temp-buffer
        (setq-local ispell-local-dictionary nil)
        (run-hooks 'auto-dictionary-mode-hook)
        (should-not used)
        (setq-local ispell-local-dictionary "francais")
        (run-hooks 'auto-dictionary-mode-hook)
        (should (equal used '("francais")))))))

(ert-deftest spell-checking-toggle-off-stops-auto-dictionary-too ()
  (spell-checking-test--with-flyspell
    (let (argument)
      (cl-letf (((symbol-function 'auto-dictionary-mode)
                 (lambda (arg) (setq argument arg))))
        (with-temp-buffer
          (setq-local flyspell-mode t)
          (spacemacs/toggle-spelling-checking-off)
          (should-not flyspell-mode)
          (should (equal argument -1)))))))

(ert-deftest spell-checking-has-one-correction-menu-per-completion ()
  (dolist (completion '(helm ivy compleseus))
    (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
               (lambda (layer) (eq layer completion))))
      (should (equal (cl-loop for spec in spell-checking-packages
                              for name = (car-safe spec)
                              when (and name
                                        (string-prefix-p "flyspell-correct-"
                                                         (symbol-name name))
                                        (eval (plist-get (cdr spec) :toggle) t))
                              collect name)
                     (list (pcase completion
                             ('helm 'flyspell-correct-helm)
                             ('ivy 'flyspell-correct-ivy)
                             (_ 'flyspell-correct-popup)))))
      ;; Its package makes itself the interface.
      (let ((name (pcase completion
                    ('helm 'flyspell-correct-helm)
                    ('ivy 'flyspell-correct-ivy)
                    (_ 'flyspell-correct-popup)))
            (flyspell-correct-interface nil))
        (funcall (intern (format "spell-checking/init-%s" name)))
        (should (eq flyspell-correct-interface name))))))

(ert-deftest spell-checking-optional-packages-follow-their-variables ()
  (dolist (value '(t nil))
    (let ((spell-checking-enable-auto-dictionary value)
          (enable-flyspell-auto-completion value))
      (dolist (package '(auto-dictionary flyspell-popup))
        (should (eq value (eval (plist-get
                                 (cdr (assq package spell-checking-packages))
                                 :toggle)
                                t))))))
  (let ((flyspell-mode-hook nil))
    (spell-checking/init-flyspell-popup)
    (should (equal flyspell-mode-hook '(flyspell-popup-auto-correct-mode)))))

;;; spell-checking-utest.el ends here
