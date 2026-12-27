;;; init.el --- Dotfile of the CI checks -*- lexical-binding: t; -*-
;; CI_LAYERS names the layers, CI_PROFILE a file in profiles/ changing more.

(defvar ci-profile nil "Plist: :layers, :init and :config of the profile.")

(let ((name (getenv "CI_PROFILE")))
  (when (and name (not (equal name "")))
    (setq ci-profile
          (with-temp-buffer
            (insert-file-contents
             (expand-file-name (format "profiles/%s.eld" name) (getenv "SPACEMACSDIR")))
            (read (current-buffer))))))

(defun dotspacemacs/layers ()
  (setq-default
   dotspacemacs-distribution (or (plist-get ci-profile :distribution) 'spacemacs)
   dotspacemacs-install-packages 'used-but-keep-unused
   dotspacemacs-enable-lazy-installation nil
   dotspacemacs-ask-for-lazy-installation nil
   dotspacemacs-configuration-layers
   (append (mapcar #'intern (split-string (or (getenv "CI_LAYERS") "")))
           (plist-get ci-profile :layers))))

(defun dotspacemacs/init ()
  (setq-default
   dotspacemacs-check-for-update nil
   dotspacemacs-elpa-timeout 60
   dotspacemacs-use-spacelpa nil
   dotspacemacs-enable-server nil
   dotspacemacs-startup-banner nil
   dotspacemacs-editing-style (or (plist-get ci-profile :style) 'vim)))

;; Without this a graphical Emacs saves the environment next to this file.
(defun dotspacemacs/user-env ())

(defun dotspacemacs/user-init ()
  (setq package-check-signature nil
        configuration-layer-elpa-archives
        (if-let* ((from (or (getenv "CI_MIRROR") (getenv "CI_ARCHIVES"))))
            (mapcar (lambda (name) (cons name (concat (file-name-as-directory from) name "/")))
                    '("melpa" "gnu" "nongnu"))
          configuration-layer-elpa-archives)
        ;; The Emacs of the CI image does not find the libraries of the system.
        vterm-module-cmake-args "-DUSE_SYSTEM_LIBVTERM=no"
        ring-bell-function #'ignore)
  (eval (plist-get ci-profile :init) t))

(defun dotspacemacs/user-config ()
  (eval (plist-get ci-profile :config) t)
  (when (getenv "CI_STATE") (load (expand-file-name "observe" (getenv "CI_LISP")) nil t)))
