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
                 ("b" kill-buffer :color blue)
                 ("t" kill-buffer :color teal)
                 ("q" nil :exit t)
                 ("f" #'forward-char)
                 ("C-v" (ignore) :exit t))))
    (eval `(defhydra ,func (nil nil) "doc" ,@heads))
    (dolist (h heads)
      (should (fboundp (spacemacs//transient-state-head-name h func))))))

(ert-deftest test-transient-state--defers-hydra-until-first-use ()
  "Defining a transient state installs stubs without loading `hydra'."
  (let* ((test-ts--called 0)
         (require-hydra-count 0)
         (orig-require (symbol-function 'require)))
    (dlet ((spacemacs-post-user-config-hook nil)
           (dotspacemacs-show-transient-state-title t)
           (dotspacemacs-show-transient-state-color-guide t)
           (test-ts--hint nil))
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
                (should (eq t (gethash 'lazy-utest spacemacs--transient-state-initialized)))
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
        (remhash 'lazy-utest spacemacs--transient-state-initialized)
        (remhash 'lazy-utest spacemacs--transient-state-stubs)))))

(ert-deftest test-transient-state--dynamic-binding-caller ()
  "Transient states defined in `lexical-binding: nil' files initialize cleanly."
  (let ((called 0))
    (dlet ((spacemacs-post-user-config-hook nil)
           (dotspacemacs-show-transient-state-title t)
           (dotspacemacs-show-transient-state-color-guide t))
      (fset 'test-ts--dyn-action
            (lambda () (interactive) (setq called (1+ called))))
      (unwind-protect
          (cl-letf (((symbol-function 'spacemacs/defer-until-after-user-config)
                     (lambda (fn)
                       (add-hook 'spacemacs-post-user-config-hook fn))))
            ;; Evaluate with lexical-binding = nil (dynamic binding)
            (eval '(spacemacs|define-transient-state dyn-utest
                     :title "Dynamic Test"
                     :bindings
                     ("a" test-ts--dyn-action)
                     ("q" nil :exit t))
                  nil)
            (run-hooks 'spacemacs-post-user-config-hook)
            (spacemacs/dyn-utest-transient-state/test-ts--dyn-action)
            (should (= 1 called)))
        (fmakunbound 'test-ts--dyn-action)
        (remhash 'dyn-utest spacemacs--transient-state-initializers)
        (remhash 'dyn-utest spacemacs--transient-state-hint-hooks)
        (remhash 'dyn-utest spacemacs--transient-state-initialized)
        (remhash 'dyn-utest spacemacs--transient-state-stubs)))))

(ert-deftest test-transient-state--failed-init-allows-clean-retry ()
  "A transient initialization failure leaves the state pending and retryable."
  (let ((called 0)
        (fail-once t)
        (orig-require (symbol-function 'require)))
    (dlet ((spacemacs-post-user-config-hook nil)
           (dotspacemacs-show-transient-state-title t)
           (dotspacemacs-show-transient-state-color-guide t))
      (fset 'test-ts--retry-action
            (lambda () (interactive) (setq called (1+ called))))
      (unwind-protect
          (cl-letf (((symbol-function 'spacemacs/defer-until-after-user-config)
                     (lambda (fn)
                       (add-hook 'spacemacs-post-user-config-hook fn)))
                    ((symbol-function 'require)
                     (lambda (feat &rest args)
                       (when (and (eq feat 'hydra) fail-once)
                         (setq fail-once nil)
                         (error "Simulated hydra load failure"))
                       (apply orig-require feat args))))
            (spacemacs|define-transient-state retry-utest
              :title "Retry Test"
              :bindings
              ("a" test-ts--retry-action)
              ("q" nil :exit t))
            (run-hooks 'spacemacs-post-user-config-hook)
            (should-error (spacemacs/retry-utest-transient-state/test-ts--retry-action))
            ;; State must remain pending so retry succeeds instead of recursing infinitely
            (should-not (gethash 'retry-utest spacemacs--transient-state-initialized))
            (should (gethash 'retry-utest spacemacs--transient-state-initializers))
            (spacemacs/retry-utest-transient-state/test-ts--retry-action)
            (should (= 1 called))
            (should (eq t (gethash 'retry-utest spacemacs--transient-state-initialized))))
        (fmakunbound 'test-ts--retry-action)
        (remhash 'retry-utest spacemacs--transient-state-initializers)
        (remhash 'retry-utest spacemacs--transient-state-hint-hooks)
        (remhash 'retry-utest spacemacs--transient-state-initialized)
        (remhash 'retry-utest spacemacs--transient-state-stubs)))))

(ert-deftest test-transient-state--advice-survives-lazy-compilation ()
  "Advice on a transient state runs exactly once per call and is kept."
  (let ((body 'spacemacs/advice-utest-transient-state/body)
        (count 0)
        (advice nil))
    (setq advice (lambda (&rest _) (setq count (1+ count))))
    (cl-letf (((symbol-function 'spacemacs/defer-until-after-user-config)
               #'funcall)
              (define (lambda ()
                        (eval '(spacemacs|define-transient-state advice-utest
                                 :bindings ("q" nil :exit t))
                              t))))
      (dlet ((dotspacemacs-show-transient-state-title t)
             (dotspacemacs-show-transient-state-color-guide t))
        (unwind-protect
            (progn
              (funcall define)
              (advice-add body :before advice)
              ;; First call, through the stub.
              (funcall body)
              (should (= 1 count))
              (should (eq t (gethash 'advice-utest
                                     spacemacs--transient-state-initialized)))
              ;; Second call, compiled.
              (funcall body)
              (should (= 2 count))
              ;; Redefinition, as when reloading the configuration.
              (funcall define)
              (should (advice-member-p advice body))
              (funcall body)
              (should (= 3 count)))
          (when (fboundp 'hydra-keyboard-quit) (hydra-keyboard-quit))
          (advice-remove body advice)
          (dolist (table (list spacemacs--transient-state-initializers
                               spacemacs--transient-state-hint-hooks
                               spacemacs--transient-state-initialized
                               spacemacs--transient-state-stubs))
            (remhash 'advice-utest table)))))))
