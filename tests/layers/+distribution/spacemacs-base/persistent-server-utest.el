;; -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)

(defvar dotspacemacs-persistent-server)

(ert-deftest test-persistent-server-advises-only-save-buffers-kill-emacs ()
  ;; Advising the primitive makes native-comp install a trampoline at load time.
  (should-not (advice-member-p 'kill-emacs@spacemacs-really-exit 'kill-emacs))
  (should-not (advice-member-p 'spacemacs-really-exit 'kill-emacs))
  (should (advice-member-p 'save-buffers-kill-emacs@spacemacs-really-exit
                           'save-buffers-kill-emacs)))

(ert-deftest test-persistent-server-close-and-explicit-quit ()
  ;; Exercise the installed advice with a harmless exit function.  Never
  ;; contact an actual server, close a frame, or terminate the test runner.
  (let ((dotspacemacs-persistent-server t)
        (spacemacs-really-kill-emacs nil)
        (running t))
    (cl-letf (((symbol-function 'server-running-p) (lambda () running))
              ((symbol-function 'spacemacs/frame-killer) (lambda () 'frame))
              ((symbol-function 'save-buffers-kill-emacs)
               (lambda (&rest args)
                 (apply #'save-buffers-kill-emacs@spacemacs-really-exit
                        (lambda (&rest forwarded) (cons 'exit forwarded))
                        args))))
      (should (eq (save-buffers-kill-emacs) 'frame))
      (should (equal (spacemacs/prompt-kill-emacs) '(exit)))
      (should (eq (save-buffers-kill-emacs) 'frame))
      (let ((dotspacemacs-persistent-server nil))
        (should (equal (save-buffers-kill-emacs t) '(exit t))))
      (setq running nil)
      (should (equal (save-buffers-kill-emacs) '(exit))))))
