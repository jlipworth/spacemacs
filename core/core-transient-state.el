;;; -*- lexical-binding: t -*-
;;; core-transient-state.el --- Spacemacs Core File
;;
;; Copyright (c) 2012-2025 Sylvain Benner & Contributors
;;
;; Author: Justin Burkett <justin@burkett.cc>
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


(defun spacemacs//transient-state-func-name (name)
  "Return the name of the transient state function."
  (intern (format "spacemacs/%S-transient-state" name)))

(defun spacemacs//transient-state-props-var-name (name)
  "Return the name of the variable use to store the transient state properties."
  (intern (format "spacemacs--%S-transient-state-props" name)))

(defun spacemacs//transient-state-body-func-name (name)
  "Return the name of the transient state function."
  (intern (format "spacemacs/%S-transient-state/body" name)))

(defun spacemacs//transient-state-heads-name (name)
  "Return the name of the transient state heads variable which
holds the key bindings."
  (intern (format "spacemacs/%S-transient-state/heads" name)))

(defun spacemacs//transient-state-add-bindings-name (name)
  "Return the name of the transient state add-bindings variable which
may hold the additional key bindings. The variable may be unbound."
  (intern (format "spacemacs-%s-transient-state-add-bindings" name)))

(defun spacemacs//transient-state-remove-bindings-name (name)
  "Return the name of the transient state remove-bindings variable which
may hold the keys to be removed. The variable may be unbound."
  (intern (format "spacemacs-%s-transient-state-remove-bindings" name)))

(defun spacemacs//transient-state-adjust-bindings (bindings to-remove to-add)
  (append
   (cl-remove-if
    (lambda (bnd)
      (and (boundp to-remove)
           (listp (symbol-value to-remove))
           (member (car bnd) (symbol-value to-remove))))
    bindings)
   (when (and (boundp to-add)
              (listp (symbol-value to-add)))
     (symbol-value to-add))))

(defun spacemacs//transient-state-remove-missing-optional-heads (docstring heads optional-heads)
  (with-temp-buffer
    (insert docstring)
    (let ((case-fold-search nil))
      (dolist (h optional-heads)
        (goto-char (point-min))
        (unless (assoc h heads)
          (when (re-search-forward (rx "[_" (literal h) "_]" (* (not (in "[\n")))) nil t)
            ;; _x_ as rendered only takes up a single column.  To preserve
            ;; alignment, replace with two fewer characters than the matched
            ;; string.
            (replace-match (make-string (- (length (match-string 0)) 2) ?\s) t t)))))
    (buffer-string)))

