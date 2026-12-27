;;; pdf-loading-utest.el --- The PDF layer in a started Spacemacs -*- lexical-binding: t; -*-

;; CI: full configuration

;; The server of pdf-tools is neither built nor started.

(require 'cl-lib)
(require 'ert)

(defvar pdf-view-use-scaling)
(defvar pdf-view-display-size)
(defvar pdf-links-read-link-convert-commands)
(defvar lv-wnd)

;; Before anything loads pdf-tools, as `dotspacemacs-configuration-layers' does.
(defconst pdf-loading-test--loaded-at-start
  (or (featurep 'pdf-tools) (featurep 'pdf-view)))
(setq pdf-view-use-scaling nil)

(ert-deftest pdf-files-open-with-pdf-tools-loaded-on-demand ()
  (should-not pdf-loading-test--loaded-at-start)
  (require 'pdf-loader)
  (let (opened)
    (cl-letf (((symbol-function 'pdf-tools-install)
               (lambda (&rest _) (push buffer-file-name opened))))
      (dolist (name '("/tmp/paper.pdf" "/tmp/PAPER.PDF" "/tmp/paper.pdf.txt"
                      "/tmp/download"))
        (with-temp-buffer
          ;; The loader removes itself on first use.
          (let ((auto-mode-alist auto-mode-alist)
                (magic-mode-alist magic-mode-alist))
            ;; A PDF without the extension is recognized by its content.
            (when (equal name "/tmp/download")
              (insert "%PDF-1.7\n"))
            (setq buffer-file-name name)
            (set-auto-mode))
          (set-buffer-modified-p nil))))
    (should (equal (nreverse opened)
                   '("/tmp/paper.pdf" "/tmp/PAPER.PDF" "/tmp/download")))))

(ert-deftest pdf-view-settings-after-loading ()
  (require 'pdf-tools)
  (require 'pdf-view-restore)
  ;; The layer variable wins over the default of the package.
  (should-not pdf-view-use-scaling)
  (should (memq 'pdf-view-restore-mode (default-value 'pdf-view-mode-hook)))
  (should (advice-member-p 'spacemacs//pdf-restore-get-page
                           'pdf-view-restore-get-page))
  ;; The last page is saved when Emacs quits before the idle timer runs.
  (should (memq 'spacemacs//pdf-restore-flush-all kill-emacs-hook))
  ;; A rebuilt PDF is checked for pages which no longer exist.
  (with-temp-buffer
    (cl-letf (((symbol-function 'pdf-view-restore-mode) #'ignore))
      (run-hooks 'pdf-view-mode-hook))
    (should (memq 'spacemacs//pdf-clamp-pages-after-revert after-revert-hook)))
  ;; pdf-links calls this without loading its library.
  (should (fboundp 'pdf-roll-page-overlay)))

(ert-deftest pdf-view-keys-turn-pages ()
  (require 'pdf-tools)
  (require 'pdf-view)
  (cl-flet ((commands (keys)
              (mapcar (lambda (key) (key-binding (kbd key))) keys)))
    (save-window-excursion
      (with-temp-buffer
        (switch-to-buffer (current-buffer))
        ;; `pdf-view-mode' itself needs the server.
        (setq major-mode 'pdf-view-mode)
        (use-local-map pdf-view-mode-map)
        (should (eq (evil-initial-state-for-buffer) 'evilified))
        (evil-evilified-state)
        (should (equal (commands '("J" "K" "g g" "G" "j" "k"))
                       '(pdf-view-next-page
                         pdf-view-previous-page
                         pdf-view-first-page
                         pdf-view-last-page
                         pdf-view-next-line-or-next-page
                         pdf-view-previous-line-or-previous-page)))
        (evil-visual-state)
        (should (equal (commands '("y")) '(pdf-view-kill-ring-save)))
        (evil-exit-visual-state))))
  ;; The transient state is behind the major mode leader key.
  (should (eq (lookup-key spacemacs-pdf-view-mode-map ".")
              'spacemacs/pdf-tools-transient-state/body))
  (let (calls)
    (cl-letf (((symbol-function 'pdf-view-next-page)
               (lambda (&rest _) (interactive) (push 'next calls)))
              ((symbol-function 'pdf-view-previous-page)
               (lambda (&rest _) (interactive) (push 'previous calls))))
      (save-window-excursion
        (spacemacs/pdf-tools-transient-state/body)
        (dolist (key '("J" "K" "q"))
          (call-interactively (key-binding key)))))
    (should (equal (reverse calls) '(next previous)))))

(ert-deftest pdf-link-labels-get-a-font-on-macos ()
  (cl-letf (((symbol-function 'spacemacs/system-is-mac) #'ignore))
    ;; pdf-tools configures the layer.
    (require 'pdf-tools)
    (require 'pdf-links))
  (let ((original (default-value 'pdf-links-read-link-convert-commands)))
    (unwind-protect
        (progn
          (should-not (member "-font" original))
          ;; The code after loading runs again with each load.
          (cl-letf (((symbol-function 'spacemacs/system-is-mac) #'always))
            (load "pdf-links" nil t)
            (should (equal pdf-links-read-link-convert-commands
                           `("-font" "/System/Library/Fonts/Menlo.ttc"
                             ,@original)))
            ;; A font which the user chose stays.
            (setq pdf-links-read-link-convert-commands '("-font" "Mine"))
            (load "pdf-links" nil t)
            (should (equal pdf-links-read-link-convert-commands
                           '("-font" "Mine")))))
      (setq pdf-links-read-link-convert-commands original))))

(ert-deftest pdf-pages-are-not-redrawn-during-a-transient-state ()
  (require 'pdf-tools)
  (require 'pdf-view)
  (let ((pdf-view-display-size 'fit-page)
        (redraws 0))
    ;; The first thing which the redisplay function of pdf-tools asks.
    (cl-letf (((symbol-function 'pdf-view-active-region-p)
               (lambda () (cl-incf redraws) t)))
      (let ((lv-wnd (selected-window)))
        (pdf-view-maybe-redisplay-resized-windows)
        (should (= redraws 0)))
      (let ((lv-wnd nil))
        (pdf-view-maybe-redisplay-resized-windows)
        (should (= redraws 1))))))

(ert-deftest pdf-transient-state-help-can-be-hidden ()
  (save-window-excursion
    ;; The help is formatted when the state is first used.
    (spacemacs/pdf-tools-transient-state/body)
    (should which-key-inhibit)
    (call-interactively (key-binding "q"))
    (should-not which-key-inhibit))
  (unwind-protect
      (progn
        (should (string-search "slice from bounding box"
                               (spacemacs//pdf-tools-ts-hint)))
        (spacemacs//pdf-tools-ts-toggle-hint)
        (should (equal (substring-no-properties (spacemacs//pdf-tools-ts-hint))
                       " [?] help")))
    (spacemacs//pdf-tools-ts-toggle-hint)))
