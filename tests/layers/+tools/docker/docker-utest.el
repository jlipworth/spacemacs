;;; docker-utest.el --- Unit tests for the docker layer -*- lexical-binding: t; -*-

;; Runs in a started Spacemacs, see init.el.  No Docker command is run.
(require 'cl-lib)
(require 'ert)

(defmacro docker-test--with-file (name text &rest body)
  "Visit a new file NAME with TEXT and run BODY in its buffer."
  (declare (indent 2))
  `(let ((dir (make-temp-file "docker-utest" t)))
     (unwind-protect
         (save-window-excursion
           (let ((file (expand-file-name ,name dir))
                 (enable-local-variables :all))
             (write-region ,text nil file nil 'quiet)
             (find-file file))
           (unwind-protect (progn ,@body)
             (kill-buffer)))
       (delete-directory dir t))))

;; Before a test loads something.
(defconst docker-test--global-key (lookup-key spacemacs-default-map (kbd "a t d")))

(defun docker-test--keys (mode function)
  "Return the (KEY . COMMAND) pairs which FUNCTION binds for MODE."
  (let (keys)
    (cl-flet ((record (its-mode &rest bindings)
                (when (eq its-mode mode)
                  (cl-loop for (key command) on bindings by #'cddr
                           do (push (cons key command) keys)))))
      (cl-letf (((symbol-function 'spacemacs/set-leader-keys-for-major-mode) #'record)
                ((symbol-function 'spacemacs/set-leader-keys-for-minor-mode) #'record))
        (funcall function)))
    keys))

(ert-deftest docker-list-commands-win-over-evil-motions ()
  "The keys of a Docker list run its commands; `l' and `N' stay motions."
  (require 'docker)
  (dolist (type '(container context image network volume compose-project))
    (let ((map (symbol-value (intern (format "docker-%s-mode-map" type)))))
      (should (eq (lookup-key (evil-get-auxiliary-keymap map 'motion) "?")
                  (intern (format "docker-%s-help" type))))))
  (let ((keys (evil-get-auxiliary-keymap docker-container-mode-map 'motion)))
    (should (eq (lookup-key keys "L") 'docker-container-logs))
    (should-not (lookup-key keys "l"))
    (should-not (lookup-key keys "N"))))

(ert-deftest docker-hadolint-runs-after-lsp ()
  "Flycheck runs hadolint after the `lsp' checker."
  (require 'flycheck)
  (require 'lsp-diagnostics)
  (should (memq 'dockerfile-hadolint (flycheck-checker-get 'lsp 'next-checkers))))

(ert-deftest docker-dockerfile-buffers-are-checked-by-hadolint ()
  (require 'flycheck)
  (dolist (name '("Dockerfile" "web.dockerfile"))
    (docker-test--with-file name "FROM scratch\n"
      (should (eq major-mode 'dockerfile-mode))
      (should (memq major-mode flycheck-global-modes))
      (let ((flycheck-executable-find (lambda (program) (concat "/bin/" program))))
        (should (eq (flycheck-get-checker-for-buffer) 'dockerfile-hadolint))))))

(ert-deftest docker-starts-lsp-only-with-the-lsp-backend ()
  "A file-local backend works too."
  (let ((lsp 0))
    (cl-letf (((symbol-function 'lsp-deferred) (lambda () (cl-incf lsp))))
      (docker-test--with-file "Dockerfile" "FROM scratch\n")
      (should (= lsp 0))
      (docker-test--with-file "Dockerfile"
          "# -*- docker-dockerfile-backend: lsp -*-\nFROM scratch\n"
        (should (= lsp 1)))
      (let ((docker-dockerfile-backend 'lsp))
        (docker-test--with-file "Dockerfile" "FROM scratch\n"))
      (should (= lsp 2)))))

(ert-deftest docker-build-keys-move-out-of-the-way-of-lsp ()
  (require 'dockerfile-mode)
  (let ((keys (docker-test--keys 'dockerfile-mode #'docker/init-dockerfile-mode)))
    (should (eq (cdr (assoc "b" keys)) 'dockerfile-build-buffer))
    (should (eq (cdr (assoc "B" keys)) 'dockerfile-build-no-cache-buffer)))
  (let* ((docker-dockerfile-backend 'lsp)
         (keys (docker-test--keys 'dockerfile-mode #'docker/init-dockerfile-mode))
         (lsp-keys (docker-test--keys 'lsp-mode #'spacemacs/lsp-bind-keys)))
    (should (eq (cdr (assoc "cb" keys)) 'dockerfile-build-buffer))
    (should (eq (cdr (assoc "cB" keys)) 'dockerfile-build-no-cache-buffer))
    (should (assoc "bs" lsp-keys))
    (should-not (cl-intersection (mapcar #'car keys)
                                 (cl-remove-if-not #'stringp (mapcar #'car lsp-keys))
                                 :test #'equal))
    (should-not (assoc "b" keys))))

(ert-deftest docker-keys-run-commands ()
  (should (eq docker-test--global-key 'docker))
  (docker-test--with-file "Dockerfile" "FROM scratch\n"
    (dolist (binding '(("b" . dockerfile-build-buffer)
                       ("B" . dockerfile-build-no-cache-buffer)
                       ("d" . docker)
                       ("i" . docker-images)
                       ("p" . docker-containers)))
      (should (equal (cons (car binding) (key-binding (kbd (concat "M-m m " (car binding)))))
                     binding))
      (should (commandp (cdr binding))))))

(ert-deftest docker-lsp-layer-is-a-dependency-only-with-its-backend ()
  "The `lsp' backend pulls in the lsp layer."
  (let ((dir (configuration-layer/get-layer-path 'docker))
        (backend docker-dockerfile-backend))
    (unwind-protect
        (dolist (used '(nil t))
          (let (declared)
            (cl-letf (((symbol-function 'configuration-layer/declare-layer-dependencies)
                       (lambda (layers) (setq declared layers))))
              (setq docker-dockerfile-backend (if used 'lsp))
              (load (concat dir "layers.el") nil t))
            (should (equal declared (and used '(lsp))))))
      (setq docker-dockerfile-backend backend))))