(defvar spacemacs--transient-state-initializers (make-hash-table :test 'eq)
  "Map transient state name to its deferred `defhydra' compiler closure.")

(defvar spacemacs--transient-state-hint-hooks (make-hash-table :test 'eq)
  "Map transient state name to deferred hint-formatting closures.")

(defvar spacemacs--transient-state-initialized (make-hash-table :test 'eq)
  "Map transient state name to initialization status (`initializing' or t).")

(defvar spacemacs--transient-state-stubs (make-hash-table :test 'eq)
  "Map transient state name to an alist of `(SYM . STUB)' pairs installed for it.")

(defun spacemacs//transient-state-head-name (head func)
  "Return the Hydra command symbol for HEAD in transient state FUNC."
  (let* ((cmd (cadr head))
         (tail (cddr head))
         (plist (if (keywordp (car tail)) tail (cdr tail)))
         (exit (or (plist-get plist :exit)
                   (memq (plist-get plist :color) '(blue teal))))
         (str (format "%S/%s" func
                      (cond ((symbolp cmd) cmd)
                            ((and (consp cmd) (eq (car cmd) 'function))
                             (cadr cmd))
                            (t (concat "lambda-" (car head)))))))
    (when (and exit (not (memq cmd '(body nil))))
      (setq str (concat str "-and-exit")))
    (intern str)))

(defun spacemacs//transient-state-fset (sym def)
  "Set the function definition of SYM to DEF, keeping any advice on SYM."
  (funcall (or (get sym 'defalias-fset-function) #'fset) sym def))

(defun spacemacs//transient-state-unadvised (sym)
  "Return the function definition of SYM without any advice."
  (advice--cd*r (symbol-function sym)))

(defun spacemacs//transient-state-ensure-initialized (name)
  "Compile transient state NAME with `defhydra' if not already compiled."
  (unless (gethash name spacemacs--transient-state-initialized)
    (when-let* ((init-fn (gethash name spacemacs--transient-state-initializers)))
      (let ((completed nil)
            (stubs (gethash name spacemacs--transient-state-stubs))
            (body-func (spacemacs//transient-state-body-func-name name)))
        (puthash name 'initializing spacemacs--transient-state-initialized)
        (unwind-protect
            (progn
              (require 'hydra)
              (funcall init-fn)
              (let ((body-stub (cdr (assq body-func stubs))))
                (when (and body-stub (eq (spacemacs//transient-state-unadvised body-func)
                                       body-stub))
                  (error "Transient state %S failed to compile `%S'"
                         name body-func)))
              (dolist (entry (reverse (gethash name spacemacs--transient-state-hint-hooks)))
                (funcall (cdr entry)))
              (setq completed t))
          (if completed
              (progn
                (puthash name t spacemacs--transient-state-initialized)
                (remhash name spacemacs--transient-state-initializers))
            (dolist (pair stubs)
              (spacemacs//transient-state-fset (car pair) (cdr pair)))
            (remhash name spacemacs--transient-state-initialized)))))))

(defun spacemacs//transient-state-install-stubs (name func body-func bindings)
  "Install lazy-loading interactive stubs for transient state NAME."
  (let ((syms (cons body-func
                    (mapcar (lambda (h)
                              (spacemacs//transient-state-head-name h func))
                            bindings)))
        (prev-stubs (gethash name spacemacs--transient-state-stubs))
        (new-stubs nil))
    (dolist (old prev-stubs)
      (unless (memq (car old) syms)
        (when (and (fboundp (car old))
                   (eq (spacemacs//transient-state-unadvised (car old))
                       (cdr old)))
          (fmakunbound (car old)))))
    (dolist (sym syms)
      (let* ((target sym)
             (stub nil))
        (setq stub
              (lambda (&rest args)
                "Lazy-load and invoke transient state command."
                (interactive)
                (spacemacs//transient-state-ensure-initialized name)
                ;; Advice on TARGET is already running around this stub, so
                ;; continue with the unadvised command.
                (let ((command (spacemacs//transient-state-unadvised target)))
                  (when (eq command stub)
                    (error "Transient state %S did not define command %S"
                           name target))
                  (if (called-interactively-p 'any)
                      (call-interactively command)
                    (apply command args)))))
        (spacemacs//transient-state-fset target stub)
        (push (cons target stub) new-stubs)))
    (puthash name (nreverse new-stubs) spacemacs--transient-state-stubs)))

(defun spacemacs//transient-state-register-lazy
    (name func body-func hint-var bindings remove-bindings add-bindings
          hydra-prefix title hint-doc-p dyn-hint foreign-keys)
  "Register lazy `defhydra' compilation and stubs for transient state NAME."
  (let ((adjusted-bindings
         (spacemacs//transient-state-adjust-bindings
          bindings remove-bindings add-bindings)))
    (remhash name spacemacs--transient-state-initialized)
    (puthash name
             (lambda ()
               (eval (append hydra-prefix adjusted-bindings))
               (when (fboundp 'evil-declare-ignore-repeat)
                 (evil-declare-ignore-repeat body-func))
               (when title
                 (let ((guide (concat "[" (propertize "KEY" 'face 'hydra-face-blue)
                                      "] exits state  ["
                                      (if foreign-keys
                                          (propertize "KEY" 'face 'hydra-face-pink)
                                        (propertize "KEY" 'face 'hydra-face-red))
                                      "] will not exit")))
                   (add-face-text-property 0 (length guide) 'italic t guide)
                   (set hint-var
                        (list 'concat
                              (when dotspacemacs-show-transient-state-title
                                (concat
                                 (propertize
                                  title
                                  'face 'spacemacs-transient-state-title-face)
                                 (if hint-doc-p " " "\n")))
                              (symbol-value hint-var)
                              dyn-hint
                              (when dotspacemacs-show-transient-state-color-guide
                                (concat "\n" guide)))))))
             spacemacs--transient-state-initializers)
    (spacemacs//transient-state-install-stubs
     name func body-func adjusted-bindings)
    (when (fboundp 'evil-declare-ignore-repeat)
      (evil-declare-ignore-repeat body-func))))

(defun spacemacs//transient-state-register-hint
    (name var props-var-sym hint optional-heads)
  "Register or immediately apply hint formatting for transient state NAME."
  (let ((format-fn
         (lambda ()
           (let* ((props-var (symbol-value props-var-sym))
                  (prop-hint (cadr (assq 'hint props-var)))
                  (prop-columns (cadr (assq 'columns props-var)))
                  (prop-foreign-keys (cadr (assq 'foreign-keys props-var)))
                  (prop-entry-sexp (cadr (assq 'entry-sexp props-var)))
                  (prop-exit-sexp (cadr (assq 'exit-sexp props-var))))
             (set var (spacemacs//transient-state-make-doc
                       name
                       hint
                       `(nil
                         nil
                         :hint ,prop-hint
                         :columns ,prop-columns
                         :foreign-keys ,prop-foreign-keys
                         :body-pre ,prop-entry-sexp
                         :before-exit ,prop-exit-sexp)
                       optional-heads))))))
    (let* ((hooks (gethash name spacemacs--transient-state-hint-hooks))
           (existing (assq var hooks)))
      (if existing
          (setcdr existing format-fn)
        (puthash name (cons (cons var format-fn) hooks)
                 spacemacs--transient-state-hint-hooks)))
    (when (eq (gethash name spacemacs--transient-state-initialized) t)
      (funcall format-fn))))

(defun spacemacs//transient-state-make-doc
    (transient-state docstring &optional body optional-heads)
  "Use `hydra' internal function to format and apply DOCSTRING."
  (spacemacs//transient-state-ensure-initialized transient-state)
  (let* ((heads (spacemacs//transient-state-heads-name transient-state))
         (docstring (spacemacs//transient-state-remove-missing-optional-heads
                     docstring (symbol-value heads) optional-heads)))
    (setq body (if body body '(nil nil :hint nil :foreign-keys nil)))
    (eval
     (hydra--format nil body docstring (symbol-value heads)))))

(defun spacemacs/transient-state-register-add-bindings (name bindings)
  "Register additional BINDINGS for the transient state NAME.

BINDINGS should be a list of Hydra head definitions. See `defhydra'.

Since a transient state collects its bindings right after
`dotspacemacs/user-config' (and compiles its Hydra lazily on first use),
this function will have no effect if called after that point."
  (declare (indent defun))
  (let ((var-name (spacemacs//transient-state-add-bindings-name name)))
    (or (boundp var-name)
        (set var-name '()))
    (set var-name (append (symbol-value var-name) bindings))))

(defun spacemacs/transient-state-register-remove-bindings (name keys)
  "Register KEYS to be removed from the transient state NAME.

KEYS should be a list of strings.

Since a transient state collects its bindings right after
`dotspacemacs/user-config' (and compiles its Hydra lazily on first use),
this function will have no effect if called after that point."
  (declare (indent defun))
  (let ((var-name (spacemacs//transient-state-remove-bindings-name name)))
    (or (boundp var-name)
        (set var-name '()))
    (set var-name (append (symbol-value var-name) keys))))

(defmacro spacemacs|transient-state-format-hint (name var hint &optional optional-heads)
  "Format HINT and store the result in VAR for transient state NAME.

OPTIONAL-HEADS is a list of keys which may optionally be added to
the transient state for some package.  If they are not added,
mentions of them are removed from HINT."
  (declare (indent 1))
  `(spacemacs//transient-state-register-hint
    ',name ',var ',(spacemacs//transient-state-props-var-name name)
    ,hint ,optional-heads))

(defface spacemacs-transient-state-title-face
  `((t :inherit mode-line))
  "Face for title of transient states.")

(defmacro spacemacs|define-transient-state (name &rest props)
  "Define a transient state called NAME.
NAME is a symbol.
Available PROPS:
`:on-enter SEXP'
    Evaluate SEXP when the transient state is switched on.
`:on-exit SEXP'
    Evaluate SEXP when leaving the transient state.
`:doc STRING or SEXP'
    A docstring supported by `defhydra'.
`:additional-docs cons cells (VARIABLE . STRING)'
    Additional docstrings to format and store in the corresponding VARIABLE.
    This can be used to dynamically change the docstring.
`:title STRING'
    Provide a title in the header of the transient state
`:columns INTEGER'
    Automatically generate :doc with this many number of columns.
`:timeout INTEGER'
    The :timeout key starts a timer for the corresponding amount
    of seconds that disables the transient state. Calling any
    head will refresh the timer.
`:idle INTEGER'
    This key can delay the appearance of the hint.
`:hint BOOLEAN'
    Whether to display hints. Default is nil.
`:hint-is-doc BOOLEAN'
    Whether the hints act as a documentation, the only effect of this value is
    to change where the hints are displayed. If non-nil the hints are displayed
    on the same line as the `:title', otherwise they are displayed below it.
    Default is nil.
`:dynamic-hint SEXP'
    An sexp evaluating to a string for dynamic hinting.
    When provided `:hint' has no effect. Default is nil.
`:foreign-keys SYMBOL'
    What to do when keys not bound in the transient state are entered. This
    can be nil (default), which means to exit the transient state, warn,
    which means to not exit but warn the user that the key is not part
    of the transient state, or run, which means to try to run the key binding
    without exiting.
`:bindings EXPRESSIONS'
    One or several EXPRESSIONS with the form
    (STRING1 SYMBOL1 DOCSTRING
                     :exit SYMBOL)
    where:
    - STRING1 is a key to be bound to the function or key map SYMBOL1.
    - DOCSTRING is a STRING or an SEXP that evaluates to a string
    - :exit SYMBOL or SEXP, if non nil then pressing this key will
      leave the transient state (default is nil).
      Important note: due to inner working of transient-maps in Emacs
      the `:exit' keyword is evaluate *before* the actual execution
      of the bound command.
All properties supported by `spacemacs//create-key-binding-form' can be
used."
  (declare (indent 1))
  (let* ((func (spacemacs//transient-state-func-name name))
         (props-var (spacemacs//transient-state-props-var-name name))
         (body-func (spacemacs//transient-state-body-func-name name))
         (add-bindings (spacemacs//transient-state-add-bindings-name name))
         (remove-bindings (spacemacs//transient-state-remove-bindings-name name))
         (bindings (spacemacs/mplist-get-values props :bindings))
         (doc (or (plist-get props :doc) "\n"))
         (title (plist-get props :title))
         (hint-var (intern (format "%s/hint" func)))
         (columns (plist-get props :columns))
         (timeout (plist-get props :timeout))
         (idle (plist-get props :idle))
         (entry-sexp (plist-get props :on-enter))
         (exit-sexp (plist-get props :on-exit))
         (hint (plist-get props :hint))
         (hint-doc-p (plist-get props :hint-is-doc))
         (dyn-hint (plist-get props :dynamic-hint))
         (additional-docs (spacemacs/mplist-get-values props :additional-docs))
         (foreign-keys (plist-get props :foreign-keys))
         (bindkeys (spacemacs//create-key-binding-form props body-func)))
    `(progn
       (defvar ,props-var nil
         ,(format (concat "Association list containing a copy of some "
                          "properties of the transient state %S. Those "
                          "properties are used in macro "
                          "`spacemacs|transient-state-format-hint'.") name))
       (add-to-list ',props-var '(hint ,hint))
       (add-to-list ',props-var '(columns ,columns))
       (add-to-list ',props-var '(foreign-keys ,foreign-keys))
       (add-to-list ',props-var '(entry-sexp ,entry-sexp))
       (add-to-list ',props-var '(exit-sexp ,exit-sexp))
       (spacemacs/defer-until-after-user-config
        (lambda ()
          (spacemacs//transient-state-register-lazy
           ',name ',func ',body-func ',hint-var
           ',bindings ',remove-bindings ',add-bindings
           '(defhydra ,func
              (nil nil
                   :hint ,hint
                   :columns ,columns
                   :timeout ,timeout
                   :idle ,idle
                   :foreign-keys ,foreign-keys
                   :body-pre ,entry-sexp
                   :before-exit ,exit-sexp)
              ,doc)
           ,title ,hint-doc-p ',dyn-hint ',foreign-keys)
          ,@bindkeys)))))

(provide 'core-transient-state)
