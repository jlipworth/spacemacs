;; Packages which the suites under tests/ need beyond the layers they test.
(:layers (emacs-lisp multiple-cursors git
          (org :variables
               org-enable-github-support t
               org-enable-bootstrap-support t
               org-enable-reveal-js-support t
               org-enable-modern-support t
               org-enable-valign t
               org-enable-sticky-header t
               org-enable-mermaid-support t
               org-enable-sidebar-support t
               org-enable-roam-support t
               org-enable-appear-support t)
          (markdown :variables markdown-enable-mermaid t)
          (sql :variables sql-capitalize-keywords t)
          (python :variables python-backend 'anaconda python-formatter 'yapf)
          react typescript  ; the javascript suite covers their files too
          auto-completion syntax-checking spell-checking treemacs lsp dap
          (node :variables node-add-modules-path t))
 ;; Dirvish is tested too; its layer installs it only in place of Ranger.
 :init (add-to-list 'dotspacemacs-additional-packages 'dirvish))
