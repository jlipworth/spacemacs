;;; layers-ftest.el --- Spacemacs Python Layer Test File  -*- lexical-binding: nil; -*-
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Lin Sun <sunlin7 AT hotmail.com>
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

(require 'ert-x)

(ert-deftest python-shell-ipython-first-cell-and-completion ()
  "Exercise a real shell when SPACEMACS_TEST_IPYTHON_VENV names a test venv."
  (skip-unless (getenv "SPACEMACS_TEST_IPYTHON_VENV"))
  (require 'python)
  (ert-with-temp-directory root
    (save-window-excursion
      (let ((source (generate-new-buffer "example.py"))
            (process-environment (copy-sequence process-environment))
            shell)
        (unwind-protect
            (progn
              (setenv "IPYTHONDIR" (expand-file-name ".ipython" root))
              (setenv "PYTHONSTARTUP" nil)
              (switch-to-buffer source)
              (setq default-directory root)
              (with-temp-file "pyproject.toml" (insert "[project]\n"))
              (python-mode)
              (setq-local python-shell-virtualenv-root
                          (getenv "SPACEMACS_TEST_IPYTHON_VENV"))
              (insert "%%time\nimport math\n\nprint('résultat', 6 * 7)\n")
              (spacemacs/python-start-or-switch-ipython)
              (setq shell (current-buffer))
              ;; Send before waiting for the startup banner or first prompt.
              (with-current-buffer source
                (spacemacs/python-shell-send-with-output (point-min) (point-max)))
              (let ((proc (get-buffer-process shell)))
                (with-timeout (15 (ert-fail (buffer-string)))
                  (while (and (process-live-p proc)
                              (not (string-match-p "résultat 42" (buffer-string))))
                    (accept-process-output proc 0.1))
                  (should (string-match-p "résultat 42" (buffer-string)))
                  (unless (string-match-p "In \\[[0-9]+\\]: \\'" (buffer-string))
                    (should (python-shell-accept-process-output proc 2)))
                  (should-not (string-match-p "__PYTHON_EL_\\|<ExecutionResult "
                                              (buffer-string)))
                  (goto-char (process-mark proc))
                  (insert "math.sq")
                  (python-shell-completion-complete-or-indent)
                  (should (equal (buffer-substring-no-properties
                                  (process-mark proc) (point-max))
                                 "math.sqrt")))))
          (when (buffer-live-p shell)
            (when-let* ((proc (get-buffer-process shell))) (delete-process proc))
            (kill-buffer shell))
          (kill-buffer source))))))

(defmacro pytest-in-temp-directory (pyname dir pypath &rest body)
  "Bind DIR to the name of a new temporary directory and bind PYPATH to
the path of python interpreter, then evaluate BODY.
The PYNAME is the basename of python interpreter place holder.
Delete the temporary directory after BODY exits normally or
non-locally. It extents the `ert-with-temp-directory' with the PYPATH.
This function will change the `default-directory' to the target directory."
  (declare (indent 3) (debug (symbolp body)))
  `(ert-with-temp-directory ,dir
     (let* ((_bin (if (eq system-type 'windows-nt) "Scripts" "bin"))
            (_vbin (file-name-concat ,dir ".venv" _bin))
            (,pypath (expand-file-name (concat ,pyname (car exec-suffixes))
                                        _vbin)))
       (mkdir _vbin 'recursive)
       (let ((default-directory _vbin)
             (tmpfile (make-temp-file "testing-")))
         (copy-file tmpfile (file-name-nondirectory ,pypath))
         (set-file-modes ,pypath #o755))
       ,@body)))

(ert-deftest python-shell-interpreter-venv-first ()
  "Test the python-shell-interpreter should check .venv first."
  (pytest-in-temp-directory "ipython" dir pypath
    (with-current-buffer (find-file-noselect (expand-file-name "t.py" dir))
      (should (string-match-p "ipython" python-shell-interpreter)))))

(ert-deftest python-shell-interpreter-custom-value ()
  "Test the python-shell-interpreter should follow custom value"
  (pytest-in-temp-directory "python" dir pypath
    ;; for user manual value
    (let ((python-shell-interpreter "xpython"))
      (with-current-buffer (find-file-noselect (expand-file-name "t0.py" dir))
        (should (string-match-p "xpython" python-shell-interpreter))))
    ;; from the .dir-locals
    (let ((enable-local-variables :all))
      (with-temp-file (expand-file-name ".dir-locals.el" dir)
        (insert "((python-mode . ((python-shell-interpreter . \"xpython\"))))"))
      (with-current-buffer (find-file-noselect (expand-file-name "t1.py" dir))
        (should (string-match-p "xpython" python-shell-interpreter))))))

(ert-deftest python-shell-interpreter-breadth-first ()
  "Test python layer should search interpreter in Breadth-First"
  (pytest-in-temp-directory "python" dir pypath
    (let* ((pdir (file-name-concat dir "pdir"))
           (ipy (string-replace "python" "ipython"
                                (file-name-nondirectory pypath)))
           (ipython0 (file-name-concat (file-name-directory pypath) ipy))
           (ipython1 (file-name-concat pdir ipy)))
      ;; Should "ipython" first if both "python" & "ipython" in same dir
      (message "ipython0 %s ipython1 %s" ipython0 ipython1)
      (copy-file pypath ipython0)  ; now the DIR has both "python" and "ipython"
      (with-current-buffer (find-file-noselect (expand-file-name "t0.py" dir))
        (should (string-match-p "ipython" python-shell-interpreter)))
      (delete-file ipython0)
      (mkdir pdir)
      (copy-file pypath ipython1)
      (let ((exec-path (cons pdir exec-path)))
        (with-current-buffer (find-file-noselect (expand-file-name "t1.py" dir))
          ;; The active environment isn't reactivated on each file visit.
          ;; Check the command `run-python' will use, with .venv ahead of pdir.
          (should (equal (python-shell-calculate-command) "python -i"))
          (should (local-variable-p 'python-shell-interpreter)))))))
