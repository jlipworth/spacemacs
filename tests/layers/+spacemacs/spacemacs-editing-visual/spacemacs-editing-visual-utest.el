;;; spacemacs-editing-visual-utest.el --- spacemacs-editing-visual tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)
(require 'server)

(defvar global-term-cursor-mode)

(defmacro visual-test--in-buffer (mode text &rest body)
  "Run BODY in a selected buffer in MODE containing TEXT."
  (declare (indent 2))
  `(save-window-excursion
     (let ((buffer (generate-new-buffer "*visual-test*")))
       (unwind-protect
           (progn
             (switch-to-buffer buffer)
             (funcall ,mode)
             (insert ,text)
             (goto-char (point-min))
             ,@body)
         (kill-buffer buffer)))))

;; Some tests set packages up again: what did the startup do?
(defconst visual-test--at-startup
  (list (bound-and-true-p global-term-cursor-mode)
        (with-temp-buffer
          (emacs-lisp-mode)
          (bound-and-true-p highlight-parentheses-mode))
        (with-temp-buffer
          (emacs-lisp-mode)
          (bound-and-true-p rainbow-delimiters-mode))))

(ert-deftest spacemacs-editing-visual-is-set-up-at-startup ()
  (should (eq dotspacemacs-highlight-delimiters 'all))
  (should (equal visual-test--at-startup '(t t t))))

(ert-deftest spacemacs-editing-visual-delimiter-highlighting-setting ()
  (dolist (case '((all t t t) (any nil t nil) (current t nil nil)
                  (nil nil nil nil)))
    (pcase-let ((`(,setting ,parentheses ,rainbow ,minibuffer) case))
      (let ((dotspacemacs-highlight-delimiters setting)
            prog-mode-hook emacs-lisp-mode-hook minibuffer-setup-hook)
        (spacemacs-editing-visual/init-highlight-parentheses)
        (spacemacs-editing-visual/init-rainbow-delimiters)
        (should (eq (and (memq 'highlight-parentheses-minibuffer-setup
                               minibuffer-setup-hook)
                         t)
                    minibuffer))
        (with-temp-buffer
          (emacs-lisp-mode)
          (should (eq (bound-and-true-p highlight-parentheses-mode)
                      parentheses))
          (should (eq (bound-and-true-p rainbow-delimiters-mode) rainbow)))))))

(ert-deftest spacemacs-editing-visual-numbers-in-code-but-not-assembly ()
  (with-temp-buffer
    (emacs-lisp-mode)
    (should highlight-numbers-mode))
  (with-temp-buffer
    (asm-mode)
    (should-not highlight-numbers-mode))
  (with-temp-buffer
    (text-mode)
    (should-not (bound-and-true-p highlight-numbers-mode))))

(ert-deftest spacemacs-editing-visual-long-lines-toggle-takes-a-column ()
  (visual-test--in-buffer #'emacs-lisp-mode (make-string 40 ?a)
    (let ((current-prefix-arg 20))
      (call-interactively 'spacemacs/toggle-highlight-long-lines))
    (should column-enforce-mode)
    (should (equal (mapcar (lambda (overlay)
                             (cons (overlay-start overlay)
                                   (overlay-end overlay)))
                           (cl-remove-if-not
                            (lambda (overlay)
                              (eq (overlay-get overlay 'face)
                                  'column-enforce-face))
                            (overlays-in (point-min) (point-max))))
                   '((21 . 41))))
    (call-interactively 'spacemacs/toggle-highlight-long-lines)
    (should-not column-enforce-mode)))

(ert-deftest spacemacs-editing-visual-centered-and-distraction-free ()
  (visual-test--in-buffer #'text-mode "text"
    (spacemacs/toggle-centered-buffer-on)
    (should writeroom-mode)
    (should mode-line-format)
    (spacemacs/toggle-centered-buffer-off)
    (should-not writeroom-mode)
    (spacemacs/toggle-distraction-free-on)
    (should writeroom-mode)
    (should-not mode-line-format)
    (spacemacs/toggle-distraction-free-off)
    (should-not writeroom-mode)
    (should mode-line-format)))

(ert-deftest spacemacs-editing-visual-comments-toggle ()
  (visual-test--in-buffer #'emacs-lisp-mode "(a) ; note\n(b)\n"
    (font-lock-ensure)
    (cl-flet ((hidden (text)
                (save-excursion
                  (goto-char (point-min))
                  (search-forward text)
                  (and (invisible-p (match-beginning 0)) t))))
      (execute-kbd-macro (kbd "SPC c h"))
      (should (hidden "note"))
      (should-not (hidden "(b)"))
      (with-current-buffer (messages-buffer)
        (should (save-excursion
                  (goto-char (point-max))
                  (search-backward "Hide comments enabled." nil t))))
      (execute-kbd-macro (kbd "SPC c h"))
      (should-not (hidden "note")))))

(ert-deftest spacemacs-editing-visual-evil-paste-is-highlighted ()
  (visual-test--in-buffer #'text-mode "ab\n"
    (let (interprogram-paste-function interprogram-cut-function)
      (kill-new "pasted")
      (evil-paste-after 1))
    (should (cl-find-if (lambda (overlay)
                          (eq (overlay-get overlay 'face) 'vhl/default-face))
                        (overlays-in (point-min) (point-max))))))

(ert-deftest spacemacs-editing-visual-cursor-shape-in-terminals ()
  (let (graphic daemon enabled server-after-make-frame-hook)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) graphic))
              ((symbol-function 'daemonp) (lambda () daemon))
              ((symbol-function 'global-term-cursor-mode)
               (lambda (&rest _) (setq enabled t))))
      (let ((global-term-cursor-mode nil)
            (dotspacemacs-enable-server nil))
        (spacemacs-editing-visual/init-term-cursor)
        (should enabled)
        (should-not server-after-make-frame-hook)
        ;; A daemon waits for its first terminal frame.
        (setq daemon t enabled nil)
        (spacemacs-editing-visual/init-term-cursor)
        (should-not enabled)
        (setq graphic t)
        (run-hooks 'server-after-make-frame-hook)
        (should-not enabled)
        (setq graphic nil)
        (run-hooks 'server-after-make-frame-hook)
        (should enabled)
        (should-not server-after-make-frame-hook)))))
