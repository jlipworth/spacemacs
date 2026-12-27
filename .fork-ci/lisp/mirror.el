;;; mirror.el --- Select the packages of all layers -*- lexical-binding: t; -*-
;; Writes a reduced archive-contents per archive and a list of files to fetch.
;; Used by `ci.py mirror'; the mirror is the source of packages for all checks.

(load (concat ci-root "core/core-versions.el") nil t)
(load (concat ci-root "core/core-load-paths.el") nil t)
(setq package-user-dir (expand-file-name "elpa/" user-emacs-directory))
(require 'core-spacemacs)
(require 'core-configuration-layer)
(require 'package)

(defvar ci-out (file-name-as-directory (getenv "CI_MIRROR_OUT")))
(defvar ci-archives '("gnu" "nongnu" "melpa"))
(defvar ci-contents
  (mapcar (lambda (archive)
            (cons archive
                  (with-temp-buffer
                    (insert-file-contents (concat ci-out archive "/archive-contents.full"))
                    (cdr (read (current-buffer))))))
          ci-archives))

(configuration-layer/discover-layers 'refresh-index)
(configuration-layer/make-all-packages 'no-discover)

(let ((queue (append '(use-package bind-key bind-map diminish evil evil-evilified-state hydra which-key async quelpa)
                     (hash-table-keys configuration-layer--indexed-packages)))
      (seen (make-hash-table)) (files nil) (chosen nil))
  (while queue
    (let ((name (pop queue)))
      (unless (gethash name seen)
        (puthash name t seen)
        (dolist (archive ci-contents)
          (when-let* ((entry (assq name (cdr archive))))
            (push entry (alist-get (car archive) chosen nil nil #'equal))
            (push (format "%s/%s-%s.%s" (car archive) name
                          (package-version-join (package--ac-desc-version (cdr entry)))
                          (if (eq (package--ac-desc-kind (cdr entry)) 'tar) "tar" "el"))
                  files)
            (dolist (req (package--ac-desc-reqs (cdr entry)))
              (push (car req) queue)))))))
  (dolist (archive ci-archives)
    (with-temp-file (concat ci-out archive "/archive-contents")
      (let (print-level print-length)
        (prin1 (cons 1 (alist-get archive chosen nil nil #'equal)) (current-buffer)))))
  (with-temp-file (concat ci-out "files")
    (insert (mapconcat #'identity (nreverse files) "\n") "\n"))
  (ci-report "done" (length files)))
