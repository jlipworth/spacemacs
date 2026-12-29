;;; funcs.el --- SQL Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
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


(defun spacemacs//sql-setup-company ()
  "Conditionally setup company based on backend."
  (pcase sql-backend
    ('company-sql (spacemacs|add-company-backends
                    :backends company-capf
                    :modes sql-mode))
    ;; Activate lsp company explicitly to activate
    ;; standard backends as well
    (`lsp (spacemacs|add-company-backends
            :backends company-capf
            :modes sql-mode))))

(defun spacemacs//sql-setup-backend ()
  "Conditionally setup sql backend."
  (when (eq sql-backend 'lsp)
    (lsp-deferred)))

(defun spacemacs//sql-setup-sqls ()
  "Start an own sqls server for each project.
sqls has one configuration, so in a shared server all projects would use the
database of the first."
  (dolist (id '(sqls sqls-tramp))
    (when-let* ((client (gethash id lsp-clients)))
      (aset client (cl-struct-slot-offset 'lsp--client 'multi-root) nil))
    ;; Sessions saved with a shared server would start it again.
    (remhash id (lsp-session-server-id->folders (lsp-session))))
  (advice-add 'lsp-sqls-setup-workspace-configuration
              :around #'spacemacs//sql-sqls-configure-in-project))

(defun spacemacs//sql-sqls-configure-in-project (function)
  "Call FUNCTION so that it finds the configuration of the current server.
lsp-mode calls it when the server is ready, in whatever buffer is current then,
and it would find the configuration of another project."
  (if (not lsp--cur-workspace)
      (funcall function)
    ;; The first file of the server is the last one.  Org has virtual buffers.
    (let* ((buffer (car (last (lsp--workspace-buffers lsp--cur-workspace))))
           (file (if (bufferp buffer)
                     (buffer-file-name buffer)
                   (plist-get buffer :buffer-file-name)))
           (buffer (if (bufferp buffer) buffer (plist-get buffer :buffer))))
      (with-temp-buffer
        ;; The settings can be local to the buffer.
        (with-current-buffer (if (buffer-live-p buffer) buffer (current-buffer))
          (let ((default-directory
                 (if (and file (equal lsp-sqls-workspace-config-path "workspace"))
                     (file-name-directory file)
                   (file-name-as-directory (lsp--workspace-root lsp--cur-workspace))))
                ;; Look in `default-directory', also for "root".
                (lsp-sqls-workspace-config-path
                 (and lsp-sqls-workspace-config-path "workspace")))
            (funcall function)))))))

(defun spacemacs//sql-indent-setup-syntax-cache ()
  "Cache the syntax state more densely than by default.
To indent a line, sql-indent asks for the syntax state of every earlier
statement, from the last one to the first.  Each of these requests parses up to
`syntax-ppss-max-span' characters."
  (setq-local syntax-ppss-max-span 2000))

(defun spacemacs//sql-product-completion-table ()
  "Return an alist of (PRODUCT-PRETTY-NAME . PRODUCT-SYMBOL)."
  (mapcar
   (lambda (product)
     (cons (plist-get (cdr product) :name)
           (car product)))
   sql-product-alist))

(defun spacemacs//sql-read-product (pred)
  "Read an SQL product, with completion limited by predicate PRED."
  (let* ((alist (spacemacs//sql-product-completion-table))
         (input (completing-read
                 "SQL Product: "
                 alist pred 'require-match
                 nil 'sql-product-history)))
    (cdr (assoc input alist))))

(defun spacemacs/sql-highlight (product)
  "Set SQL dialect-specific highlighting."
  (interactive (list (spacemacs//sql-read-product nil)))
  (sql-set-product product))

(defun spacemacs/sql-start (product)
  "Set SQL dialect-specific highlighting and start inferior SQLi process."
  (interactive
   (list (spacemacs//sql-read-product
          (lambda (product) (sql-get-product-feature (cdr product) :sqli-program)))))
  (sql-set-product product)
  (sql-product-interactive))

(defun spacemacs/sql-send-string-and-focus ()
  "Send a string to SQLi and switch to SQLi in `insert state'."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region t))
    (call-interactively 'sql-send-string)
    (evil-insert-state)))

(defun spacemacs/sql-send-buffer-and-focus ()
  "Send the buffer to SQLi and switch to SQLi in `insert state'."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region t))
    (sql-send-buffer)
    (evil-insert-state)))

(defun spacemacs/sql-send-paragraph-and-focus ()
  "Send the paragraph to SQLi and switch to SQLi in `insert state'."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region t))
    (sql-send-paragraph)
    (evil-insert-state)))

(defun spacemacs/sql-send-region-and-focus (start end)
  "Send region to SQLi and switch to SQLi in `insert state'."
  (interactive "r")
  (let ((sql-pop-to-buffer-after-send-region t))
    (sql-send-region start end)
    (evil-insert-state)))

(defun spacemacs/sql-send-line-and-next-and-focus ()
  "Send the current line to SQLi and switch to SQLi in `insert state'."
  (interactive)
  ;; Switch only afterwards: `sql-send-line-and-next' moves point in whatever
  ;; buffer is current once the line is sent.
  (spacemacs/sql-send-line-and-next)
  (pop-to-buffer sql-buffer)
  (evil-insert-state))

(defun spacemacs/sql-send-string ()
  "Send a string to SQLi and stays in the same region."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region nil))
    (call-interactively 'sql-send-string)))

(defun spacemacs/sql-send-buffer ()
  "Send the buffer to SQLi and stays in the same region."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region nil))
    (sql-send-buffer)))

(defun spacemacs/sql-send-paragraph ()
  "Send the paragraph to SQLi and stays in the same region."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region nil))
    (sql-send-paragraph)))

(defun spacemacs/sql-send-region (start end)
  "Send region to SQLi and stays in the same region."
  (interactive "r")
  (let ((sql-pop-to-buffer-after-send-region nil))
    (sql-send-region start end)))

(defun spacemacs/sql-send-line-and-next ()
  "Send the current line to SQLi and stays in the same region."
  (interactive)
  (let ((sql-pop-to-buffer-after-send-region nil))
    (sql-send-line-and-next)))
