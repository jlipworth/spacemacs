;; The layers and options in daily use, all together. Only names and settings:
;; this repository is public.
(:layers
 (helm treemacs multiple-cursors ibuffer
  (ranger :variables ranger-override-dired 'dirvish dirvish-enable-dired-omit nil)
  (spacemacs-layouts :variables persp-autokill-buffer-on-remove 'kill-weak)
  (spell-checking :variables spell-checking-enable-by-default nil enable-flyspell-auto-completion t)
  (git :variables git-enable-magit-delta-plugin (and (executable-find "delta") t))
  (auto-completion :variables
                   auto-completion-return-key-behavior nil
                   auto-completion-tab-key-behavior 'complete
                   auto-completion-enable-snippets-in-popup t)
  syntax-checking
  (lsp :variables lsp-auto-guess-root t lsp-modeline-diagnostics-scope ':file)
  claude-code dap
  (org :variables
       org-todo-dependencies-strategy 'naive-auto
       org-enable-github-support t
       org-enable-mermaid-support t
       org-enable-sticky-header t
       org-enable-valign t
       org-startup-indented t)
  (markdown :variables markdown-hide-markup t markdown-enable-inline-mermaid t)
  (shell :variables shell-default-shell 'vterm vterm-always-compile-module t shell-enable-ghostel-support nil)
  emacs-lisp
  (yaml :variables yaml-enable-lsp t)
  toml csv
  (shell-scripts :variables shell-scripts-backend 'lsp shell-scripts-shfmt-args '("-i" "4" "-ci" "-sr"))
  (vimscript :variables vimscript-backend 'lsp)
  (latex :variables latex-enable-folding t latex-enable-magic t)
  pdf
  (python :variables
          python-backend 'lsp
          python-lsp-server 'pyright
          python-formatter 'ruff
          python-enable-tools '(pip pipenv poetry uv)
          pippel-python-command "python3"
          python-format-on-save t
          python-sort-imports-on-save t
          python-shell-dedicated 'project)
  (c-c++ :variables c-c++-backend 'lsp-clangd c-c++-dap-adapters '(dap-lldb))
  ocaml
  (sql :variables sql-capitalize-keywords t)
  (ess :variables ess-r-backend 'lsp ess-assign-key "\M--" ess-eval-visibly nil)
  (javascript :variables
              javascript-backend 'lsp
              javascript-fmt-tool 'prettier
              javascript-fmt-on-save t
              javascript-repl 'nodejs
              prettier-use-project-biome t)
  (typescript :variables typescript-backend 'lsp typescript-fmt-tool 'prettier typescript-fmt-on-save t)
  react
  (html :variables css-enable-lsp t less-enable-lsp t scss-enable-lsp t html-enable-lsp t web-fmt-tool 'prettier)
  (json :variables json-fmt-tool 'prettier)
  nginx ansible terraform
  (rust :variables rustic-format-trigger 'on-save)
  swift
  (docker :variables docker-dockerfile-backend 'lsp)
  kubernetes windows-scripts)
 :init (setq dotspacemacs-enable-load-hints t
             dotspacemacs-undo-system 'undo-redo))
