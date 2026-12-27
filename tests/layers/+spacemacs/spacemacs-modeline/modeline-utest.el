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

(ert-deftest spacemacs-modeline-restore-keeps-buffers-own-mode-line ()
  "Only leftover startup mode lines are replaced by the default one."
  (let ((buffers nil)
        (old-default (default-value 'mode-line-format)))
    (cl-letf (((symbol-function 'powerline-reset) #'ignore)
              ((symbol-function 'powerline-set-selected-window) #'ignore))
      (unwind-protect
          (cl-flet ((buffer (name format)
                      (with-current-buffer (get-buffer-create name)
                        (push (current-buffer) buffers)
                        (setq-local mode-line-format format)
                        (current-buffer)))
                    (format-of (buffer)
                      (buffer-local-value 'mode-line-format buffer)))
            (setq-default mode-line-format '("spaceline"))
            (let ((startup (buffer " *t-startup*"
                                   (copy-sequence spacemacs--default-mode-line)))
                  (home (buffer spacemacs-buffer-name "Indexing layers..."))
                  (custom (buffer " *t-custom*" '("custom")))
                  (hidden (buffer " *t-hidden*" nil)))
              (spacemacs//restore-buffers-powerline)
              (should (equal (format-of startup) '("spaceline")))
              (should (equal (format-of home) '("spaceline")))
              (should (equal (format-of custom) '("custom")))
              (should-not (format-of hidden))
              ;; The buffers follow a later change of the default.
              (setq-default mode-line-format '("other"))
              (should (equal (format-of startup) '("other")))))
        (setq-default mode-line-format old-default)
        (mapc #'kill-buffer buffers)))))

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
