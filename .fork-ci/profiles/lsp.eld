;; Python with a real language server.
(:layers (lsp auto-completion syntax-checking
          (python :variables python-backend 'lsp python-lsp-server 'pylsp))
 :config (setq lsp-auto-guess-root t))
