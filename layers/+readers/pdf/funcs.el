;;; funcs.el --- PDF Layer functions File for Spacemacs  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: André Peric Tavares <andre.peric.tavares@gmail.com>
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


(defun spacemacs//pdf-tools-setup-transient-state ()
  "Setup pdf-tools transient state with toggleable help hint.

Beware: due to transient state's implementation details this
function must be called in the :init section of `use-package' or
full hint text will not show up!"
  (defvar spacemacs--pdf-tools-ts-full-hint-toggle t
    "Toggle the state of the pdf-tools transient state documentation.")

  (defvar spacemacs--pdf-tools-ts-full-hint nil
    "Display full pdf transient state documentation.")

  (defvar spacemacs--pdf-tools-ts-minified-hint nil
    "Display minified pdf transient state documentation.")

  (defun spacemacs//pdf-tools-ts-toggle-hint ()
    "Toggle the full hint docstring for the pdf-tools transient state."
    (interactive)
    (setq spacemacs--pdf-tools-ts-full-hint-toggle
          (not spacemacs--pdf-tools-ts-full-hint-toggle)))

  (defun spacemacs//pdf-tools-ts-hint ()
    "Return a condensed/full hint for the pdf-tools transient state"
    (concat
     " "
     (if spacemacs--pdf-tools-ts-full-hint-toggle
         spacemacs--pdf-tools-ts-full-hint
       (concat "[" (propertize "?" 'face 'hydra-face-red) "] help"))))

  (spacemacs|transient-state-format-hint pdf-tools
    spacemacs--pdf-tools-ts-full-hint
    (format "\n[_?_] toggle help
 Navigation^^^^                Scale/Fit^^                    Annotations^^       Actions^^           Other^^
 ----------^^^^--------------- ---------^^------------------  -----------^^------ -------^^---------- -----^^---
 [_j_/_k_] scroll down/up      [_W_] fit to width             [_aa_] attach       [_s_] search         [_q_] quit
 [_h_/_l_] scroll left/right   [_H_] fit to height            [_aD_] delete       [_O_] outline
 [_d_/_u_] pg down/up          [_P_] fit to page              [_ah_] highlight    [_p_] print
 [_J_/_K_] next/prev pg        [_m_] slice using mouse        [_al_] list         [_o_] open link
 [_0_/_$_] full scroll l/r     [_b_] slice from bounding box  [_am_] markup       [_r_] revert
 [_[_/_]_] history back/for    [_R_] reset slice              [_ao_] strikeout    [_n_] night mode
 ^^^^                          [_zr_] reset zoom              [_as_] squiggly
 ^^^^                          ^^                             [_at_] text
 ^^^^                          ^^                             [_au_] underline"))

  (spacemacs|define-transient-state pdf-tools
    :title "PDF-tools Transient State"
    :hint-is-doc t
    :dynamic-hint (spacemacs//pdf-tools-ts-hint)
    :on-enter (setq which-key-inhibit t)
    :on-exit (setq which-key-inhibit nil)
    :evil-leader-for-mode (pdf-view-mode . ".")
    :bindings
    ("?" spacemacs//pdf-tools-ts-toggle-hint)
    ;; Navigation
    ("j"  pdf-view-next-line-or-next-page)
    ("k"  pdf-view-previous-line-or-previous-page)
    ("l"  image-forward-hscroll)
    ("h"  image-backward-hscroll)
    ("J"  pdf-view-next-page)
    ("K"  pdf-view-previous-page)
    ("u"  pdf-view-scroll-down-or-previous-page)
    ("d"  pdf-view-scroll-up-or-next-page)
    ("0"  image-bol)
    ("$"  image-eol)
    ("["  pdf-history-backward)
    ("]"  pdf-history-forward)
    ;; Scale/Fit
    ("W"  pdf-view-fit-width-to-window)
    ("H"  pdf-view-fit-height-to-window)
    ("P"  pdf-view-fit-page-to-window)
    ("m"  pdf-view-set-slice-using-mouse)
    ("b"  pdf-view-set-slice-from-bounding-box)
    ("R"  pdf-view-reset-slice)
    ("zr" pdf-view-scale-reset)
    ;; Annotations
    ("aa" pdf-annot-attachment-dired :exit t)
    ("aD" pdf-annot-delete)
    ("ah" pdf-annot-add-highlight-markup-annotation)
    ("al" pdf-annot-list-annotations :exit t)
    ("am" pdf-annot-add-markup-annotation)
    ("ao" pdf-annot-add-strikeout-markup-annotation)
    ("as" pdf-annot-add-squiggly-markup-annotation)
    ("at" pdf-annot-add-text-annotation)
    ("au" pdf-annot-add-underline-markup-annotation)
    ;; Actions
    ("s" pdf-occur :exit t)
    ("O" pdf-outline :exit t)
    ("p" pdf-misc-print-document :exit t)
    ("o" pdf-links-action-perform :exit t)
    ("r" pdf-view-revert-buffer)
    ("n" pdf-view-midnight-minor-mode)
    ;; Other
    ("q" nil :exit t)))

(defvar-local spacemacs--pdf-restore-position nil
  "Pending (FILE . PAGE) for the last window that changed pages.")

(defvar-local spacemacs--pdf-restore-timer nil
  "One-shot idle timer for saving the current PDF position.")

(defun spacemacs//pdf-clamp-pages-after-revert ()
  "Keep each window on a valid page before pdf-tools redisplays a rebuilt PDF."
  ;; Update only stale entries.  image-mode-window-put would also overwrite
  ;; the default entry, even if its page was still valid.
  (let ((positions (mapcar (lambda (props) (assq 'page (cdr props)))
                           image-mode-winprops-alist))
        (default (assq 'page (cdr (assq t image-mode-winprops-alist))))
        (last 'unknown))
    (dolist (position (cons spacemacs--pdf-restore-position positions))
      ;; Avoid contacting epdfinfo when every window is on the first page.
      (when (and (integerp (cdr position)) (> (cdr position) 1))
        ;; An encrypted document may still need to be unlocked by pdf-tools.
        (when (eq last 'unknown)
          (setq last (ignore-errors (pdf-cache-number-of-pages))))
        (when (and (integerp last) (> last 0) (> (cdr position) last))
          (setcdr position last)
          ;; The idle timer may already have written the previous page.
          (when (and (eq position default) (bound-and-true-p pdf-view-restore-mode)
                     (not spacemacs--pdf-restore-position))
            (spacemacs//pdf-restore-record last)))))))

(defun spacemacs//pdf-restore-get-page (get-page)
  "Use the pending page or a valid page from GET-PAGE for file-backed PDFs."
  (if (and pdf-view-restore-mode (derived-mode-p 'pdf-view-mode))
      (when buffer-file-name
        (let ((page (if (equal buffer-file-name (car spacemacs--pdf-restore-position))
                        (cdr spacemacs--pdf-restore-position)
                      (funcall get-page))))
          (and (integerp page) (<= 1 page (pdf-cache-number-of-pages)) page)))
    (funcall get-page)))

(defun spacemacs//pdf-restore-flush (&optional buffer)
  "Save the pending position in BUFFER, defaulting to the current buffer."
  (setq buffer (or buffer (current-buffer)))
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when spacemacs--pdf-restore-timer
        (cancel-timer spacemacs--pdf-restore-timer)
        (let ((position spacemacs--pdf-restore-position))
          (setq spacemacs--pdf-restore-timer nil
                spacemacs--pdf-restore-position nil)
          (when (equal (car position) buffer-file-name)
            (with-demoted-errors "Could not save PDF position (%S)"
              (pdf-view-restore-set-page (cdr position)))))))))

(defun spacemacs//pdf-restore-record (&optional page)
  "Remember PAGE, defaulting to the page of the window that just changed."
  (when buffer-file-name
    (setq spacemacs--pdf-restore-position
          (cons buffer-file-name (or page (pdf-view-current-page))))
    (unless spacemacs--pdf-restore-timer
      (setq spacemacs--pdf-restore-timer
            (run-with-idle-timer 1 nil #'spacemacs//pdf-restore-flush
                                 (current-buffer))))))

(defun spacemacs//pdf-restore-setup ()
  "Replace the package's synchronous page writes and flush on teardown."
  ;; The package also leaves its buffer-local hook installed on disable.
  (remove-hook 'pdf-view-after-change-page-hook #'pdf-view-restore-save t)
  (if pdf-view-restore-mode
      (add-hook 'pdf-view-after-change-page-hook
                #'spacemacs//pdf-restore-record nil t)
    (remove-hook 'pdf-view-after-change-page-hook #'spacemacs//pdf-restore-record t)
    (spacemacs//pdf-restore-flush))
  (dolist (hook '(kill-buffer-hook change-major-mode-hook
                  after-set-visited-file-name-hook))
    (if pdf-view-restore-mode
        (add-hook hook #'spacemacs//pdf-restore-flush nil t)
      (remove-hook hook #'spacemacs//pdf-restore-flush t))))

(defun spacemacs//pdf-restore-flush-all ()
  "Persist pending PDF positions during normal Emacs shutdown."
  (dolist (buffer (buffer-list))
    (when (buffer-local-value 'spacemacs--pdf-restore-position buffer)
      (spacemacs//pdf-restore-flush buffer))))
