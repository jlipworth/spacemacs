;;; spacemacs-misc-utest.el --- spacemacs-misc tests -*- lexical-binding: t; -*-

;; CI: full configuration

(require 'cl-lib)
(require 'ert)

(ert-deftest spacemacs-misc-dumb-jump-only-when-nothing-better ()
  (with-temp-buffer
    (fundamental-mode)
    (should (eq (xref-find-backend) 'dumb-jump)))
  (with-temp-buffer
    (emacs-lisp-mode)
    (should (eq (xref-find-backend) 'elisp)))
  ;; Neither does it take precedence over a backend for all buffers.
  (with-temp-buffer
    (let ((xref-backend-functions (list (lambda () 'global))))
      (spacemacs-misc/init-dumb-jump)
      (should (eq (xref-find-backend) 'global)))))

(ert-deftest spacemacs-misc-dumb-jump-selector-follows-the-layers ()
  (require 'dumb-jump)
  (dolist (case '(((ivy helm) ivy) ((ivy) ivy) ((helm) helm) (nil unset)))
    (let ((dumb-jump-selector 'unset)
          (xref-backend-functions nil))
      (cl-letf (((symbol-function 'configuration-layer/layer-used-p)
                 (lambda (layer) (memq layer (car case)))))
        (spacemacs-misc/init-dumb-jump))
      (should (eq dumb-jump-selector (cadr case))))))

(ert-deftest spacemacs-misc-documentation-key-loads-devdocs-on-use ()
  (should (eq (lookup-key spacemacs-default-map "hbd")
              'spacemacs/browse-docs-online-at-point))
  (should (commandp 'spacemacs/browse-docs-online-at-point))
  (let (searched)
    (require 'devdocs)
    (cl-letf (((symbol-function 'devdocs-search)
               (lambda (&rest _) (interactive) (setq searched t))))
      (call-interactively 'spacemacs/browse-docs-online-at-point))
    (should searched)))
