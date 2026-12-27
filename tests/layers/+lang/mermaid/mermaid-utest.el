;;; mermaid-utest.el --- mermaid layer tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(ert-deftest mermaid-files-load-the-mode-and-compile-with-leader-keys ()
  (should-not (featurep 'mermaid-mode))
  (let ((file (make-temp-file "mermaid-test-" nil ".mmd" "graph LR\n"))
        commands)
    (save-window-excursion
      (unwind-protect
          (progn
            (find-file file)
            (should (eq major-mode 'mermaid-mode))
            (evil-normal-state)
            (cl-letf (((symbol-function 'call-process)
                       (lambda (program _in _out _display &rest args)
                         (push (cons program args) commands)
                         1)))
              (execute-kbd-macro ",cc"))
            (should (equal (car commands)
                           (list "mmdc" "-i" file "-o"
                                 (concat (file-name-sans-extension file)
                                         ".png"))))
            (switch-to-buffer (get-file-buffer file))
            (dolist (key '(("cb" . mermaid-compile-buffer)
                           ("cf" . mermaid-compile-file)
                           ("cr" . mermaid-compile-region)
                           ("co" . mermaid-open-browser)
                           ("cd" . mermaid-open-doc)))
              (should (eq (key-binding (concat "," (car key))) (cdr key)))))
        (kill-buffer (get-file-buffer file))
        (delete-file file)))))
