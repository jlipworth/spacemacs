;;; layouts-workspaces-utest.el --- Layouts and workspaces -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(defvar dotspacemacs-auto-generate-layout-names)
(defvar spacemacs-generic-layout-names)
(defvar spacemacs--custom-layout-alist)
(defvar spacemacs--layouts-autosave-timer)
(defvar layouts-enable-autosave)
(defvar spacemacs-layouts-restrict-spc-tab)
(defvar spacemacs-layouts-restricted-functions)

(defmacro layouts-ws-test (&rest body)
  "Run BODY in the default layout with one window, then remove what it made."
  (declare (indent 0))
  `(let ((persp-autokill-buffer-on-remove 'kill-weak)
         (persp-kill-foreign-buffer-behaviour 'kill)
         (buffers (buffer-list)))
     ;; The startup turns it on.
     (should persp-mode)
     (persp-switch persp-nil-name)
     (delete-other-windows)
     (unwind-protect (progn ,@body)
       (persp-switch persp-nil-name)
       (dolist (name (persp-names))
         (unless (equal name persp-nil-name)
           (persp-kill-without-buffers name)))
       (dolist (slot (cdr (spacemacs//workspace-get-used-slots)))
         (eyebrowse-switch-to-window-config slot)
         (eyebrowse-close-window-config))
       (delete-other-windows)
       (dolist (buffer (buffer-list))
         (unless (or (memq buffer buffers) (minibufferp buffer))
           (let (kill-buffer-query-functions)
             (kill-buffer buffer)))))))

(defun layouts-ws-test-show (name)
  "Show the buffer NAME in the selected window and add it to the layout."
  (let ((buffer (get-buffer-create name)))
    (switch-to-buffer buffer)
    (persp-add-buffer buffer (get-current-persp) nil nil)
    buffer))

(defun layouts-ws-test-shown ()
  (sort (mapcar (lambda (window) (buffer-name (window-buffer window)))
                (window-list nil 'no-minibuf))
        #'string<))

(ert-deftest layouts-ws-each-layout-has-its-own-workspaces ()
  (layouts-ws-test
    (persp-switch "A")
    (layouts-ws-test-show "a1")
    (spacemacs/workspace-switch-or-create 3)
    (layouts-ws-test-show "a3")
    (split-window)
    (persp-switch "B")
    (should (equal (spacemacs//workspace-get-used-slots) '(1)))
    (delete-other-windows)
    (layouts-ws-test-show "b1")
    (persp-switch "A")
    (should (equal (spacemacs//workspace-get-used-slots) '(1 3)))
    (should (= (eyebrowse--get 'current-slot) 3))
    (should (= (count-windows) 2))
    (spacemacs/workspace-switch-or-create 1)
    (should (equal (layouts-ws-test-shown) '("a1")))
    (persp-switch "B")
    (should (equal (layouts-ws-test-shown) '("b1")))))

(ert-deftest layouts-ws-renaming-a-buffer-updates-other-layouts ()
  (layouts-ws-test
    (persp-switch "A")
    (let ((buffer (layouts-ws-test-show "before-rename")))
      (persp-switch "B")
      (with-current-buffer buffer (rename-buffer "after-rename"))
      (persp-switch "A")
      (should (equal (layouts-ws-test-shown) '("after-rename"))))))

(ert-deftest layouts-ws-renaming-a-buffer-updates-other-workspaces ()
  (layouts-ws-test
    (persp-switch "A")
    (let ((buffer (layouts-ws-test-show "before-rename")))
      (spacemacs/workspace-switch-or-create 2)
      (with-current-buffer buffer (rename-buffer "after-rename"))
      ;; The layout knows its workspaces without a switch of the layout.
      (should (equal (persp-parameter 'term-eyebrowse-current-slot
                                      (get-current-persp))
                     2))
      (spacemacs/workspace-switch-or-create 1)
      (should (equal (layouts-ws-test-shown) '("after-rename"))))))

(ert-deftest layouts-ws-closing-keeps-the-buffers-and-killing-does-not ()
  "The keys `d' and `x' of the layouts transient state."
  (layouts-ws-test
    (dolist (case '(("d" . t) ("x" . nil)))
      (persp-switch "A")
      (let ((buffer (layouts-ws-test-show "of-layout")))
        (spacemacs/layouts-transient-state/body)
        (call-interactively (key-binding (car case)))
        (call-interactively (key-binding (kbd "RET")))
        (should-not (persp-with-name-exists-p "A"))
        (should (eq (cdr case) (and (buffer-live-p buffer) t)))))))

(ert-deftest layouts-ws-saved-layouts-come-back-with-their-workspaces ()
  (layouts-ws-test
    (let ((persp-save-dir (file-name-as-directory (make-temp-file "layouts" t)))
          (file "saved"))
      (unwind-protect
          (progn
            (persp-switch "A")
            (switch-to-buffer "*scratch*")
            (persp-add-buffer "*scratch*" (get-current-persp) nil nil)
            (spacemacs/workspace-switch-or-create 2)
            (switch-to-buffer "*scratch*")
            ;; Not saved in the layout by any switch yet.
            (split-window)
            ;; persp-mode converts the windows in a frame of its own, which
            ;; Emacs cannot make in batch mode.
            (cl-letf (((symbol-function 'make-frame)
                       (lambda (&rest _) (selected-frame)))
                      ((symbol-function 'delete-frame) #'ignore))
              (persp-save-state-to-file file))
            (delete-other-windows)
            (spacemacs/eyebrowse-close-window-config)
            (should (equal (spacemacs//workspace-get-used-slots) '(1)))
            (persp-load-state-from-file file)
            (should (equal (spacemacs//current-layout-name) "A"))
            (should (equal (spacemacs//workspace-get-used-slots) '(1 2)))
            (should (= (eyebrowse--get 'current-slot) 2))
            (should (= (count-windows) 2)))
        (delete-directory persp-save-dir t)))))

(ert-deftest layouts-ws-clone-and-close ()
  (layouts-ws-test
    (layouts-ws-test-show "cloned")
    (split-window)
    (spacemacs/clone-workspace)
    (should (equal (spacemacs//workspace-get-used-slots) '(1 2)))
    (should (= (eyebrowse--get 'current-slot) 2))
    (should (equal (layouts-ws-test-shown) '("cloned" "cloned")))
    (spacemacs/eyebrowse-close-window-config)
    (should (equal (spacemacs//workspace-get-used-slots) '(1)))
    ;; The last one stays.
    (spacemacs/eyebrowse-close-window-config)
    (should (equal (spacemacs//workspace-get-used-slots) '(1)))))

(ert-deftest layouts-ws-goto-buffer-goes-to-its-workspace ()
  (layouts-ws-test
    (let ((first (layouts-ws-test-show "in-first")))
      (spacemacs/workspace-switch-or-create 2)
      (spacemacs/goto-buffer-workspace first)
      (should (= (eyebrowse--get 'current-slot) 1))
      (should (eq (window-buffer) first))
      ;; A buffer of no workspace is shown here.
      (let ((other (get-buffer-create "nowhere")))
        (spacemacs/goto-buffer-workspace other)
        (should (= (eyebrowse--get 'current-slot) 1))
        (should (eq (window-buffer) other))))))

(ert-deftest layouts-ws-numbered-switch-selects-or-creates ()
  (layouts-ws-test
    (let ((dotspacemacs-auto-generate-layout-names t)
          (spacemacs-generic-layout-names
           '(("spare1" "spare2") ("second") ("third"))))
      (spacemacs/persp-switch-to-2)
      (should (equal (spacemacs//current-layout-name) "second"))
      (spacemacs/persp-switch-to-1)
      (should (equal (spacemacs//current-layout-name) persp-nil-name))
      (spacemacs/persp-switch-to-2)
      (should (equal (spacemacs//current-layout-name) "second"))
      (spacemacs/layout-switch-to 1)
      (should (equal (spacemacs//current-layout-name) persp-nil-name))
      (spacemacs/layout-switch-to 2)
      (should (equal (spacemacs//current-layout-name) "second"))
      ;; The names of a position may all be taken.
      (persp-add-new "third")
      (should (equal (spacemacs//generate-layout-name 2) "spare1"))
      (persp-add-new "spare1")
      (persp-add-new "spare2")
      (should-not (spacemacs//generate-layout-name 2)))))

(ert-deftest layouts-ws-move-layout-left-and-right ()
  (layouts-ws-test
    (persp-switch "A")
    (persp-switch "B")
    (cl-flet ((order () (persp-names-current-frame-fast-ordered)))
      (let ((names (order)))
        (should (equal names (list persp-nil-name "A" "B")))
        (spacemacs/move-current-persp-left)
        (should (equal (order) (list persp-nil-name "B" "A")))
        (spacemacs/move-current-persp-right)
        (should (equal (order) names))
        ;; Already at the end.
        (spacemacs/move-current-persp-right)
        (should (equal (order) names))))))

(ert-deftest layouts-ws-hint-marks-the-current-layout ()
  (let ((dir (file-name-as-directory (make-temp-file "layout-dir" t))))
    (unwind-protect
        (let ((name (file-name-nondirectory (directory-file-name dir))))
          ;; Project layouts show the name of the directory.
          (should (equal (spacemacs//layout-format-name dir 1 "other")
                         (concat "2:" name)))
          (should (equal (spacemacs//layout-format-name "tenth" 9 "tenth")
                         "[0:tenth]")))
      (delete-directory dir t))))

(ert-deftest layouts-ws-restricted-functions-see-only-the-layout ()
  (layouts-ws-test
    (let ((old spacemacs-layouts-restricted-functions))
      (persp-switch "A")
      (layouts-ws-test-show "in-a-1")
      (persp-switch "B")
      (layouts-ws-test-show "in-b")
      (persp-switch "A")
      (layouts-ws-test-show "in-a-2")
      (unwind-protect
          (progn
            (defun layouts-ws-test-list () (mapcar #'buffer-name (buffer-list)))
            (should (member "in-b" (layouts-ws-test-list)))
            (customize-set-variable 'spacemacs-layouts-restricted-functions
                                    '(layouts-ws-test-list))
            (should (member "in-a-1" (layouts-ws-test-list)))
            (should-not (member "in-b" (layouts-ws-test-list)))
            ;; Removed from the list, it sees everything again.
            (customize-set-variable 'spacemacs-layouts-restricted-functions nil)
            (should (member "in-b" (layouts-ws-test-list))))
        (customize-set-variable 'spacemacs-layouts-restricted-functions old)))))

(ert-deftest layouts-ws-alternate-buffer-can-stay-in-the-layout ()
  (layouts-ws-test
    (persp-switch "A")
    (let ((mine (layouts-ws-test-show "mine"))
          (foreign (get-buffer-create "foreign"))
          (current (layouts-ws-test-show "current")))
      (switch-to-buffer mine)
      (switch-to-buffer foreign)
      (should-not (persp-contain-buffer-p foreign))
      (switch-to-buffer current)
      (let ((spacemacs-layouts-restrict-spc-tab nil))
        (spacemacs/alternate-buffer)
        (should (eq (window-buffer) foreign)))
      (switch-to-buffer current)
      (let ((spacemacs-layouts-restrict-spc-tab t))
        (spacemacs/alternate-buffer)
        (should (eq (window-buffer) mine))))))

(defvar layouts-ws-test-runs)

(ert-deftest layouts-ws-custom-layout-runs-its-body-once ()
  (layouts-ws-test
    (let ((spacemacs--custom-layout-alist nil))
      (setq layouts-ws-test-runs 0)
      ;; `eval', as at top level: the macro looks for a clash when it expands.
      (eval '(spacemacs|define-custom-layout "@Test"
               :binding "t"
               :body (cl-incf layouts-ws-test-runs))
            t)
      (funcall 'spacemacs/custom-perspective-@Test)
      (should (equal (spacemacs//current-layout-name) "@Test"))
      (persp-switch persp-nil-name)
      (funcall 'spacemacs/custom-perspective-@Test)
      (should (equal (spacemacs//current-layout-name) "@Test"))
      (should (= layouts-ws-test-runs 1))
      ;; A second layout on the same key replaces the first.
      (eval '(spacemacs|define-custom-layout "@Other" :binding "t" :body nil) t)
      (should (equal spacemacs--custom-layout-alist '(("t" . "@Other")))))))

(ert-deftest layouts-ws-project-layout ()
  (require 'projectile)
  (layouts-ws-test
    (let ((member (get-buffer-create "of-project"))
          (other (get-buffer-create "not-of-project"))
          (project "~/project/"))
      (cl-letf (((symbol-function 'projectile-project-p) (lambda (&rest _) project))
                ((symbol-function 'projectile-project-buffers)
                 (lambda (&rest _) (and project (list member)))))
        (spacemacs//create-persp-with-current-project-buffers "P")
        (should (equal (spacemacs//current-layout-name) "P"))
        (should (persp-contain-buffer-p member))
        (should-not (persp-contain-buffer-p other))
        (persp-switch persp-nil-name)
        ;; An existing layout is left alone.
        (spacemacs//create-persp-with-current-project-buffers "P")
        (should (equal (spacemacs//current-layout-name) persp-nil-name))
        ;; Opening a project in its layout adds the buffers it has already.
        (spacemacs||switch-project-persp "~/project/"
          (run-hooks 'projectile-after-switch-project-hook))
        (should (equal (spacemacs//current-layout-name) "~/project/"))
        (should (persp-contain-buffer-p member))
        (should-not (persp-contain-buffer-p other))
        (persp-switch persp-nil-name)
        (setq project nil)
        (spacemacs//create-persp-with-current-project-buffers "Q")
        (should-not (persp-with-name-exists-p "Q"))))
    ;; Quitting the project prompt removes the new layout.
    (spacemacs||switch-project-persp "~/quit/" (signal 'quit nil))
    (should-not (persp-with-name-exists-p "~/quit/"))))

(ert-deftest layouts-ws-autosave-follows-the-setting-and-the-mode ()
  (layouts-ws-test
    (let ((layouts-enable-autosave nil)
          (saves 0))
      (run-hooks 'persp-mode-hook)
      (should-not spacemacs--layouts-autosave-timer)
      (setq layouts-enable-autosave t)
      (run-hooks 'persp-mode-hook)
      (let ((timer spacemacs--layouts-autosave-timer))
        (should (memq timer timer-list))
        (cl-letf (((symbol-function 'persp-save-state-to-file)
                   (lambda (&rest _) (cl-incf saves))))
          (apply (timer--function timer) (timer--args timer)))
        (should (= saves 1))
        (let ((persp-mode nil))
          (run-hooks 'persp-mode-hook))
        (should-not (memq timer timer-list))
        (should-not spacemacs--layouts-autosave-timer)))))
