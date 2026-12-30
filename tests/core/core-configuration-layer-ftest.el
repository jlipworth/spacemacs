;;; core-configuration-layer-ftest.el --- Spacemacs Functional Test File
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Sylvain Benner <sylvain.benner@gmail.com>
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.


(require 'core-configuration-layer)

;; ---------------------------------------------------------------------------
;; configuration-layer//declare-used-layers
;; ---------------------------------------------------------------------------

(ert-deftest test-declare-layers--bootstrap-layer-always-first ()
  (let ((dotspacemacs-distribution 'spacemacs)
        (dotspacemacs-configuration-layers '(emacs-lisp
                                             (git :variables foo 'bar)))
        configuration-layer--used-layers
        (configuration-layer--indexed-layers (make-hash-table)))
    (configuration-layer/discover-layers 'refresh-index)
    (configuration-layer//declare-used-layers dotspacemacs-configuration-layers)
    (should (eq 'spacemacs-bootstrap
                (car configuration-layer--used-layers)))))

(ert-deftest test-declare-layers--defaults-layer-is-second-for-base-distribution ()
  (let ((dotspacemacs-distribution 'spacemacs-base)
        (dotspacemacs-configuration-layers '(emacs-lisp
                                             (git :variables foo 'bar)))
        configuration-layer--used-layers
        (configuration-layer--indexed-layers (make-hash-table)))
    (configuration-layer/discover-layers 'refresh-index)
    (configuration-layer//declare-used-layers dotspacemacs-configuration-layers)
    (should (eq 'spacemacs-defaults (cadr configuration-layer--used-layers)))))

(ert-deftest test-declare-layers--base-layer-is-third-for-base-distribution ()
  (let ((dotspacemacs-distribution 'spacemacs-base)
        (dotspacemacs-configuration-layers '(emacs-lisp
                                             (git :variables foo 'bar)))
        configuration-layer--used-layers
        (configuration-layer--indexed-layers (make-hash-table)))
    (configuration-layer/discover-layers 'refresh-index)
    (configuration-layer//declare-used-layers dotspacemacs-configuration-layers)
    (should (eq 'spacemacs-base (caddr configuration-layer--used-layers)))))

(defun test-declare-layers--start-and-reload (layers &rest variables)
  "Return the used layers after starting with LAYERS and after a reload.
VARIABLES are the backends that the user did not set."
  (let ((dotspacemacs-distribution 'spacemacs-base)
        configuration-layer--used-layers
        configuration-layer--layers-dependencies
        (configuration-layer--indexed-layers (make-hash-table)))
    (mapc #'makunbound variables)
    (unwind-protect
        (cl-loop repeat 2 collect
                 (progn
                   (configuration-layer/discover-layers 'refresh-index)
                   (configuration-layer//declare-used-layers layers)
                   (configuration-layer//load-layers-files
                    configuration-layer--used-layers '("funcs"))
                   (configuration-layer//configure-layers
                    configuration-layer--used-layers)
                   configuration-layer--used-layers))
      (mapc #'makunbound variables))))

(ert-deftest test-declare-layers--reload-uses-the-same-layers ()
  "Backends chosen in `config.el' use their layers from the start."
  (pcase-dolist
      (`(,layers ,used ,unused)
       '(((scala) (lsp dap) ())
         ((csharp) (lsp) ())
         ((ruby) () (prettier lsp))
         ((ruby-on-rails puppet) (ruby) (prettier lsp))
         (((ruby :variables ruby-prettier-on-save t)) (prettier) ())
         (((csharp :variables csharp-backend nil)) () (lsp))
         (((scala :variables scala-backend nil)) (lsp) (dap))
         (((react :variables react-backend 'lsp)) (lsp) (tern))
         ((lsp (react :variables react-backend 'tide)) (lsp tide) (tern))
         ((javascript typescript react svelte vue) () (tern tide lsp))
         ((typescript react tern) (tern) (tide lsp))
         ((tern typescript react) (tern) (tide lsp))
         ((typescript react tide) (tide) (tern lsp))
         ((tide typescript react) (tide) (tern lsp))
         ((typescript svelte vue lsp) (lsp) (tern tide))
         ((lsp typescript svelte vue) (lsp) (tern tide))
         (((javascript :variables javascript-backend 'tern)) (tern) (tide lsp))
         (((javascript :variables javascript-backend 'tide)) (tide) (tern lsp))
         (((javascript :variables javascript-backend 'lsp)) (lsp) (tern tide))
         (((javascript :variables javascript-backend nil)) () (tern tide lsp))
         (((typescript :variables typescript-backend 'tide)) (tide) (tern lsp))
         (((typescript :variables typescript-backend 'lsp)) (lsp) (tern tide))
         (((typescript :variables typescript-backend nil)) () (tern tide lsp))
         (((react :variables react-backend 'tern)) (tern) (tide lsp))
         (((svelte :variables svelte-backend 'lsp)) (lsp) (tern tide))
         (((vue :variables vue-backend 'lsp)) (lsp) (tern tide))
         ((svelte vue (javascript :variables javascript-backend 'tide))
          (tide) (tern lsp))))
    (pcase-let ((`(,start ,reload)
                 (test-declare-layers--start-and-reload
                  layers 'scala-backend 'csharp-backend 'ruby-backend
                  'ruby-prettier-on-save 'react-backend
                  'javascript-backend 'typescript-backend
                  'svelte-backend 'vue-backend 'json-backend)))
      (ert-info ((format "%S" layers))
        (should-not (cl-set-exclusive-or start reload))
        (should-not (cl-set-difference used start))
        (should-not (cl-intersection unused start))))))

;; ---------------------------------------------------------------------------
;; configuration-layer//stable-elpa-verify-archive
;; ---------------------------------------------------------------------------

;; FIXME: Always fail. >_> @syl20bnr
;; (ert-deftest test-stable-elpa-verify-archive--verification-ok ()
;;   (cl-letf (((symbol-function 'configuration-layer//stable-elpa-tarball-local-file)
;;              (lambda ()
;;                (concat spacemacs-test-directory
;;                        "core/data/signed-test-stable-elpa.tar.gz")))
;;             ((symbol-function 'configuration-layer//stable-elpa-tarball-local-sign-file)
;;              (lambda ()
;;                (concat spacemacs-test-directory
;;                        "core/data/signed-test-stable-elpa.tar.gz.sig")))
;;             ((symbol-function 'configuration-layer//stable-elpa-ask-to-continue)
;;              (lambda (x)
;;                (message "Verification Error: %s" x)
;;                nil))
;;             ((symbol-function 'configuration-layer//error)
;;              (lambda (x)
;;                (message "Fatal Error: %s" x)
;;                nil))
;;             ((symbol-function 'message) 'ignore))
;;     (should (equal t (configuration-layer//stable-elpa-verify-archive)))))

(ert-deftest test-stable-elpa-verify-archive--verification-failed ()
  (let (verification-error)
    (cl-letf (((symbol-function 'configuration-layer//stable-elpa-tarball-local-file)
               (lambda ()
                 (concat spacemacs-test-directory
                         "core/data/test-stable-elpa.tar.gz")))
              ((symbol-function 'configuration-layer//stable-elpa-tarball-local-sign-file)
               (lambda ()
                 (concat spacemacs-test-directory
                         "core/data/signed-test-stable-elpa.tar.gz.sig")))
              ((symbol-function 'configuration-layer//stable-elpa-ask-to-continue)
               (lambda (x)
                 (setq verification-error x)
                 nil))
              ((symbol-function 'configuration-layer//error)
               (lambda (x)
                 (message "Fatal Error: %s" x)
                 nil))
              ((symbol-function 'message) 'ignore))
      (should (and (null (configuration-layer//stable-elpa-verify-archive))
                   (string-match-p "^Verification failed!.*"
                                   verification-error))))))
