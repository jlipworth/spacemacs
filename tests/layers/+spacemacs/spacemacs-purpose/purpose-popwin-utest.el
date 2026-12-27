;;; purpose-popwin-utest.el --- Popup window tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs with window-purpose, popwin, let-alist
;; and imenu-list on the load path:
;; emacs -Q --batch -L DIR... -l FILE -f ert-run-tests-batch-and-exit
(require 'ert)
(require 'popwin)
(require 'window-purpose)
(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-purpose/local/spacemacs-purpose-popwin/spacemacs-purpose-popwin.el"
       (file-name-directory (or load-file-name buffer-file-name)))
      nil t)

(setq popwin:special-display-config '(("*popup-1*" :stick t :noselect t)
                                      ("*popup-2*" :stick t :noselect t :position right)))
(purpose-mode)
(pupo-mode)

(defun purpose-popwin-test-press-C-g ()
  "Run the command on C-g and return `quit' if it quits."
  (condition-case nil
      (let ((this-original-command 'keyboard-quit))
        (call-interactively (key-binding (kbd "C-g")))
        'closed)
    (quit 'quit)))

(defmacro purpose-popwin-test-with-popups (names &rest body)
  "Run BODY with the buffers NAMES displayed in popup windows."
  (declare (indent 1))
  `(save-window-excursion
     (delete-other-windows)
     (setq pupo--windows nil)
     (unwind-protect
         (progn
           (dolist (name ,names)
             (display-buffer (get-buffer-create name))
             (should (get-buffer-window name)))
           ,@body)
       (global-set-key [remap keyboard-quit] nil)
       (mapc #'kill-buffer ,names))))

(ert-deftest spacemacs-purpose-C-g-closes-popups-then-quits ()
  (purpose-popwin-test-with-popups '("*popup-1*" "*popup-2*")
    (should (eq (purpose-popwin-test-press-C-g) 'closed))
    (should-not (get-buffer-window "*popup-2*"))
    (should (get-buffer-window "*popup-1*"))
    (should (eq (purpose-popwin-test-press-C-g) 'closed))
    (should (one-window-p))
    (should (eq (purpose-popwin-test-press-C-g) 'quit))))

(ert-deftest spacemacs-purpose-C-g-quits-when-the-popup-is-already-closed ()
  (purpose-popwin-test-with-popups '("*popup-1*")
    (delete-window (get-buffer-window "*popup-1*"))
    (let (this-command)
      (should (eq (purpose-popwin-test-press-C-g) 'quit))
      ;; Evil checks this to leave visual state.
      (should (eq this-command 'keyboard-quit)))
    (should (eq (key-binding (kbd "C-g")) 'keyboard-quit)))
  (purpose-popwin-test-with-popups '("*popup-1*" "*popup-2*")
    ;; Closing the last live popup restores C-g, whatever else was closed.
    (delete-window (get-buffer-window "*popup-1*"))
    (should (eq (purpose-popwin-test-press-C-g) 'closed))
    (should (eq (key-binding (kbd "C-g")) 'keyboard-quit)))
  ;; SPC w p p does not quit.
  (let ((this-original-command 'pupo/close-window))
    (pupo/close-window)))
