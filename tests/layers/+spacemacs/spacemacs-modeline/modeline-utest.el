;;; modeline-utest.el --- spacemacs-modeline tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'ert)
(require 'cl-lib)

(defvar dotspacemacs-mode-line-theme 'spacemacs)
(defvar spacemacs-buffer-name "*spacemacs*")
(defvar spacemacs--default-mode-line '("startup mode line"))
(defvar spaceline-byte-compile nil)
(defvar powerline-height nil)

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-modeline/funcs.el"
       (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-modeline-compile-skips-lapcode-optimizer ()
  "The mode line is byte-compiled without the slow lapcode optimizer."
  (let (seen)
    (cl-letf (((symbol-function 'spaceline-compile)
               (lambda (&rest _)
                 (setq seen (list spaceline-byte-compile
                                  (symbol-value 'byte-optimize)))))
              ((symbol-function 'spacemacs/compute-mode-line-height)
               (lambda () 34)))
      (let ((spaceline-byte-compile nil)
            (powerline-height nil))
        (spacemacs/spaceline-config-startup)
        (should (equal powerline-height 34))
        (should (equal seen '(t source)))))))
