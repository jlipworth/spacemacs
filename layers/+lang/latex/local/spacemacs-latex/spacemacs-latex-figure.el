;;; spacemacs-latex-figure.el --- Insert local graphics in LaTeX  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2026 Sylvain Benner & Contributors
;;
;; URL: https://github.com/syl20bnr/spacemacs
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software: you can redistribute it and/or modify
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
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Reference existing project graphics or import an image on demand.
;; Clipboard handling is scoped to one command, and drops are opt-in.

;;; Code:

(require 'latex)

(declare-function spacemacs//latex-master-file "spacemacs-latex-project")
(declare-function LaTeX-parse-graphicspath "graphicx")
(declare-function yank-media-handler "yank-media")
(declare-function yank-media "yank-media")
(declare-function dnd-get-local-file-name "dnd")
(defvar dnd-protocol-alist)

(defconst spacemacs--latex-image-extension
  (rx "." (or "png" "jpg" "jpeg" "pdf" "eps") string-end))

(defun spacemacs//latex-clipboard-image ()
  "Return a suggested file name and raw clipboard bytes as a pair."
  (unless (and (display-graphic-p) (fboundp 'yank-media-handler))
    (user-error "Clipboard images need graphical Emacs 29+.  Omit the prefix to select a file"))
  ;; Limit handlers to this invocation, leaving normal yanks alone.
  (let (image)
    (with-temp-buffer
      (yank-media-handler
       '(image/png image/jpeg)
       (lambda (type data)
         (let ((png (eq type 'image/png)))
           (unless (and (stringp data)
                        (eq (image-type-from-data data) (if png 'png 'jpeg)))
             (user-error "Invalid clipboard image"))
           (setq image (cons (if png "figure.png" "figure.jpg") data)))))
      (yank-media))
    (or image (user-error "No PNG or JPEG on the clipboard"))))

(defun spacemacs//latex-figure-directory (master)
  "Prefer an existing project-local graphics directory of MASTER."
  (let ((root (file-name-directory master)))
    (or (and (fboundp 'LaTeX-parse-graphicspath)
             (with-current-buffer (or (get-file-buffer master) (current-buffer))
               (catch 'found
                 (dolist (path (LaTeX-parse-graphicspath))
                   (unless (file-name-absolute-p path)
                     (let ((dir (expand-file-name path root)))
                       (when (and (file-in-directory-p dir root)
                                  (file-directory-p dir))
                         (throw 'found (file-name-as-directory dir)))))))))
        root)))

(defun spacemacs//latex-figure-save (destination file data)
  "Publish FILE or clipboard DATA at DESTINATION without overwriting."
  (let ((tmp (make-temp-file
              (expand-file-name ".latex-figure-" (file-name-directory destination)))))
    (unwind-protect
        (progn
          (if data
              (with-temp-buffer
                (let ((coding-system-for-write 'no-conversion))
                  (write-region data nil tmp nil 'silent)))
            (copy-file file tmp t))
          (rename-file tmp destination))
      (when (file-exists-p tmp) (delete-file tmp)))))

(defun spacemacs//latex-figure-inline-p ()
  "Return non-nil in a float or minipage, including nested environments."
  (save-excursion
    (let ((case-fold-search nil))
      (catch 'inline
        (while (LaTeX-backward-up-environment)
          (when (looking-at-p
                 (rx "\\begin" (* space) "{"
                     (or "minipage" (seq (opt (or "sub" "wrap" "sideways"))
                                         (or "figure" "table") (opt "*"))) "}"))
            (throw 'inline t)))))))

(defun spacemacs//latex-figure-insert (path)
  "Prompt for options and insert a figure referencing relative PATH."
  (let* ((inline (spacemacs//latex-figure-inline-p))
         (width (TeX-read-string "Width (empty for natural size): " "\\linewidth"))
         (caption (unless inline (TeX-read-string "Caption (optional): ")))
         (label (when (and caption (not (equal caption "")))
                  (TeX-read-string "Label (optional): "
                                   (concat "fig:" (replace-regexp-in-string
                                                   "[^[:alnum:]_-]+" "-"
                                                   (file-name-base path))))))
         (graphics (concat "\\includegraphics"
                           (unless (equal width "") (format "[width=%s]" width))
                           "{" path "}"))
         (mark-active nil))
    (if inline
        (insert graphics)
      ;; AUCTeX 14 calls `texmathp' before checking whether there is
      ;; an input method to turn off.  Avoid this scan when none is active.
      (let ((TeX-math-toggle-off-input-method
             (and current-input-method TeX-math-toggle-off-input-method)))
        (LaTeX-insert-environment "figure"))
      ;; Reuse AUCTeX's indentation and comment prefix.  Asking it to indent
      ;; each line separately can rescan the entire preceding document.
      (let ((separator (concat "\n" (buffer-substring-no-properties
                                    (line-beginning-position) (point)))))
        (insert "\\centering" separator graphics
                (if (equal caption "") ""
                  (concat separator (LaTeX-compose-caption-macro caption)))
                (if (or (null label) (equal label "")) ""
                  (concat separator "\\label{" label "}")))))))

(defun spacemacs//latex-figure-source (file)
  "Return the absolute name of the readable local image FILE."
  (let ((case-fold-search t))
    (when (or (file-remote-p file)
              (not (string-match-p spacemacs--latex-image-extension file))
              (not (file-regular-p file))
              (not (file-readable-p file)))
      (user-error "Choose a readable local PNG, JPEG, PDF or EPS file")))
  (expand-file-name file))

(defun spacemacs//latex-figure-target (dir name)
  "Read a new file name in DIR to store an image named NAME."
  (let ((dest (read-file-name "Save image as: " dir nil nil name)))
    (when (file-remote-p dest) (user-error "Select a local destination"))
    (setq dest (expand-file-name dest dir))
    (when (or (file-exists-p dest) (file-symlink-p dest))
      (user-error "Image already exists: %s" dest))
    (unless (equal (downcase (or (file-name-extension dest) ""))
                   (downcase (file-name-extension name)))
      (user-error "Keep the image's original extension"))
    dest))

;;;###autoload
(defun spacemacs/latex-insert-figure (&optional source)
  "Insert a figure referencing a local image, or just graphics inside a float.
With a prefix, paste a PNG or JPEG from the clipboard.  When called from
Lisp, SOURCE may instead be a local file name.  Files outside the master
directory and clipboard images are saved under a new project-local name.
The document should load graphicx."
  (interactive "*P")
  (barf-if-buffer-read-only)
  (let* ((master (spacemacs//latex-master-file))
         (root (file-name-directory master)))
    (when (file-remote-p root) (user-error "Figures require a local project"))
    (let* ((dir (unless (stringp source) (spacemacs//latex-figure-directory master)))
           (clip (and source (not (stringp source)) (spacemacs//latex-clipboard-image)))
           (file (unless clip
                   (spacemacs//latex-figure-source
                    (or source (read-file-name "Image: " dir nil t)))))
           (save (or clip (not (file-in-directory-p file root))))
           (dest (if save
                     (spacemacs//latex-figure-target
                      (or dir (spacemacs//latex-figure-directory master))
                      (or (car clip) (file-name-nondirectory file)))
                   file))
           (path (file-relative-name dest root)))
      (when (or (and save (not (file-in-directory-p dest root)))
                (string-match-p (rx (or (seq string-start "../")
                                        (any "\\{}%#~^$&|\"") cntrl)) path))
        (user-error "Choose a TeX-safe name in the project"))
      (atomic-change-group
        (spacemacs//latex-figure-insert path)
        (when save
          (unless (file-in-directory-p dest root)
            (user-error "Destination moved outside the project"))
          (spacemacs//latex-figure-save dest file (cdr clip)))))))

(defun spacemacs//latex-drop-figure (uri _action)
  "Insert a figure for the dropped local image URI without moving it."
  (spacemacs/latex-insert-figure (or (dnd-get-local-file-name uri)
                                    (user-error "Expected a local image")))
  'copy)

;;;###autoload
(define-minor-mode spacemacs/latex-figure-drop-mode
  "Offer figure insertion for local image drops in this LaTeX buffer."
  :lighter nil
  (require 'dnd)
  (let ((entry (cons (concat (rx string-start "file:///" (* nonl))
                             spacemacs--latex-image-extension)
                     #'spacemacs//latex-drop-figure)))
    (if spacemacs/latex-figure-drop-mode
        (unless (member entry dnd-protocol-alist)
          (setq-local dnd-protocol-alist (cons entry dnd-protocol-alist)))
      (when (member entry dnd-protocol-alist)
        (setq-local dnd-protocol-alist (remove entry dnd-protocol-alist))
        (when (equal dnd-protocol-alist (default-value 'dnd-protocol-alist))
          (kill-local-variable 'dnd-protocol-alist))))))

(provide 'spacemacs-latex-figure)
;;; spacemacs-latex-figure.el ends here
