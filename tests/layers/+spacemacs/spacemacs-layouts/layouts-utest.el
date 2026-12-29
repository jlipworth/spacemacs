;;; layouts-utest.el --- Layout switching and killing tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs with persp-mode and dash on the load
;; path: emacs -Q --batch -L PERSP -L DASH -l FILE -f ert-run-tests-batch-and-exit
(require 'ert)
(require 'cl-lib)
(require 'use-package)
(require 'dash)

(defvar dotspacemacs-default-layout-name "Default")
(defvar dotspacemacs-auto-resume-layouts nil)
(defvar dotspacemacs-display-default-layout nil)
(defvar dotspacemacs-auto-generate-layout-names nil)
(defvar spacemacs-force-resume-layouts nil)
(defvar spacemacs-cache-directory)
(let ((dir (file-name-as-directory (make-temp-file "layouts-" t))))
  (setq spacemacs-cache-directory dir)
  ;; Only ever delete DIR, not the current value of the variable.
  (add-hook 'kill-emacs-hook (lambda () (delete-directory dir t))))

;; Only the parts of `spacemacs-layouts/init-persp-mode' that need the core.
(defmacro spacemacs|transient-state-format-hint (&rest _))
(defmacro spacemacs|define-transient-state (&rest _))
(defmacro spacemacs|hide-lighter (&rest _))
(defalias 'spacemacs/defer-until-after-user-config #'ignore)
(defalias 'spacemacs/declare-prefix #'ignore)
(defalias 'spacemacs/set-leader-keys #'ignore)

(let* ((root (expand-file-name "../../../../"
                               (file-name-directory (or load-file-name buffer-file-name))))
       (layer (expand-file-name "layers/+spacemacs/spacemacs-layouts/" root)))
  (load (expand-file-name "core/core-funcs.el" root) nil t)
  (dolist (file '("config.el" "funcs.el" "packages.el"))
    (load (expand-file-name file layer) nil t)))
(spacemacs-layouts/init-persp-mode)
(require 'persp-mode)
(setq persp-auto-save-opt 0)
(persp-mode)

(defvar layouts-test-var 'initial)

(defmacro layouts-test-with-layouts (&rest body)
  "Run BODY, then return to the default layout and remove the others."
  (declare (indent 0))
  `(let ((persp-autokill-buffer-on-remove 'kill-weak)
         ;; Tests may kill a buffer of another layout, don't ask about it.
         (persp-kill-foreign-buffer-behaviour 'kill)
         (spacemacs--layout-local-map (make-hash-table :test 'equal))
         (spacemacs--layout-local-variables '((layouts-test-var . initial))))
     (setq layouts-test-var 'initial)
     (unwind-protect (progn ,@body)
       (persp-switch persp-nil-name)
       (dolist (name (persp-names))
         (unless (equal name persp-nil-name)
           (persp-kill-without-buffers name))))))

(defmacro layouts-test-choosing (name &rest body)
  "Run BODY while the layout prompt returns NAME, or quits if it is nil."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'persp-read-persp)
              (lambda (&rest _) (or ,name (signal 'quit nil)))))
     ,@body))

(ert-deftest spacemacs-layouts-local-variables-follow-the-layout ()
  (layouts-test-with-layouts
    (persp-switch "A")
    (setq layouts-test-var 'a)
    (persp-switch "B")
    (should (eq layouts-test-var 'initial))
    (setq layouts-test-var 'b)
    (persp-switch "A")
    (should (eq layouts-test-var 'a))
    ;; Switching to the current layout keeps its values.
    (persp-switch "A")
    (should (eq layouts-test-var 'a))))

(ert-deftest spacemacs-layouts-local-variables-follow-a-prompted-switch ()
  (layouts-test-with-layouts
    (persp-switch "A")
    (setq layouts-test-var 'a)
    (persp-switch "B")
    (setq layouts-test-var 'b)
    (layouts-test-choosing "A" (persp-switch nil))
    (should (eq layouts-test-var 'a))
    (layouts-test-choosing nil
      (should (eq 'quit (condition-case nil (persp-switch nil) (quit 'quit)))))
    (should (eq layouts-test-var 'a))
    (persp-switch "B")
    (should (eq layouts-test-var 'b))))

(ert-deftest spacemacs-layouts-local-variables-after-killing-a-layout ()
  (layouts-test-with-layouts
    (setq layouts-test-var 'default)
    (persp-switch "A")
    (setq layouts-test-var 'a)
    (persp-kill "A")
    (should (eq layouts-test-var 'default))
    ;; A new layout does not inherit from a killed one with the same name.
    (persp-switch "A")
    (should (eq layouts-test-var 'initial))))

(ert-deftest spacemacs-layouts-local-variables-ignore-other-frames ()
  (layouts-test-with-layouts
    (persp-switch "A")
    (setq layouts-test-var 'a)
    (run-hook-with-args 'persp-before-switch-functions "B" 'another-frame)
    (should (eq layouts-test-var 'a))))

(ert-deftest spacemacs-layouts-last-layout-survives-selecting-the-current-one ()
  (layouts-test-with-layouts
    (persp-switch "A")
    (persp-switch "B")
    (persp-switch "B")
    (spacemacs/jump-to-last-layout)
    (should (equal (spacemacs//current-layout-name) "A"))
    (spacemacs/jump-to-last-layout)
    (should (equal (spacemacs//current-layout-name) "B"))))

(defun layouts-test-add-buffers (&rest names)
  "Create buffers NAMES in the current layout and return them."
  (mapcar (lambda (name)
            (let ((buffer (get-buffer-create name)))
              (persp-add-buffer buffer (get-current-persp) nil nil)
              buffer))
          names))

(ert-deftest spacemacs-layouts-never-kill-the-default-layout ()
  "The default layout contains every buffer, so killing it would kill them all."
  (layouts-test-with-layouts
    (let ((free (get-buffer-create "free")) in-a)
      (persp-switch "A")
      (setq in-a (car (layouts-test-add-buffers "in-a")))
      (persp-switch persp-nil-name)
      (cl-letf (((symbol-function 'yes-or-no-p)
                 (lambda (_) (error "Unexpected question"))))
        (spacemacs/layouts-ts-kill)
        (spacemacs/layouts-ts-close)
        (should (buffer-live-p free))
        (should (buffer-live-p in-a))
        (should (persp-contain-buffer-p in-a (persp-get-by-name "A")))
        ;; Other layouts selected together with it are still handled.
        (spacemacs//kill-layouts (list persp-nil-name "A"))
        (should (buffer-live-p free))
        (should-not (buffer-live-p in-a))
        (should-not (persp-with-name-exists-p "A")))
      (kill-buffer free))))

(ert-deftest spacemacs-layouts-custom-layouts-never-share-a-key ()
  (let (spacemacs--custom-layout-alist messages)
    (cl-letf (((symbol-function 'spacemacs-buffer/message)
               (lambda (&rest args) (push (apply #'format args) messages))))
      ;; Both are expanded before the first one is evaluated.
      (eval (macroexpand-all
             '(progn
               (spacemacs|define-custom-layout "@Test" :binding "t" :body nil)
               (spacemacs|define-custom-layout "@Test" :binding "t" :body nil)
               (spacemacs|define-custom-layout "@Mail" :binding "m" :body nil)
               (spacemacs|define-custom-layout "@Other" :binding "t" :body nil)))
            t))
    (should (equal spacemacs--custom-layout-alist
                   '(("t" . "@Other") ("m" . "@Mail"))))
    (should (equal messages
                   '("Replacing existing binding \"t\" for @Test with @Other")))))

(ert-deftest spacemacs-layouts-close-keeps-and-kill-kills-buffers ()
  (layouts-test-with-layouts
    (let (a b shared)
      (persp-switch "B")
      (setq shared (car (layouts-test-add-buffers "shared")))
      (persp-switch "A")
      (setq a (car (layouts-test-add-buffers "a" "shared")))
      (spacemacs/layouts-ts-close)
      (should (buffer-live-p a))
      (persp-switch "A")
      (setq b (car (layouts-test-add-buffers "b" "shared")))
      (spacemacs/layouts-ts-kill)
      (should-not (buffer-live-p b))
      (should (buffer-live-p shared))
      (mapc #'kill-buffer (list a shared)))))

(ert-deftest spacemacs-layouts-close-and-kill-other-without-helm ()
  (cl-letf (((symbol-function 'spacemacs/layouts-transient-state/body) #'ignore)
            ((symbol-function 'spacemacs/ivy-spacemacs-layout-close-other)
             (lambda () (interactive) 'close))
            ((symbol-function 'spacemacs/ivy-spacemacs-layout-kill-other)
             (lambda () (interactive) 'kill)))
    ;; Ivy
    (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
               (lambda (layer) (eq layer 'ivy))))
      (spacemacs/layouts-ts-close-other)
      (spacemacs/layouts-ts-kill-other))
    ;; Neither Helm nor Ivy: the default layout is not offered.
    (cl-letf (((symbol-function 'configuration-layer/layer-used-p) #'ignore)
              ((symbol-function 'completing-read)
               (lambda (_prompt names &rest _)
                 (should (equal names '("A")))
                 "A")))
      (layouts-test-with-layouts
        (persp-switch "A")
        (let ((buffer (car (layouts-test-add-buffers "a"))))
          (persp-switch persp-nil-name)
          (spacemacs/layouts-ts-close-other)
          (should-not (persp-with-name-exists-p "A"))
          (should (buffer-live-p buffer))
          (persp-switch "A")
          (persp-add-buffer buffer (get-current-persp) nil nil)
          (persp-switch persp-nil-name)
          (spacemacs/layouts-ts-kill-other)
          (should-not (persp-with-name-exists-p "A"))
          (should-not (buffer-live-p buffer)))))))

(defvar helm-quit-hook nil)
(defvar projectile-switch-project-action #'ignore)
(defvar projectile-completion-system nil)
(defvar projectile-after-switch-project-hook nil)

(ert-deftest spacemacs-layouts-quit-helm-project-removes-the-layout ()
  "Quitting Helm runs the existing hooks and removes the new layout."
  (dolist (action (list #'spacemacs//helm-persp-switch-project-action
                        (spacemacs//helm-persp-switch-project-action-maker #'ignore)))
    (layouts-test-with-layouts
      (let* (ran
             (helm-quit-hook (list (lambda () (setq ran t)))))
        (cl-letf (((symbol-function 'projectile-switch-project-by-name)
                   (lambda (&rest _) (run-hooks 'helm-quit-hook))))
          (funcall action "~/project/"))
        (should ran)
        (should-not (persp-with-name-exists-p "~/project/"))))))

(ert-deftest spacemacs-layouts-ivy-actions-spare-the-default-layout ()
  (load (expand-file-name "../../../../layers/+completion/ivy/funcs.el"
                          (file-name-directory (symbol-file 'layouts-test-var)))
        nil t)
  (layouts-test-with-layouts
    (let ((free (get-buffer-create "free")))
      (persp-switch "A")
      (persp-switch persp-nil-name)
      (dolist (action '(spacemacs/ivy-persp-close-action
                        spacemacs/ivy-persp-kill-action))
        (funcall action persp-nil-name)
        (should (buffer-live-p free)))
      (spacemacs/ivy-persp-close-action "A")
      (should-not (persp-with-name-exists-p "A"))
      (kill-buffer free))))

(ert-deftest spacemacs-layouts-kill-with-a-dedicated-window ()
  (dolist (keep-buffers '(nil t))
    (layouts-test-with-layouts
      (persp-switch "A")
      (let ((buffer (get-buffer-create "layouts-dedicated")))
        (persp-add-buffer buffer)
        (set-window-buffer nil buffer)
        (set-window-dedicated-p nil t)
        (unwind-protect
            (progn
              (spacemacs//kill-layouts '("A") keep-buffers)
              (should-not (member "A" (persp-names)))
              (should (eq (and keep-buffers t) (and (buffer-live-p buffer) t))))
          (set-window-dedicated-p nil nil)
          (when (buffer-live-p buffer) (kill-buffer buffer)))))))

(defmacro layouts-test-with-window-layout (&rest body)
  "Run BODY with two windows: `own' shows layout B, `other' layout A of the frame.
The buffers `a' and `b' belong to these layouts, `shared' to both."
  (declare (indent 0))
  `(layouts-test-with-layouts
     (let ((a (get-buffer-create "layouts-a"))
           (b (get-buffer-create "layouts-b"))
           (shared (get-buffer-create "layouts-shared")))
       (persp-switch "B")
       (persp-add-buffer (list b shared) (persp-get-by-name "B") nil)
       (persp-switch "A")
       (persp-add-buffer (list a shared) (persp-get-by-name "A") nil)
       (delete-other-windows)
       (let* ((other (selected-window))
              (own (split-window)))
         (unwind-protect
             (progn
               (set-window-buffer other a)
               (set-window-buffer own b)
               (set-window-persp (persp-get-by-name "B") own)
               (should (equal (safe-persp-name (get-current-persp nil own)) "B"))
               (should (persp-contain-buffer-p shared (persp-get-by-name "A")))
               (should (persp-contain-buffer-p shared (persp-get-by-name "B")))
               ,@body)
           (dolist (window (window-list))
             (set-window-dedicated-p window nil))
           (when (window-live-p own)
             (clear-window-persp own)
             (when (window-live-p other) (delete-window own)))
           (mapc #'kill-buffer (list a b shared)))))))

(ert-deftest spacemacs-layouts-kill-a-window-layout-keeps-other-dedicated-windows ()
  (dolist (selected '(own other))
    (layouts-test-with-window-layout
      (set-window-dedicated-p other t)
      (set-window-dedicated-p own t)
      (select-window (if (eq selected 'own) own other))
      (spacemacs//kill-layouts '("B") t)
      (should-not (member "B" (persp-names)))
      (should (eq (window-buffer other) a))
      (should (window-dedicated-p other)))))

(ert-deftest spacemacs-layouts-kill-a-frame-layout-from-a-window-layout ()
  (dolist (own-buffer '(b shared))
    (layouts-test-with-window-layout
      (set-window-buffer own (if (eq own-buffer 'b) b shared))
      (set-window-dedicated-p other t)
      (set-window-dedicated-p own t)
      (select-window own)
      (spacemacs//kill-layouts '("A") t)
      (should-not (member "A" (persp-names))))))

(ert-deftest spacemacs-layouts-mode-line-name-does-not-ask-a-remote-host ()
  (spacemacs-layouts/pre-init-spaceline)
  (require 'spaceline-segments)
  (let* ((local (file-name-as-directory (make-temp-file "layouts-project-" t)))
         (file-name-handler-alist
          (cons (cons "\\`/layouts-test:"
                      (lambda (operation &rest args)
                        (pcase operation
                          ('file-remote-p "/layouts-test:")
                          ('file-directory-p (error "Asked the remote host"))
                          (_ (let ((file-name-handler-alist nil))
                               (apply operation args))))))
                file-name-handler-alist))
         (default-directory "/layouts-test:/srv/")
         (spaceline-display-default-perspective nil))
    (unwind-protect
        (cl-flet ((shown (name)
                    (cl-letf (((symbol-function 'safe-persp-name) (lambda (_) name)))
                      (when-let* ((text (eval (get 'spaceline-persp-name-p :code)
                                              '((active . t)))))
                        (should (eq (get-text-property 0 'face text) 'bold))
                        (substring-no-properties text)))))
          (should (equal (shown "@Proj") "@Proj"))
          (should (equal (shown "/layouts-test:/srv/app/") "app"))
          (should (equal (shown local)
                         (file-name-nondirectory (directory-file-name local))))
          (should (equal (shown "/no/such/directory") "/no/such/directory"))
          (should-not (shown persp-nil-name))
          (let ((spaceline-display-default-perspective t))
            (should (equal (shown persp-nil-name) persp-nil-name))))
      (delete-directory local t))
    ;; Loading the layers again keeps the segment of the user.
    (let ((plist (symbol-plist 'spaceline-persp-name-p)))
      (unwind-protect
          (progn
            (eval '(spaceline-define-segment persp-name "mine") t)
            (let ((code (get 'spaceline-persp-name-p :code)))
              (spacemacs-layouts/pre-init-spaceline)
              (should (equal (get 'spaceline-persp-name-p :code) code))))
        (setplist 'spaceline-persp-name-p plist)))))
