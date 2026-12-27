;;; config.el --- prettier Layer functions file for Spacemacs  -*- lexical-binding: t; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Seong Yong-ju <sei40kr@gmail.com>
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


(defun spacemacs//prettier-or-biome (call-prettier input output errors)
  "Format INPUT with the project's own Biome if it has a Biome configuration.
Otherwise, or if `prettier-use-project-biome' is nil, use CALL-PRETTIER.
Write the result to OUTPUT and messages to ERRORS, and return the exit code."
  (let* ((file (buffer-file-name (buffer-base-buffer)))
         (local (and prettier-use-project-biome file (not (file-remote-p file))))
         (project (and local (locate-dominating-file file ".git")))
         (root (and local
                    (locate-dominating-file
                     file (lambda (dir)
                            (and (file-directory-p dir)
                                 (directory-files
                                  dir nil "\\`\\.?biome\\.jsonc?\\'" t)))))))
    (if (not (and root (or (not project) (file-in-directory-p root project))))
        (funcall call-prettier input output errors)
      (let* ((find (lambda (dir)
                     (locate-file "node_modules/.bin/biome"
                                  (list (expand-file-name dir)) exec-suffixes
                                  #'file-executable-p)))
             (dir (locate-dominating-file root find))
             (biome (and dir (funcall find dir)))
             ;; Biome rejects a configuration below the directory it runs in.
             (default-directory (expand-file-name root)))
        (unless (and biome (file-in-directory-p biome (or project root)))
          (user-error "This project uses Biome, but it is not installed there"))
        (call-process biome input (list (list :file output) errors) nil
                      "format" (concat "--stdin-file-path="
                                       (expand-file-name file)))))))
