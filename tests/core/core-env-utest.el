;;; core-env-utest.el --- Environment file unit tests -*- lexical-binding: t -*-
;;
;; This file is not part of GNU Emacs.

(require 'ert)
(require 'core-env)

(defun test-env--filter (ignored lines)
  "Return the LINES left after removing the variables matching IGNORED."
  (let ((spacemacs-ignored-environment-variables ignored))
    (with-temp-buffer
      (insert "# WSLENV DISPLAY\n")
      (let ((beg (point)))
        (insert (mapconcat (lambda (line) (concat line "\n")) lines))
        (spacemacs//remove-ignored-environment-variables beg)
        (should (string-prefix-p "# WSLENV DISPLAY\n" (buffer-string)))
        (split-string (buffer-substring beg (point-max)) "\n" t)))))

(ert-deftest test-env--ignored-variables-match-names ()
  "Ignored variables are matched by name, not by value."
  (should (equal (test-env--filter '("^WSLENV$" "DISPLAY")
                                   '("WSLENV=" "WSLENV_KEEP=1" "DISPLAY=:0"
                                     "WAYLAND_DISPLAY=w" "NOTE=no DISPLAY"
                                     "URL=a?DISPLAY=1"))
                 '("WSLENV_KEEP=1" "NOTE=no DISPLAY" "URL=a?DISPLAY=1"))))

(ert-deftest test-env--ignores-agent-session-variables ()
  "Variables that describe a coding agent's session are ignored by default."
  (should (equal (test-env--filter
                  spacemacs-ignored-environment-variables
                  '("CLAUDECODE=1" "CLAUDE_CODE_ENTRYPOINT=cli"
                    "CLAUDE_CODE_SESSION_ID=x" "CLAUDE_CODE_MESSAGING_TOKEN=x"
                    "CLAUDE_CODE_USE_BEDROCK=1"
                    "ELECTRON_RUN_AS_NODE=1" "SSH_AUTH_SOCK=/s" "PATH=/bin"))
                 '("CLAUDE_CODE_USE_BEDROCK=1" "PATH=/bin"))))
