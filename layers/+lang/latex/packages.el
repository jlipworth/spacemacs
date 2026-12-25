;;; packages.el --- Latex Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defconst latex-packages
  '(
    auctex
    (cdlatex :location (recipe
                        :fetcher github
                        :repo "jlipworth/cdlatex"
                        :commit "e2b83118acacb33559a7f2910a578686dde3aa23")
             :toggle latex-enable-cdlatex)
    company
    math-symbol-lists
    (company-math :requires company math-symbol-lists)
    (company-auctex :location (recipe
                               :fetcher github
                               :repo "jlipworth/company-auctex"
                               :commit "ce22b03745b69122d1f516760421864a9e6164c2")
                    :requires company)
    (company-reftex :location (recipe
                               :fetcher github
                               :repo "jlipworth/company-reftex"
                               :commit "1046574c1cbe6764d15f5993de2f9858e7aeee46")
                    :requires company)
    evil-matchit
    (evil-tex :location (recipe
                         :fetcher github
                         :repo "jlipworth/evil-tex"
                         :commit "c6ea7ee9dec1a8e217f9882077c3dcbaf777d16e"))
    flycheck
    ggtags
    (lsp-latex :location (recipe
                          :fetcher github
                          :repo "jlipworth/lsp-latex"
                          :commit "0b1353cf12710992dd41a0fa26edf18cb6b74f29")
               :requires lsp-mode)
    (magic-latex-buffer :location (recipe
                                   :fetcher github
                                   :repo "jlipworth/magic-latex-buffer"
                                   :commit "f07bb0004d8ee3e667fd136af7a0026b537f3c7d")
                        :toggle latex-enable-magic)
    smartparens
    (reftex :location built-in)
    (spacemacs-latex :location local :requires auctex)
    typo
    which-key
    yasnippet))

