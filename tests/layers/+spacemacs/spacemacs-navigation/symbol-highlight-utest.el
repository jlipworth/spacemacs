;;; symbol-highlight-utest.el --- Symbol highlighting tests -*- lexical-binding: t; -*-

;; Run in a fresh isolated batch Emacs: emacs -Q --batch -l ert -l FILE
;; -f ert-run-tests-batch-and-exit
(require 'cl-lib)
(require 'ert)

(defvar auto-highlight-symbol-mode nil)
(defvar evil-ex-last-was-search nil)
(defvar evil-ex-search-direction nil)
(defvar evil-ex-search-pattern nil)
(defvar evil-ex-substitute-pattern nil)

(defun spacemacs/set-leader-keys (&rest _))

(load (expand-file-name
       "../../../../layers/+spacemacs/spacemacs-navigation/funcs.el"
       (file-name-directory (or load-file-name buffer-file-name))))

(ert-deftest spacemacs-navigation-symbol-search-quotes-the-symbol ()
  "`n' after leaving the transient state finds the highlighted symbol."
  (cl-letf (((symbol-function 'evil-ex-make-search-pattern) #'list)
            ((symbol-function 'evil-push-search-history) #'ignore))
    (let (isearch-string isearch-regexp isearch-forward regexp-search-ring)
      (with-temp-buffer
        (emacs-lisp-mode)
        (insert "(foo* 1)\n(foooo 2)\n(foo* 3)\n")
        (goto-char 2)
        (spacemacs//integrate-evil-search t)
        (should (= 2 (count-matches isearch-string (point-min) (point-max))))
        (should (equal (list isearch-string) evil-ex-search-pattern))))))

(ert-deftest spacemacs-navigation-symbol-highlight-restores-the-mode ()
  "Leaving the transient state only disables the mode it has enabled."
  (cl-letf (((symbol-function 'auto-highlight-symbol-mode)
             (lambda (&optional arg)
               (setq-local auto-highlight-symbol-mode (not (eql arg -1)))))
            ((symbol-function 'ahs-highlight-now) #'ignore))
    (dolist (enabled '(t nil))
      (with-temp-buffer
        (insert "foo")
        (setq-local auto-highlight-symbol-mode enabled)
        (dotimes (_ 2)
          (spacemacs//ahs-setup)
          (should auto-highlight-symbol-mode)
          (setq spacemacs//ahs-ts-exit-window (selected-window))
          (spacemacs//disable-symbol-highlight-after-ahs-ts-exit)
          (should (eq enabled auto-highlight-symbol-mode)))))))

(ert-deftest spacemacs-navigation-symbol-overlay-doc-shows-the-scope ()
  (cl-letf (((symbol-function 'symbol-overlay-get-symbol) (lambda () "foo"))
            ((symbol-function 'symbol-overlay-assoc)
             (lambda (symbol) (cons symbol (cons t 'highlight))))
            ((symbol-function 'symbol-overlay-get-list)
             (lambda (dir _symbol) (if (< dir 0) '(a) '(b c)))))
    (should (string-match-p "Scope.*\\[2/3\\]" (spacemacs//symbol-overlay-doc)))))
