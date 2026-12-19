;;; core-transient-state-utest.el --- Spacemacs Unit Test File -*- lexical-binding: t -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'cl-lib)
(require 'core-funcs)
(require 'core-hooks)
(require 'core-transient-state)

(ert-deftest test-transient-state--head-name-matches-defhydra ()
  "Verify stub head symbols match the commands actually defined by `defhydra'."
  (require 'hydra)
  (let ((func 'spacemacs/sample-ts-utest-transient-state)
        (heads '(("j" next-line)
                 ("k" previous-line "up")
                 ("x" kill-buffer :exit t)
                 ("y" kill-buffer "kill" :exit t)
                 ("q" nil :exit t)
                 ("f" #'forward-char)
                 ("C-v" (ignore) :exit t))))
    (eval `(defhydra ,func (nil nil) "doc" ,@heads))
    (dolist (h heads)
      (should (fboundp (spacemacs//transient-state-head-name h func))))))

(ert-deftest test-transient-state--defers-hydra-until-first-use ()
  "Defining a transient state installs stubs without loading `hydra'."
  (let* ((spacemacs-post-user-config-hook nil)
         (dotspacemacs-show-transient-state-title t)
         (dotspacemacs-show-transient-state-color-guide t)
         (test-ts--hint nil)
         (test-ts--called 0)
         (require-hydra-count 0)
         (orig-require (symbol-function 'require)))
    (fset 'test-ts--action
          (lambda () (interactive) (setq test-ts--called (1+ test-ts--called))))
    (unwind-protect
        (cl-letf (((symbol-function 'spacemacs/defer-until-after-user-config)
                   (lambda (fn)
                     (add-hook 'spacemacs-post-user-config-hook fn)))
                  ((symbol-function 'require)
                   (lambda (feat &rest args)
                     (when (eq feat 'hydra)
                       (setq require-hydra-count (1+ require-hydra-count)))
                     (apply orig-require feat args))))
          (spacemacs|transient-state-format-hint lazy-utest
            test-ts--hint "\n[_a_] action [_q_] quit")
          (spacemacs|define-transient-state lazy-utest
            :title "Lazy Test"
            :bindings
            ("a" test-ts--action)
            ("q" nil :exit t))
          (run-hooks 'spacemacs-post-user-config-hook)
          ;; Before first invocation: hydra was not required and stubs exist.
          (should (= 0 require-hydra-count))
          (should (commandp 'spacemacs/lazy-utest-transient-state/body))
          (should (commandp 'spacemacs/lazy-utest-transient-state/test-ts--action))
          (should (commandp 'spacemacs/lazy-utest-transient-state/nil))
          (should-not (gethash 'lazy-utest spacemacs--transient-state-initialized))
          (should (gethash 'lazy-utest spacemacs--transient-state-initializers))
          ;; First invocation via direct head compiles and replaces stub with real head.
          (let ((stub-fn (symbol-function 'spacemacs/lazy-utest-transient-state/test-ts--action)))
            (spacemacs/lazy-utest-transient-state/test-ts--action)
            (let ((compiled-fn (symbol-function 'spacemacs/lazy-utest-transient-state/test-ts--action)))
              (should (> require-hydra-count 0))
              (should (= 1 test-ts--called))
              (should (gethash 'lazy-utest spacemacs--transient-state-initialized))
              (should-not (gethash 'lazy-utest spacemacs--transient-state-initializers))
              (should-not (eq stub-fn compiled-fn))
              (should (stringp test-ts--hint))
              ;; Second invocation runs compiled head directly without recompiling.
              (spacemacs/lazy-utest-transient-state/test-ts--action)
              (should (eq compiled-fn (symbol-function 'spacemacs/lazy-utest-transient-state/test-ts--action)))
              (should (= 2 test-ts--called)))))
      (fmakunbound 'test-ts--action)
      (remhash 'lazy-utest spacemacs--transient-state-initializers)
      (remhash 'lazy-utest spacemacs--transient-state-hint-hooks)
      (remhash 'lazy-utest spacemacs--transient-state-initialized))))
