;;; evil-map-utest.el --- Tests of `evil-map' -*- lexical-binding: t; -*-

(require 'ert)
(require 'evil)
(load (expand-file-name "../../../../layers/+distributions/spacemacs-bootstrap/funcs.el"
                        (file-name-directory (or load-file-name buffer-file-name))) nil t)

(ert-deftest evil-map-runs-a-sequence-with-another-first-key ()
  (let ((evil-visual-state-map (make-sparse-keymap)) ran)
    (eval '(evil-map visual "a" "gv") t)
    (cl-letf (((symbol-function 'execute-kbd-macro) (lambda (keys &rest _) (setq ran keys))))
      (call-interactively (lookup-key evil-visual-state-map "a")))
    (should (equal ran "gv"))))

(ert-deftest evil-map-runs-the-old-binding-of-a-recursive-key ()
  (let ((evil-visual-state-map (make-sparse-keymap)) ran)
    (eval '(evil-map visual "<" "<gv") t)
    (cl-letf (((symbol-function 'execute-kbd-macro) (lambda (keys &rest _) (push keys ran)))
              ((symbol-function 'evil-shift-left) (lambda (&rest _) (interactive) (push 'shift ran))))
      (call-interactively (lookup-key evil-visual-state-map "<")))
    (should (equal ran '("gv" shift)))))
