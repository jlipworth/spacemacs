;;; visual-utest.el --- spacemacs-visual tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'ert)
(require 'cl-lib)

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-visual/funcs.el"
       (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-visual-zoom-error-keeps-frame-maximized ()
  "An error while zooming does not leave a maximized frame unmaximized."
  (let ((maximized t))
    (cl-letf (((symbol-function 'frame-parameters)
               (lambda (&rest _)
                 (list (cons 'fullscreen (and maximized 'maximized))
                       '(width . 80) '(height . 24))))
              ((symbol-function 'toggle-frame-maximized)
               (lambda (&rest _) (setq maximized (not maximized))))
              ((symbol-function 'set-frame-size) #'ignore)
              ((symbol-function 'zoom-frm-in) #'ignore)
              ((symbol-function 'zoom-frm-unzoom)
               (lambda (&rest _) (error "Frame is not zoomed"))))
      (spacemacs//zoom-frm-do 1)
      (should maximized)
      (should-error (spacemacs//zoom-frm-do 0))
      (should maximized))))
