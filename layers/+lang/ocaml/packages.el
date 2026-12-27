;;; packages.el --- ocaml Layer packages File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defconst ocaml-packages
  '(
    company
    dune
    evil-matchit
    flycheck
    (flycheck-ocaml :toggle (configuration-layer/layer-used-p 'syntax-checking))
    ggtags
    imenu
    merlin
    (merlin-company :requires (company merlin))
    merlin-eldoc
    merlin-iedit
    ocamlformat
    ocp-indent
    projectile
    smartparens
    tuareg
    utop))

(defun ocaml/post-init-company ()
  ;; Both ocamllsp clients provide completion-at-point. Merlin installs
  ;; its more specific backend when its minor mode starts.
  (spacemacs|add-company-backends
    :backends company-capf
    :modes tuareg-mode
    :variables company-tooltip-align-annotations t))

(defun ocaml/init-dune ()
  (use-package dune
    :defer t
    :init
    (dolist (mode '(tuareg-mode dune-mode))
      (spacemacs/declare-prefix-for-mode mode "mc" "compile/check")
      (spacemacs/declare-prefix-for-mode mode "mt" "test")
      (spacemacs/set-leader-keys-for-major-mode mode
        "cb" 'spacemacs/ocaml-dune-build
        "ce" 'spacemacs/ocaml-dune-bench
        "cf" 'spacemacs/ocaml-dune-check-format
        "ci" 'spacemacs/ocaml-dune-index
        "cd" 'spacemacs/ocaml-dune-doc
        "cn" 'spacemacs/ocaml-dune-new
        "cx" 'spacemacs/ocaml-dune-exec
        "cX" 'spacemacs/ocaml-dune-exec-target
        "c." 'spacemacs/ocaml-dune-rerun
        "ta" 'spacemacs/ocaml-dune-test
        "td" 'spacemacs/ocaml-dune-test-directory
        "tl" 'spacemacs/ocaml-dune-test-last
        "ts" 'spacemacs/ocaml-dune-test-select
        "tt" 'spacemacs/ocaml-dune-test-current
        "tT" 'spacemacs/ocaml-dune-alcotest
        "tw" 'spacemacs/ocaml-dune-test-watch
        "tc" 'spacemacs/ocaml-dune-coverage
        "tC" 'spacemacs/ocaml-dune-coverage-open
        "tP" 'spacemacs/ocaml-dune-promote
        "tp" 'spacemacs/ocaml-dune-runtest-and-promote))
    (spacemacs/declare-prefix-for-mode 'dune-mode "mi" "insert-form")
    (spacemacs/set-leader-keys-for-major-mode 'dune-mode
      "cc" 'compile
      "ia" 'dune-insert-alias-form
      "ic" 'dune-insert-copyfiles-form
      "id" 'dune-insert-ignored-subdirs-form
      "ie" 'dune-insert-executable-form
      "ii" 'dune-insert-install-form
      "il" 'dune-insert-library-form
      "im" 'dune-insert-menhir-form
      "ip" 'dune-insert-ocamllex-form
      "ir" 'dune-insert-rule-form
      "it" 'dune-insert-tests-form
      "iv" 'dune-insert-env-form
      "ix" 'dune-insert-executables-form
      "iy" 'dune-insert-ocamlyacc-form)))

(defun ocaml/post-init-evil-matchit ()
  (add-hook 'tuareg-mode-hook #'evil-matchit-mode))

(defun ocaml/post-init-flycheck ()
  (add-hook 'merlin-mode-hook #'spacemacs//ocaml-setup-flycheck))

(defun ocaml/init-flycheck-ocaml ()
  (use-package flycheck-ocaml
    :defer t
    :init
    (with-eval-after-load 'merlin
      (flycheck-ocaml-setup))))

(defun ocaml/post-init-ggtags ()
  (add-hook 'tuareg-mode-local-vars-hook #'spacemacs/ggtags-mode-enable))

(defun ocaml/init-merlin ()
  (use-package merlin
    :defer t
    :init
    ;; Attach Merlin commands to its minor mode so a directory-local backend
    ;; can change without replacing key bindings in other Tuareg buffers.
    (spacemacs/set-leader-keys-for-minor-mode 'merlin-mode
      "c" "compile/check"
      "E" "errors"
      "g" "goto"
      "h" "help"
      "r" "refactor"
      "cp" 'merlin-configuration-check
      "cv" 'merlin-goto-project-file
      "Ec" 'merlin-error-check
      "En" 'merlin-error-next
      "EN" 'merlin-error-prev
      "gb" 'merlin-pop-stack
      "gG" 'spacemacs/merlin-locate-other-window
      "gl" 'merlin-locate-ident
      "gi" 'merlin-switch-to-ml
      "gI" 'merlin-switch-to-mli
      "gj" 'merlin-jump
      "gn" 'merlin-next-hole
      "gN" 'merlin-previous-hole
      "go" 'merlin-occurrences
      "gO" 'merlin-project-occurrences
      "gt" 'merlin-locate-type
      "v" 'spacemacs/ocaml-expand-selection
      "hh" 'merlin-document
      "ht" 'merlin-type-enclosing
      "hT" 'merlin-type-expr
      "hs" 'merlin-search
      "rc" 'merlin-construct
      "rd" 'merlin-destruct
      "rx" 'spacemacs/ocaml-extract-region
      "ro" 'merlin-refactor-open
      "rO" 'merlin-refactor-open-qualify)))

(defun ocaml/init-merlin-company ()
  (use-package merlin-company
    :defer t
    :config
    ;; On first load merlin-company prepends a bare backend. It wins
    ;; before Company can consult the group with the user's snippets.
    (when (and (local-variable-p 'company-backends)
               (member '(merlin-company-backend :with company-yasnippet :separate)
                       company-backends))
      (setq-local company-backends (remq 'merlin-company-backend company-backends))))
  (spacemacs|add-company-backends
    :backends merlin-company-backend
    :modes merlin-mode
    :variables merlin-completion-with-doc t))

(defun ocaml/init-merlin-iedit ()
  (use-package merlin-iedit
    :defer t
    :init
    (spacemacs/set-leader-keys-for-minor-mode 'merlin-mode
      "re" 'spacemacs/ocaml-iedit-occurrences)))

(defun ocaml/post-init-imenu ()
  (add-hook 'merlin-mode-hook #'merlin-use-merlin-imenu))

(defun ocaml/init-merlin-eldoc ()
  (use-package merlin-eldoc
    :defer t
    :hook (merlin-mode . merlin-eldoc-setup)))

(defun ocaml/init-ocamlformat ()
  (use-package ocamlformat
    :commands ocamlformat
    :init
    (add-hook 'tuareg-mode-local-vars-hook #'spacemacs//ocaml-setup-format-on-save)
    (spacemacs/set-leader-keys-for-major-mode 'tuareg-mode
      "f" #'ocamlformat)))

(defun ocaml/init-ocp-indent ()
  (use-package ocp-indent
    :defer t
    :init
    (add-hook 'tuareg-mode-hook #'ocp-setup-indent)
    (spacemacs/set-leader-keys-for-major-mode 'tuareg-mode
      "=" 'ocp-indent-buffer)))

(defun ocaml/pre-init-projectile ()
  (spacemacs|use-package-add-hook projectile
    :post-config
    (dolist (marker '("dune-project" "dune-workspace"))
      (add-to-list 'projectile-project-root-files marker))))

(defun ocaml/post-init-smartparens ()
  (with-eval-after-load 'smartparens
    ;; don't auto-close apostrophes (type 'a = foo) and backticks (`Foo)
    (sp-local-pair 'tuareg-mode "'" nil :actions nil)
    (sp-local-pair 'tuareg-mode "`" nil :actions nil)))

(defun ocaml/init-tuareg ()
  (use-package tuareg
    :bind (:map tuareg-mode-map
                ;; Workaround to preserve vim backspace in normal mode
                ([backspace] . nil))
    ;; Leave .mly to Tuareg's dedicated Menhir mode.
    :mode (("\\.ml[il]?\\'" . tuareg-mode)
           ("\\.topml\\'" . tuareg-mode))
    :defer t
    :init
    (setq spacemacs--ocaml-opam-start-directory default-directory)
    ;; Tuareg loads tuareg-opam for ordinary .ml files. Only the body
    ;; of tuareg-opam-mode needs these legacy variables, before its hooks.
    (with-eval-after-load 'tuareg-opam
      (when (and (boundp 'tuareg-opam--allowed-file-name-masks)
                 (not (boundp 'tuareg-opam--flymake-proc-allowed-file-name-masks)))
        (define-advice tuareg-opam-mode (:before () spacemacs//ocaml-opam-flymake)
          (require 'flymake-proc))))
    (dolist (mode '(tuareg-mode dune-mode tuareg-opam-mode))
      (add-hook (intern (format "%s-hook" mode)) #'spacemacs//ocaml-load-opam-libraries -95)
      (let ((hook (intern (format "%s-local-vars-hook" mode))))
        (add-hook hook #'spacemacs//ocaml-setup-opam-switch -90)
        (add-hook hook #'spacemacs//ocaml-setup-project -80))
      (spacemacs/declare-prefix-for-mode mode "mp" "packages")
      (spacemacs/set-leader-keys-for-major-mode mode
        "pv" 'spacemacs/ocaml-find-package-file
        "ps" 'spacemacs/ocaml-opam-list
        "pl" 'spacemacs/ocaml-opam-lint
        "pd" 'spacemacs/ocaml-opam-plan
        "pi" 'spacemacs/ocaml-opam-install-deps))
    (add-hook 'tuareg-mode-local-vars-hook #'spacemacs//ocaml-setup-backend)
    (spacemacs/declare-prefix-for-mode 'tuareg-mode "mg" "goto")
    (spacemacs/declare-prefix-for-mode 'tuareg-mode "mh" "help")
    (spacemacs/declare-prefix-for-mode 'tuareg-mode "mT" "toggle")
    (spacemacs/set-leader-keys-for-major-mode 'tuareg-mode
      "ga" 'tuareg-find-alternate-file
      "gA" 'ff-find-other-file-other-window
      "g[" 'spacemacs/ocaml-previous-phrase
      "g]" 'spacemacs/ocaml-next-phrase
      "V" 'spacemacs/ocaml-mark-phrase
      "hi" 'spacemacs/ocaml-preview-interface
      "Ti" 'spacemacs/ocaml-toggle-inlay-hints
      "dd" #'spacemacs/ocaml-debug
      "cc" 'compile)
    (dolist (mode '(tuareg-mode dune-mode))
      (spacemacs/declare-prefix-for-mode mode "md" "debug")
      (spacemacs/set-leader-keys-for-major-mode mode
        "dD" #'spacemacs/ocaml-dune-debug))
    ;; Tuareg autoloads only the launcher. The controls need a live session.
    (with-eval-after-load 'ocamldebug
      (dolist (mode '(tuareg-mode ocamldebug-mode))
        (spacemacs/declare-prefix-for-mode mode "md" "debug")
        (spacemacs/set-leader-keys-for-major-mode mode
          "db" #'spacemacs/ocaml-debug-break
          "dB" #'spacemacs/ocaml-debug-delete
          "dl" #'spacemacs/ocaml-debug-breakpoints
          "dq" #'spacemacs/ocaml-debug-quit
          "dr" #'spacemacs/ocaml-debug-rewind
          "du" #'spacemacs/ocaml-debug-up
          "dU" #'spacemacs/ocaml-debug-down
          "dc" #'spacemacs/ocaml-debug-run
          "df" #'spacemacs/ocaml-debug-finish
          "dn" #'spacemacs/ocaml-debug-next
          "dp" #'spacemacs/ocaml-debug-print
          "ds" #'spacemacs/ocaml-debug-step
          "dS" #'spacemacs/ocaml-debug-backstep
          "dt" #'spacemacs/ocaml-debug-backtrace)))
    ;; Make OCaml-generated files invisible to filename completion
    (dolist (ext '(".cmo" ".cmx" ".cma" ".cmxa" ".cmi" ".cmxs" ".cmt" ".cmti" ".annot"))
      (add-to-list 'completion-ignored-extensions ext))))

(defun ocaml/init-utop ()
  (use-package utop
    :defer t
    :init
    (add-hook 'tuareg-mode-hook #'spacemacs//ocaml-setup-utop)
    (add-hook 'utop-mode-hook #'spacemacs//ocaml-utop-connect)
    (spacemacs/register-repl 'utop 'spacemacs/ocaml-start-or-switch-repl "ocaml")
    (dolist (mode '(tuareg-mode dune-mode))
      (spacemacs/declare-prefix-for-mode mode "ms" "repl")
      (spacemacs/set-leader-keys-for-major-mode mode
        "'"  'spacemacs/ocaml-start-or-switch-repl
        "si" 'spacemacs/ocaml-start-or-switch-repl
        "sd" 'spacemacs/ocaml-dune-utop
        "st" 'spacemacs/ocaml-dune-utop-target
        "sS" 'spacemacs/ocaml-utop-show
        "sc" 'spacemacs/ocaml-utop-clear
        "sk" 'spacemacs/ocaml-utop-interrupt
        "sq" 'spacemacs/ocaml-utop-exit
        "sn" 'spacemacs/ocaml-utop-restart
        "sN" 'spacemacs/ocaml-utop-restart-and-go))
    (spacemacs/set-leader-keys-for-major-mode 'tuareg-mode
      "sb" 'spacemacs/utop-eval-buffer
      "sB" 'spacemacs/utop-eval-buffer-and-go
      "sp" 'spacemacs/utop-eval-phrase
      "sP" 'spacemacs/utop-eval-phrase-and-go
      "sr" 'spacemacs/utop-eval-region
      "sR" 'spacemacs/utop-eval-region-and-go)
    (spacemacs/declare-prefix-for-mode 'utop-mode "ms" "repl")
    (spacemacs/set-leader-keys-for-major-mode 'utop-mode
      "'"  'spacemacs/ocaml-utop-switch-back
      "ss" 'spacemacs/ocaml-utop-switch-back
      "sc" 'spacemacs/ocaml-utop-clear
      "sn" 'spacemacs/ocaml-utop-restart
      "sk" 'utop-interrupt
      "sq" 'utop-exit)
    :config
    ;; Keep the native UTop shortcuts in Tuareg on the same session.
    (with-eval-after-load 'tuareg
      (define-key tuareg-mode-map [remap utop] #'spacemacs/ocaml-start-or-switch-repl)
      (define-key tuareg-mode-map [remap utop-switch-to-repl] #'spacemacs/ocaml-start-or-switch-repl)
      (define-key tuareg-mode-map [remap utop-kill] #'spacemacs/ocaml-utop-kill)
      (define-key tuareg-mode-map [remap utop-interrupt] #'spacemacs/ocaml-utop-interrupt)
      (define-key tuareg-mode-map [remap utop-exit] #'spacemacs/ocaml-utop-exit)
      (define-key tuareg-mode-map [remap utop-eval-phrase] #'spacemacs/utop-eval-phrase)
      (define-key tuareg-mode-map [remap utop-eval-region] #'spacemacs/utop-eval-region)
      (define-key tuareg-mode-map [remap utop-eval-buffer] #'spacemacs/utop-eval-buffer))
    (define-key utop-mode-map [remap utop] #'spacemacs/ocaml-start-or-switch-repl)
    (define-key utop-mode-map [remap utop-switch-to-recent-buffer]
                #'spacemacs/ocaml-utop-switch-back)
    (when (fboundp 'utop-completion-at-point)
      (define-key utop-mode-map (kbd "TAB") #'completion-at-point))
    (with-eval-after-load 'evil
      (evil-define-key 'insert utop-mode-map
        (kbd "C-l") #'spacemacs/ocaml-utop-clear
        (kbd "C-j") #'utop-history-goto-next
        (kbd "C-k") #'utop-history-goto-prev))
    (define-key utop-mode-map (kbd "C-j") 'utop-history-goto-next)
    (define-key utop-mode-map (kbd "C-k") 'utop-history-goto-prev)))
