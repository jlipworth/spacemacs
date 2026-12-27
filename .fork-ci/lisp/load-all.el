;;; load-all.el --- Load the files of every layer -*- lexical-binding: t; -*-
;; Except keybindings.el, which needs the packages: check-layer.el loads it.

;; Only the core is loaded, so this needs no packages.
(load (concat ci-root "core/core-versions.el") nil t)
(load (concat ci-root "core/core-load-paths.el") nil t)
(setq package-user-dir (expand-file-name "elpa/" user-emacs-directory))
(require 'core-spacemacs)
(require 'core-configuration-layer)
(configuration-layer/discover-layers 'refresh-index)

(let ((known (configuration-layer/get-layers-list)) (count 0))
  (dolist (file (directory-files-recursively (concat ci-root "layers/") "\\`packages\\.el\\'"))
    (let ((dir (file-name-directory file)))
      (cl-incf count)
      (dolist (name '("layers" "packages" "funcs" "config"))
        (let ((path (concat dir name ".el")))
          (when (file-exists-p path)
            (condition-case err
                (let ((check (lambda (layers &rest _)
                               (dolist (layer layers)
                                 (let ((l (if (consp layer) (car layer) layer)))
                                   (unless (memq l known)
                                     (ci-report "unknown layer in layers.el"
                                                (format "%s in %s" l (file-relative-name path ci-root)))))))))
                  (cl-letf (((symbol-function 'configuration-layer/declare-layers) check)
                            ((symbol-function 'configuration-layer/declare-layer) (lambda (l &rest _) (funcall check (list l))))
                            ((symbol-function 'configuration-layer/declare-layer-dependencies) check))
                    (load path nil t)))
              (error (ci-report "layer file does not load"
                                (format "%s: %S" (file-relative-name path ci-root) err)))))))))
  (ci-report "done" count))
