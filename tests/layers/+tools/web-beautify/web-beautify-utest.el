;;; web-beautify-utest.el --- web-beautify layer tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(ert-deftest web-beautify-binds-the-formatter-of-each-mode ()
  "The key loads the package only when it is used."
  (should-not (featurep 'web-beautify))
  (define-derived-mode wb-test-one-mode prog-mode "one")
  (define-derived-mode wb-test-two-mode prog-mode "two")
  (let ((spacemacs--web-beautify-modes
         '((wb-test-one-mode . web-beautify-js)
           (wb-test-two-mode . web-beautify-css))))
    (web-beautify/init-web-beautify))
  (pcase-dolist (`(,mode . ,program) '((wb-test-one-mode . "js-beautify")
                                       (wb-test-two-mode . "css-beautify")))
    (save-window-excursion
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        (funcall mode)
        (evil-normal-state)
        (insert "a{}")
        (let (command)
          (cl-letf (((symbol-function 'executable-find) (lambda (&rest _) t))
                    ((symbol-function 'shell-command-on-region)
                     (lambda (_start _end line &rest _) (setq command line) 0)))
            (execute-kbd-macro ",=="))
          (should (string-match-p (concat "\\`" program " ") command)))))))