(defun latex/post-init-company ()
  (spacemacs//latex-setup-company))

(defun latex/init-auctex ()
  (use-package tex
    :defer t
    :init
    (setq TeX-engine latex-build-engine
          TeX-auto-save t
          TeX-parse-self t
          LaTeX-syntactic-comments t
          ;; Synctex support (`TeX-mode' activates the global minor mode when non-nil)
          TeX-source-correlate-mode t
          TeX-source-correlate-start-server nil
          ;; Don't insert line-break at inline math
          LaTeX-fill-break-at-separators nil)
    (when latex-enable-auto-fill
      (add-hook 'LaTeX-mode-hook 'latex/auto-fill-mode))
    (when latex-enable-folding
      (add-hook 'LaTeX-mode-hook 'TeX-fold-mode))
    (add-hook 'LaTeX-mode-hook 'LaTeX-math-mode)
    (add-hook 'LaTeX-mode-hook 'TeX-PDF-mode)
    (add-hook 'LaTeX-mode-hook #'spacemacs//latex-setup-backend)
    (when latex-refresh-preview
      (add-hook 'TeX-after-compilation-finished-functions
                #'spacemacs//latex-refresh-output))
    :config
    ;; Recent AUCTeX loads preview from LaTeX-mode itself.  Keep the
    ;; fallback for versions that lack the setup autoload.
    (unless (fboundp 'LaTeX-preview-setup)
      (require 'preview))
    (spacemacs//latex-setup-pdf-tools)

    ;; Key bindings for plain TeX
    (dolist (mode '(tex-mode latex-mode context-mode))
      (spacemacs/set-leader-keys-for-major-mode mode
        "\\"  'TeX-insert-macro                            ;; C-c C-m
        "-"   'TeX-recenter-output-buffer                  ;; C-c C-l
        "%"   'TeX-comment-or-uncomment-paragraph          ;; C-c %
        ";"   'comment-or-uncomment-region                 ;; C-c ; or C-c :
        "k"   (if (and (eq mode 'latex-mode)
                       (configuration-layer/package-used-p 'spacemacs-latex))
                  'spacemacs/latex-stop-build
                'TeX-kill-job)
        "l"   'TeX-recenter-output-buffer                  ;; C-c C-l
        "m"   'TeX-insert-macro                            ;; C-c C-m
        "n"   'TeX-next-error                              ;; C-c `
        "N"   'TeX-previous-error                          ;; M-g p
        "v"   'TeX-view                                    ;; C-c C-v
        ;; TeX-doc is a very slow function
        "hd"  'TeX-doc
        "xb"  'latex/font-bold
        "xc"  'latex/font-code
        "xe"  'latex/font-emphasis
        "xi"  'latex/font-italic
        "xr"  'latex/font-clear
        "xo"  'latex/font-oblique
        "xfc" 'latex/font-small-caps
        "xff" 'latex/font-sans-serif
        "xfr" 'latex/font-serif)
      (spacemacs/declare-prefix-for-mode mode "mxf" "fonts")
      (unless (and (eq latex-backend 'lsp)
                   (eq mode 'latex-mode))
        (spacemacs/declare-prefix-for-mode mode "mh" "help")
        (spacemacs/declare-prefix-for-mode mode "mx" "text/fonts")
        (spacemacs/set-leader-keys-for-major-mode mode
          "a"   'TeX-command-run-all                         ;; C-c C-a
          "b"   'latex/build))
      (when dotspacemacs-major-mode-emacs-leader-key
        (spacemacs/set-leader-keys-for-major-mode mode
          dotspacemacs-major-mode-emacs-leader-key 'TeX-command-master))
      (when dotspacemacs-major-mode-leader-key
        (spacemacs/set-leader-keys-for-major-mode mode
          dotspacemacs-major-mode-leader-key 'TeX-command-master))
      (when latex-enable-folding
        (spacemacs/set-leader-keys-for-major-mode mode
          ;; the following commands are mostly not autoloaded, but that's fine
          ;; because `TeX-fold-mode' is added to `LaTeX-mode-hook'
          "z=" 'TeX-fold-math
          "zb" 'TeX-fold-buffer
          "zB" 'TeX-fold-clearout-buffer
          "ze" 'TeX-fold-env
          "zI" 'TeX-fold-clearout-item
          "zm" 'TeX-fold-macro
          "zp" 'TeX-fold-paragraph
          "zP" 'TeX-fold-clearout-paragraph
          "zr" 'TeX-fold-region
          "zR" 'TeX-fold-clearout-region
          "zz" 'TeX-fold-dwim)
        (spacemacs/declare-prefix-for-mode mode "mz" "fold")))

    ;; Key bindings specific to LaTeX
    (spacemacs/set-leader-keys-for-major-mode 'latex-mode
      "*"   'LaTeX-mark-section      ;; C-c *
      "."   'LaTeX-mark-environment  ;; C-c .
      "ii"   'LaTeX-insert-item       ;; C-c C-j
      "s"   'LaTeX-section           ;; C-c C-s
      "fe"  'LaTeX-fill-environment  ;; C-c C-q C-e
      "fp"  'LaTeX-fill-paragraph    ;; C-c C-q C-p
      "fr"  'LaTeX-fill-region       ;; C-c C-q C-r
      "fs"  'LaTeX-fill-section      ;; C-c C-q C-s
      "pb"  'preview-buffer
      "pB"  'preview-clearout-buffer
      "pc"  'preview-clearout
      "pd"  'preview-document
      "pD"  'preview-clearout-document
      "pe"  'preview-environment
      "pf"  'preview-cache-preamble
      "pp"  'preview-at-point
      "pP"  'preview-clearout-at-point
      "pr"  'preview-region
      "pR"  'preview-clearout
      "ps"  'preview-section
      "pS"  'preview-clearout-section
      "xB"  'latex/font-medium
      "xr"  'latex/font-clear
      "xfa" 'latex/font-calligraphic
      "xfn" 'latex/font-normal
      "xfu" 'latex/font-upright)

    ;; Rebind latex keys to avoid conflicts with lsp mode
    (if (eq latex-backend 'lsp)
        (spacemacs/set-leader-keys-for-major-mode 'latex-mode
          "au"   'TeX-command-run-all
          "c"    'latex/build
          "ic"   'LaTeX-close-environment ;; C-c ]
          "ie"   'LaTeX-environment)       ;; C-c C-e
      (spacemacs/set-leader-keys-for-major-mode 'latex-mode
        "c"   'LaTeX-close-environment ;; C-c ]
        "e"   'LaTeX-environment))       ;; C-c C-e

    ;; Declare prefixes
    (spacemacs/declare-prefix-for-mode 'latex-mode "mi" "insert")
    (spacemacs/declare-prefix-for-mode 'latex-mode "mp" "preview")
    (spacemacs/declare-prefix-for-mode 'latex-mode "mf" "fill")))

(defun latex/init-cdlatex ()
  ;; Expanding use-package :commands loads help-mode even when the
  ;; optional package is disabled.  Install only these explicit autoloads.
  (autoload 'cdlatex-tab "cdlatex" nil t)
  (autoload 'cdlatex-math-symbol "cdlatex" nil t)
  (autoload 'cdlatex-math-modify "cdlatex" nil t)
  (autoload 'cdlatex-command-help "cdlatex" nil t)
  (autoload 'spacemacs/latex-math-tab "spacemacs-latex-math" nil t)
  ;; Leave TAB, the math prefix and completion/snippet maps intact.
  (with-eval-after-load 'latex
    (spacemacs/set-leader-keys-for-major-mode 'latex-mode
      "i TAB" #'spacemacs/latex-math-tab
      "im"    #'cdlatex-math-symbol
      "iM"    #'cdlatex-math-modify
      "i?"    #'cdlatex-command-help)))

(defun latex/post-init-evil-matchit ()
  (add-hook 'LaTeX-mode-hook 'evil-matchit-mode))

(defun latex/post-init-flycheck ()
  ;; Flycheck tests exact major mode names.  AUCTeX 14 uses LaTeX-mode.
  (spacemacs/enable-flycheck 'LaTeX-mode)
  (spacemacs/enable-flycheck 'latex-mode)
  ;; syntax-checking starts global Flycheck from prog-mode-hook.  LaTeX
  ;; derives from text-mode, so the first document can miss that hook.
  (when (and syntax-checking-enable-by-default (not (eq latex-backend 'lsp)))
    (dolist (hook '(LaTeX-mode-local-vars-hook latex-mode-local-vars-hook))
      (add-hook hook #'spacemacs//latex-defer-flycheck))))

(defun latex/init-evil-tex ()
  (use-package evil-tex
    :defer t
    :init
    (add-hook 'LaTeX-mode-hook #'spacemacs//latex-enable-evil-tex)
    (setq evil-tex-toggle-override-m nil)
    (setq evil-tex-toggle-override-t nil)
    :config
    (spacemacs/declare-prefix-for-mode 'latex-mode "mq"
      (cons "evil-tex toggles" evil-tex-toggle-map))))

(defun latex/init-reftex ()
  (add-hook 'LaTeX-mode-hook 'turn-on-reftex)
  (setq reftex-plug-into-AUCTeX '(nil nil t t t)
        reftex-use-fonts t)
  (let ((prefix (if (eq latex-backend 'lsp) "R" "r")))
    (spacemacs/declare-prefix-for-mode 'latex-mode (concat "m" prefix) "reftex")
    (spacemacs/set-leader-keys-for-major-mode 'latex-mode
      (concat prefix "c")    'reftex-citation
      (concat prefix "g")    'reftex-grep-document
      (concat prefix "i")    'reftex-index-selection-or-word
      (concat prefix "I")    'reftex-display-index
      (concat prefix " " "TAB") 'reftex-index
      (concat prefix "l")    'reftex-label
      (concat prefix "p")    'reftex-index-phrase-selection-or-word
      (concat prefix "P")    'reftex-index-visit-phrases-buffer
      (concat prefix "r")    'reftex-reference
      (concat prefix "s")    'reftex-search-document
      (concat prefix "t")    'reftex-toc
      (concat prefix "T")    'reftex-toc-recenter
      (concat prefix "v")    'reftex-view-crossref)))

(defun latex/post-init-ggtags ()
  (dolist (hook '(LaTeX-mode-local-vars-hook latex-mode-local-vars-hook))
    (add-hook hook #'spacemacs/ggtags-mode-enable)))

(defun latex/init-spacemacs-latex ()
  ;; Each workflow has a separate autoload.  Opening a document should not
  ;; load a formatter, scan the project, or start a background process.
  (autoload 'spacemacs//latex-master-file "spacemacs-latex-project")
  (autoload 'spacemacs/latex-project-info "spacemacs-latex-project" nil t)
  (autoload 'spacemacs/latex-select-master "spacemacs-latex-project" nil t)
  (when latex-enable-project-hints
    (autoload 'spacemacs//latex-apply-project-hints "spacemacs-latex-project")
    (dolist (hook '(LaTeX-mode-local-vars-hook latex-mode-local-vars-hook))
      (add-hook hook #'spacemacs//latex-apply-project-hints)))
  (autoload 'spacemacs/latex-cancel-texlab-build "spacemacs-latex-build" nil t)
  (autoload 'spacemacs/latex-stop-build "spacemacs-latex-build" nil t)
  (autoload 'spacemacs/latex-toggle-continuous-build "spacemacs-latex-build" nil t)
  (autoload 'spacemacs/latex-insert-citation "spacemacs-latex-cite" nil t)
  (autoload 'spacemacs/latex-count-words "spacemacs-latex-count" nil t)
  (autoload 'spacemacs/latex-diff-revisions "spacemacs-latex-diff" nil t)
  (autoload 'spacemacs/latex-figure-drop-mode "spacemacs-latex-figure" nil t)
  (autoload 'spacemacs/latex-insert-figure "spacemacs-latex-figure" nil t)
  (autoload 'spacemacs/latex-format-buffer "spacemacs-latex-format" nil t)
  (autoload 'spacemacs/latex-insert-symbol "spacemacs-latex-math" nil t)
  (autoload 'spacemacs/latex-toggle-auto-preview "spacemacs-latex-preview" nil t)
  (autoload 'spacemacs/latex-check-prose "spacemacs-latex-prose" nil t)
  (autoload 'spacemacs/latex-jump-to-item "spacemacs-latex-review" nil t)
  (autoload 'spacemacs/latex-review-references "spacemacs-latex-review" nil t)
  (autoload 'spacemacs/latex-toggle-outline "spacemacs-latex-review" nil t)
  (autoload 'spacemacs/latex-stage-submission "spacemacs-latex-submit" nil t)
  (autoload 'spacemacs/latex-edit-table "spacemacs-latex-table" nil t)
  (autoload 'spacemacs/latex-paste-table "spacemacs-latex-table" nil t)
  (autoload 'spacemacs/latex-insert-template "spacemacs-latex-template" nil t)
  (with-eval-after-load 'latex
    ;; Keep the LSP format prefix.  Its buffer command can silently do
    ;; nothing with TexLab's default LaTeX formatter.
    (when (eq latex-backend 'lsp)
      (define-key LaTeX-mode-map [remap lsp-format-buffer]
                  #'spacemacs/latex-format-buffer))
    (spacemacs/declare-prefix-for-mode 'latex-mode "mP" "project")
    (spacemacs/declare-prefix-for-mode 'latex-mode "mB" "build")
    (when (eq latex-backend 'lsp)
      (with-eval-after-load 'lsp-latex
        (spacemacs/declare-prefix-for-mode 'latex-mode "mL" "TexLab")
        (spacemacs/set-leader-keys-for-major-mode 'latex-mode
          "Lb" #'lsp-latex-build
          "Le" #'lsp-latex-change-environment-most-inner
          "Lg" #'lsp-latex-show-dependency-graph
          "Lk" #'spacemacs/latex-cancel-texlab-build
          "Lv" #'lsp-latex-forward-search)))
    (spacemacs/set-leader-keys-for-major-mode 'latex-mode
      "Ba" #'TeX-command-run-all
      "Bb" #'latex/build
      "Bc" #'TeX-clean
      "Be" #'TeX-error-overview
      "Bk" #'spacemacs/latex-stop-build
      "Bl" #'TeX-recenter-output-buffer
      "Bm" #'TeX-command-master
      "Br" #'TeX-command-run-all-region
      "Bs" #'LaTeX-command-run-all-section
      "Bv" #'TeX-view
      "Bw" #'spacemacs/latex-toggle-continuous-build
      "Pb" #'reftex-create-bibtex-file
      "Pd" #'spacemacs/latex-diff-revisions
      "Pi" #'spacemacs/latex-project-info
      "Pj" #'spacemacs/latex-jump-to-item
      "Pl" #'reftex-goto-label
      "Pm" #'spacemacs/latex-select-master
      "Po" #'spacemacs/latex-toggle-outline
      "Pp" #'spacemacs/latex-check-prose
      "Pr" #'spacemacs/latex-review-references
      "Ps" #'spacemacs/latex-stage-submission
      "Pu" #'reftex-parse-one
      "PU" #'reftex-parse-all
      (if (eq latex-backend 'lsp) "iC" "ic") #'spacemacs/latex-insert-citation
      "if" #'spacemacs/latex-insert-figure
      "iF" #'spacemacs/latex-figure-drop-mode
      "is" #'spacemacs/latex-insert-symbol
      "it" #'spacemacs/latex-insert-template
      "iT" #'spacemacs/latex-paste-table
      "pa" #'spacemacs/latex-toggle-auto-preview
      "t"  #'spacemacs/latex-edit-table
      "w"  #'spacemacs/latex-count-words
      (if (eq latex-backend 'lsp) "==" "=") #'spacemacs/latex-format-buffer)))

(defun latex/post-init-smartparens ()
  (add-hook 'LaTeX-mode-hook #'spacemacs//activate-smartparens))

(defun latex/post-init-typo ()
  ;; Typo mode isn't useful for LaTeX.
  (defun spacemacs//disable-typo-mode ()
    (typo-mode -1))
  (add-hook 'LaTeX-mode-hook 'spacemacs//disable-typo-mode))

(defun latex/post-init-yasnippet ()
  (add-hook 'LaTeX-mode-hook 'spacemacs/load-yasnippet))

(defun latex/post-init-which-key ()
  (push '((nil . "\\`latex/font-\\(.+\\)\\'") . (nil . "\\1"))
        which-key-replacement-alist))

(defun latex/init-magic-latex-buffer ()
  (use-package magic-latex-buffer
    :defer t
    :spacediminish (magic-latex-buffer " ✦" " mL")
    :init
    (add-hook 'TeX-update-style-hook #'spacemacs//latex-enable-magic)
    (setq magic-latex-enable-block-highlight t
          magic-latex-enable-suscript t
          magic-latex-enable-pretty-symbols t
          magic-latex-enable-block-align nil
          magic-latex-enable-inline-image nil)))

(defun latex/init-lsp-latex ()
  (use-package lsp-latex
    :defer t))

(defun latex/init-math-symbol-lists ()
  (use-package math-symbol-lists
    :defer t))

(defun latex/init-company-math ()
  (use-package company-math
    :defer t))

(defun latex/init-company-auctex ()
  (use-package company-auctex
    :defer t
    :config
    ;; Packages accepting an optional search limit can bound their own scans.
    (when (and (fboundp 'company-auctex-prefix)
               (equal (func-arity #'company-auctex-prefix) '(1 . 1)))
      (advice-add 'company-auctex-prefix :around #'spacemacs//latex-company-command-prefix))))

(defun latex/init-company-reftex ()
  (use-package company-reftex
    :defer t
    :config
    (advice-add 'company-reftex-citations :around #'spacemacs//latex-company-citation)))
