;;; l2-mode.el --- Major mode for the L2 language  -*- lexical-binding: t; -*-

;; Version: 0.1.0
;; Package-Requires: ((emacs "26.1"))
;; Keywords: languages
;; URL: https://github.com/IgorCielniak/l2

;;; Commentary:

;; A major mode for L2 (.sl files): highlighting (definitions and their
;; names, macro parameters, quotations and splices, effect comments,
;; strings, characters, numbers, imports, externs, structs, directives,
;; `with' locals, the `;' comments of :asm bodies), indentation as
;; `l2 fmt' writes it, imenu, formatting with `l2 fmt' and checking with
;; `l2 check'.
;;
;; Install:
;;
;;   (add-to-list 'load-path "/path/to/l2/editors/emacs")
;;   (require 'l2-mode)
;;
;; The language server (`l2 lsp') with eglot: M-x eglot in an L2 buffer
;; (l2-mode registers itself in `eglot-server-programs').  With lsp-mode:
;;
;;   (with-eval-after-load 'lsp-mode
;;     (add-to-list 'lsp-language-id-configuration '(l2-mode . "l2"))
;;     (lsp-register-client
;;      (make-lsp-client :new-connection (lsp-stdio-connection '("l2" "lsp"))
;;                       :activation-fn (lsp-activate-on "l2")
;;                       :server-id 'l2-lsp)))

;;; Code:

(require 'rx)

(defgroup l2 nil
  "Support for the L2 language."
  :group 'languages
  :prefix "l2-")

(defcustom l2-indent-offset 4
  "Columns per block level (`l2 fmt' uses 4)."
  :type 'integer
  :safe #'integerp)

(defcustom l2-command "l2"
  "The l2 command, for `l2-format-buffer' and `l2-check'."
  :type 'string)

;;;; Syntax

(defvar l2-mode-syntax-table
  (let ((table (make-syntax-table)))
    ;; Words take most punctuation: 2dup, r@, -rot, compile-only, cmp.cb, :asm.
    (dolist (c (string-to-list "!$%&*+-./:<=>?@^_|~"))
      (modify-syntax-entry c "_" table))
    (modify-syntax-entry ?# "<" table)
    (modify-syntax-entry ?\n ">" table)
    (modify-syntax-entry ?\" "\"" table)
    (modify-syntax-entry ?\\ "\\" table)
    (modify-syntax-entry ?' "." table)
    (modify-syntax-entry ?\` "." table)
    (modify-syntax-entry ?\; "." table)
    (modify-syntax-entry ?, "." table)
    (modify-syntax-entry ?\( "()" table)
    (modify-syntax-entry ?\) ")(" table)
    (modify-syntax-entry ?\[ "(]" table)
    (modify-syntax-entry ?\] ")[" table)
    (modify-syntax-entry ?\{ "(}" table)
    (modify-syntax-entry ?\} "){" table)
    table)
  "Syntax table for `l2-mode'.")

(defconst l2--asm-head-re (rx (or line-start (any " \t")) ":asm" (any " \t"))
  "An :asm token.")

(defconst l2--asm-end-re (rx line-start (* (not (any ";\n"))) "}")
  "The line that ends an :asm body: a } before any ; comment.")

(defun l2--asm-body-opens-p (start)
  "Whether the :asm token at START opens a body that goes on to the next lines."
  (let* ((rest (buffer-substring-no-properties start (line-end-position)))
         (brace (string-match "{" rest)))
    (and brace (not (string-match-p "}" rest (1+ brace))))))

(defun l2--asm-head-before (pos)
  "The start of the :asm line whose body POS is in, or nil."
  (save-excursion
    (goto-char pos)
    (end-of-line)
    (let ((case-fold-search nil))
      (when (and (re-search-backward l2--asm-head-re nil t)
                 (l2--asm-body-opens-p (match-beginning 0)))
        (let ((head (line-beginning-position)))
          (forward-line 1)
          (when (or (not (re-search-forward l2--asm-end-re nil t))
                    (>= (line-end-position) pos))
            head))))))

(defun l2--propertize-asm (start end)
  "Mark the ; comments of :asm bodies between START and END."
  (goto-char (or (l2--asm-head-before start) start))
  (let ((case-fold-search nil))
    (while (and (< (point) end)
                (re-search-forward l2--asm-head-re end t))
      (let ((opens (l2--asm-body-opens-p (match-beginning 0))))
        (forward-line 1)
        (when opens
          (let ((done nil))
            (while (and (not done) (< (point) end) (not (eobp)))
              (let ((eol (line-end-position)))
                (if (save-excursion (re-search-forward l2--asm-end-re eol t))
                    (setq done t)
                  (let ((semi (save-excursion (search-forward ";" eol t))))
                    (when (and semi (>= semi start))
                      (put-text-property (1- semi) semi 'syntax-table
                                         (string-to-syntax "<"))))))
              (forward-line 1))))))))

(defun l2--in-string-or-comment-p (pos)
  "Whether POS is inside a string or comment (point and match data kept)."
  (save-excursion
    (save-match-data
      (nth 8 (syntax-ppss pos)))))

(defun l2-syntax-propertize (start end)
  "Character literals and :asm comments between START and END."
  (goto-char start)
  (funcall
   (syntax-propertize-rules
    ;; 'a' '\n' '\x41': the quotes delimit a string, so '"' and '#' stay
    ;; characters.
    ((rx (or line-start (any " \t([{"))
         (group "'")
         (or (not (any "'\\\n"))
             (seq "\\x" (any "0-9A-Fa-f") (any "0-9A-Fa-f"))
             (seq "\\" nonl))
         (group "'"))
     (1 (unless (l2--in-string-or-comment-p (match-beginning 1))
          (string-to-syntax "\"")))
     (2 (unless (l2--in-string-or-comment-p (match-beginning 1))
          (string-to-syntax "\"")))))
   start end)
  (l2--propertize-asm start end))

;;;; Highlighting

(defconst l2--name-re (rx (+ (not (any " \t\n()[]{};,#\"'`"))))
  "A word.")

(defconst l2-keywords
  '("if" "else" "elif" "for" "while" "do" "begin" "again" "break" "continue" "end"
    "with" "in" "match" "when" "=>" "ret" "exit" "foreach" "foreachwith" "foreach_gen" "da_foreach" "strlist_foreach"
    "upto" "range" "try" "catch" "finally" "throw" "rethrow")
  "Control words.")

(defconst l2-modifiers
  '("immediate" "compile-only" "runtime" "runtime-only" "inline" "preserve" "noinline" "noreturn")
  "Words that change the definition before or after them.")

(defconst l2-directives
  '("ifdef" "ifndef" "elsedef" "endif" "define" "flags" "priority" "compile-time"
    "label" "goto" "stack-effect" "frontend" "block-opener" "on-event" "emit-event")
  "Directives.")

(defconst l2-builtins
  '("dup" "drop" "swap" "over" "rot" "-rot" "nip" "tuck" "pick" "2dup" "2drop" "2swap"
    ">r" "r>" "r@" "rdrop" "@" "!" "c@" "c!" "@64" "!64" "call" "jmp" "depth" "emit" "syscall")
  "Stack and memory primitives.")

(defun l2--words-re (words)
  "A regexp matching one of WORDS as a whole word."
  (concat "\\_<" (regexp-opt words t) "\\_>"))

(defvar l2-font-lock-keywords
  `(;; #name [inputs] -> [outputs]
    (,(rx line-start (* (any " \t")) (group "#" (group (+ (not (any " \t#[")))) (+ (any " \t")) "[" (* nonl)))
     (1 font-lock-doc-face t)
     (2 font-lock-function-name-face t))
    ;; Definitions and their names
    (,(concat "\\_<\\(word\\|:asm\\)\\_>[ \t]+\\(" l2--name-re "\\)")
     (1 font-lock-keyword-face)
     (2 font-lock-function-name-face))
    (,(concat "\\_<\\(macro\\)\\_>[ \t]+\\(" l2--name-re "\\)"
              "\\(?:[ \t]*(\\([^)\n]*\\))\\)?")
     (1 font-lock-keyword-face)
     (2 font-lock-function-name-face)
     (3 font-lock-variable-name-face nil t))
    (,(concat "\\_<\\(const\\)\\_>[ \t]+\\(" l2--name-re "\\)")
     (1 font-lock-keyword-face)
     (2 font-lock-constant-face))
    (,(concat "\\_<\\(struct\\|cstruct\\|cunion\\)\\_>[ \t]+\\(" l2--name-re "\\)")
     (1 font-lock-keyword-face)
     (2 font-lock-type-face))
    (,(concat "\\_<\\(field\\|cfield\\)\\_>[ \t]+\\(" l2--name-re "\\)")
     (1 font-lock-keyword-face)
     (2 font-lock-variable-name-face))
    ;; import path [as alias], cimport "header" [as alias]
    (,(concat "\\_<\\(import\\)\\_>[ \t]+\\(" l2--name-re "\\)"
              "\\(?:[ \t]+\\(as\\)\\_>[ \t]+\\(" l2--name-re "\\)\\)?")
     (1 font-lock-keyword-face)
     (2 font-lock-string-face)
     (3 font-lock-keyword-face nil t)
     (4 font-lock-constant-face nil t))
    (,(concat "\\_<\\(cimport\\)\\_>[ \t]+\"[^\"\n]*\""
              "\\(?:[ \t]+\\(as\\)\\_>[ \t]+\\(" l2--name-re "\\)\\)?")
     (1 font-lock-keyword-face)
     (2 font-lock-keyword-face nil t)
     (3 font-lock-constant-face nil t))
    ;; extern NAME IN OUT; extern / callback TYPE NAME(PARAMS)
    (,(concat "\\_<\\(extern\\)\\_>[ \t]+\\(" l2--name-re "\\)\\(?:[ \t]+[0-9]+\\)\\{0,2\\}[ \t]*$")
     (1 font-lock-keyword-face)
     (2 font-lock-function-name-face))
    (,(concat "\\_<\\(extern\\|callback\\)\\_>[^(\n#]*?\\([^ \t(*\n]+\\)[ \t]*(")
     (1 font-lock-keyword-face)
     (2 font-lock-function-name-face))
    ;; with a b c in
    (,(concat "\\_<\\(with\\)\\_>\\(\\(?:[ \t]+" l2--name-re "\\)*?\\)[ \t]+\\(in\\)\\_>")
     (1 font-lock-keyword-face)
     (2 font-lock-variable-name-face)
     (3 font-lock-keyword-face))
    ;; :asm NAME (effects ...)
    (,(concat "\\_<:asm\\_>[ \t]+" l2--name-re "[ \t]*(\\([^)\n]*\\))")
     (1 font-lock-builtin-face))
    (,(l2--words-re l2-keywords) . (1 font-lock-keyword-face))
    (,(l2--words-re l2-modifiers) . (1 font-lock-type-face))
    (,(l2--words-re l2-directives) . (1 font-lock-preprocessor-face))
    (,(l2--words-re l2-builtins) . (1 font-lock-builtin-face))
    ;; Numbers
    (,(rx symbol-start
          (? (any "+-"))
          (or (seq "0" (any "xX") (+ (any "0-9A-Fa-f_")))
              (seq "0" (any "bB") (+ (any "01_")))
              (seq "0" (any "oO") (+ (any "0-7_")))
              (seq (any "0-9") (* (any "0-9_"))
                   (? "." (* (any "0-9_")))
                   (? (any "eE") (? (any "+-")) (+ (any "0-9"))))
              (seq "." (any "0-9") (* (any "0-9_"))
                   (? (any "eE") (? (any "+-")) (+ (any "0-9")))))
          symbol-end)
     . font-lock-constant-face)
    ;; &word, word.cb
    (,(concat "\\_<&" l2--name-re) . font-lock-function-name-face)
    (,(concat "\\_<" l2--name-re "\\.cb\\_>") . font-lock-function-name-face)
    ;; Quotations: the backticks, $splices, \` and \$ escapes
    ("\\\\[`$]" . font-lock-string-face)
    ("`" . font-lock-preprocessor-face)
    (,(concat "\\$\\(?:(\\|" l2--name-re "\\)") . font-lock-variable-name-face)
    ;; CONSTANTS
    ("\\_<[A-Z][A-Z0-9_]*\\_>" . font-lock-constant-face))
  "Highlighting for `l2-mode'.")

;;;; Indentation
;;
;; The scan of `l2 fmt' (libs/l2fmt.sl): the state at a line is the stack
;; of open blocks (e: closed by end/again, b: a begin, M: a match, C: its
;; clause, ;: a macro, }: a { block), the line each opened on (a line
;; opening several is one level), the if-chains merged into each, the
;; string or quotation still open, the level of the :asm line whose body
;; the line is in, whether the next token is a name, and the depths at
;; which an elif waits for the if continuing its chain.

(defconst l2--block-openers
  '("word" "if" "for" "while" "begin" "with" "match" "struct" "cstruct" "cunion"
    "foreach" "foreachwith" "foreach_gen" "da_foreach" "strlist_foreach" "upto" "range" "try")
  "Words that open a block closed by end (or again).")

(defconst l2--test-words
  '("test" "test-each" "property" "before-each" "after-each" "before-all" "after-all")
  "The test library's words opening blocks.")

(defconst l2--strings-re
  (rx (or (seq "\"" (* (or (not (any "\"\\")) (seq "\\" nonl))) "\"")
          (seq "`" (* (not (any "`"))) "`")))
  "A closed string or quotation.")

(defconst l2--quote-chars-re "\\(^\\|[ \t]\\)'\\\\?[\"`]'\\([ \t]\\|$\\)"
  "A character literal of a quote or backtick: it starts no string.")

(defconst l2--def-start-re "\\`\\(?:word\\|:asm\\|:py\\|extern\\|inline\\)\\(?:[ \t]\\|\\'\\)"
  "A definition at a line's start: the compilers' scans for `end's stop there.")

(defconst l2--asm-label-re
  (rx string-start (* (any " \t")) (any "A-Za-z_.$?@") (* (any "A-Za-z0-9_.$?@#~")) ":")
  "A label in an :asm body.")

(defvar-local l2--own nil
  "upto, range and try when the buffer defines a word of the name (try also
when it does not name except.sl): not blocks.")

(defvar-local l2--func nil
  "Whether the buffer names defer.sl and defines no macro func: its
func NAME ... fend is a definition.")

(defvar-local l2--extra nil
  "The words the buffer makes block openers (the test library's, unless it
defines them, and those it registers).")

(defun l2--defines-p (name)
  "Whether the buffer defines a word NAME."
  (save-excursion
    (goto-char (point-min))
    (let ((case-fold-search nil))
      (re-search-forward (concat "^[ \t]*word[ \t]+" (regexp-quote name) "\\(?:[ \t]\\|$\\)") nil t))))

(defun l2--refresh ()
  "Find the buffer's own upto, range, try and q and its extra block openers."
  (setq l2--own nil)
  (dolist (w '("upto" "range" "try" "q"))
    (when (l2--defines-p w)
      (push w l2--own)))
  ;; (try is except.sl's: a block only in a buffer that imports it)
  (unless (save-excursion
            (goto-char (point-min))
            (let ((case-fold-search nil)) (search-forward "except.sl" nil t)))
    (push "try" l2--own))
  (setq l2--func (and (save-excursion
                        (goto-char (point-min))
                        (let ((case-fold-search nil)) (search-forward "defer.sl" nil t)))
                      (not (save-excursion
                             (goto-char (point-min))
                             (let ((case-fold-search nil))
                               (re-search-forward "^[ \t]*macro[ \t]+func\\(?:[ \t]\\|$\\)" nil t))))))
  (let ((names (copy-sequence l2--test-words))
        (case-fold-search nil))
    (save-excursion
      (goto-char (point-min))
      (while (re-search-forward "\"\\([^\" \t\n]+\\)\"[ \t]+ct-parser-register-block-opener" nil t)
        (push (match-string-no-properties 1) names))
      (goto-char (point-min))
      (while (re-search-forward "\\(?:^\\|[ \t]\\)block-opener[ \t]+\\([^ \t\n]+\\)" nil t)
        (push (match-string-no-properties 1) names)))
    (setq l2--extra nil)
    (dolist (w names)
      (unless (or (member w l2--block-openers) (member w l2--extra) (l2--defines-p w))
        (push w l2--extra)))))

(defun l2--opener-p (token)
  "Whether TOKEN opens a block closed by end."
  (or (and (member token l2--block-openers) (not (member token l2--own)))
      (member token l2--extra)))

(defun l2--changes-re ()
  "A line that can change the state."
  (concat "\\(?:^\\|[ \t]\\)\\(?:"
          (regexp-opt (append l2--block-openers l2--extra
                              '("macro" "end" "again" "else" "elif" ";" ":asm" "=>" "block-opener" "func" "fend")))
          "\\)\\(?:[ \t]\\|$\\)\\|[{}\"`]"))

(defun l2--new-state ()
  "The state at the start of a file:
[stack quote asm from chain line-id named line-start elif]."
  (vector nil nil nil nil nil 0 nil nil nil))

(defun l2--push (state closer)
  "Open a block closed by CLOSER in STATE."
  (aset state 0 (cons closer (aref state 0)))
  (aset state 3 (cons (aref state 5) (aref state 3)))
  (aset state 4 (cons 0 (aref state 4))))

(defun l2--pop (state)
  "Close the innermost block of STATE."
  (when (aref state 0)
    (aset state 0 (cdr (aref state 0)))
    (aset state 3 (cdr (aref state 3)))
    (aset state 4 (cdr (aref state 4)))))

(defun l2--level (state depth)
  "The level inside the outermost DEPTH blocks of STATE: the lines that
opened them."
  (let ((froms (reverse (aref state 3)))
        (n 0)
        (prev nil)
        (i 0))
    (while (< i depth)
      (let ((f (car froms)))
        (when (or (= i 0) (not (eql f prev)))
          (setq n (1+ n)))
        (setq prev f
              froms (cdr froms)
              i (1+ i))))
    n))

(defun l2--open-level (state)
  "The level of the line that opened the innermost block of STATE."
  (let* ((froms (aref state 3))
         (top (car froms))
         (k (1- (length froms)))
         (rest (cdr froms)))
    (while (and (> k 0) (eql (car rest) top))
      (setq k (1- k)
            rest (cdr rest)))
    (l2--level state k)))

(defun l2--closing (line start quote)
  "The index of the QUOTE closing the string in LINE from START, or nil."
  (if (eq quote ?\`)
      (string-match-p "`" line start)
    (let ((rest (substring line start)))
      (when (string-match (rx string-start (* (or (not (any "\"\\")) (seq "\\" nonl))) "\"") rest)
        (+ start (1- (match-end 0)))))))

(defun l2--split (line state)
  "The code tokens of LINE (a string or quotation in one becomes S).
A string or quotation still open at the end of LINE stays open in STATE."
  (catch 'done
    (when (aref state 1)
      (let ((j (l2--closing line 0 (aref state 1))))
        (unless j
          (throw 'done nil))
        (aset state 1 nil)
        (setq line (substring line (1+ j)))))
    (setq line (replace-regexp-in-string l2--quote-chars-re "\\1Q\\2" line t nil))
    (setq line (replace-regexp-in-string l2--strings-re "S" line t t))
    (when (string-match "\\(?:^\\|[ \t]\\)#" line)
      (setq line (substring line 0 (match-beginning 0))))
    (let ((open (string-match "[\"`]" line)))
      (when open
        (aset state 1 (aref line open))
        (setq line (concat (substring line 0 open) "S"))))
    (let ((tokens (split-string line "[ \t]+" t)))
      ;; (defer.sl's func NAME ... fend is a definition: read as word ... end)
      (if l2--func
          (mapcar (lambda (tok) (cond ((equal tok "fend") "end") ((equal tok "func") "word") (t tok)))
                  tokens)
        tokens))))

(defun l2--free-ends (rest state)
  "The `end's from REST on (then the next lines', up to a definition at a
line's start) that close blocks open before it, as the compilers count
them: an else-if chain shares one `end' unless more follow."
  (let ((free 0)
        (depth 0)
        (chain (make-hash-table))
        (qs (vector nil (aref state 1)))
        (tokens rest)
        (l 0)
        (done nil)
        (case-fold-search nil))
    (save-excursion
      (goto-char (aref state 7))
      (while (not done)
        (dolist (token tokens)
          (cond
           ((equal token "end")
            (puthash depth -1 chain)
            (if (> depth 0)
                (setq depth (1- depth))
              (setq free (1+ free))))
           ((equal token "if")
            ;; (an else's line marks its level, -2 an elif's)
            (if (memql (gethash depth chain -1) (list l -2))
                (puthash depth -1 chain)
              (setq depth (1+ depth))
              (puthash depth -1 chain)))
           ((equal token "else")
            (puthash depth l chain))
           ((equal token "elif")
            (puthash depth -2 chain))
           ((and (l2--opener-p token) (not (equal token "begin")))
            (setq depth (1+ depth))
            (puthash depth -1 chain))))
        (setq l (1+ l))
        (if (/= (forward-line 1) 0)
            (setq done t)
          (let ((line (l2--line-string)))
            (if (and (not (aref qs 1))
                     (or (string-match-p l2--def-start-re line)
                         (and l2--func (string-match-p "\\`func\\(?:[ \t]\\|\\'\\)" line))))
                (setq done t)
              (setq tokens (l2--split line qs)))))))
    free))

(defun l2--end (state rest)
  "An `end' in STATE (REST: the tokens after it on its line)."
  (let ((top (car (aref state 0))))
    (cond
     ((eq top ?C)
      (l2--pop state)
      (when (eq (car (aref state 0)) ?M)
        (l2--pop state)))
     ((memq top '(?M ?b))
      (l2--pop state))
     ((not (eq top ?e))
      nil)
     (t
      (let ((c (car (aref state 4)))
            (levels 0))
        (when (> c 0)
          (let ((free (l2--free-ends rest state))
                (def (if (eq (car (last (aref state 0))) ?e) 1 0))
                (controls 0))
            (dolist (x (aref state 0))
              (when (memq x '(?e ?M))
                (setq controls (1+ controls))))
            (setq controls (- controls def))
            (setq levels (min c (- free def (1- controls))))))
        (if (<= levels 0)
            (l2--pop state)
          ;; (the chain becomes nested blocks the `end's after it close)
          (aset state 4 (cons (- c levels) (cdr (aref state 4))))
          (dotimes (_ (1- levels))
            (aset state 0 (cons ?e (aref state 0)))
            (aset state 3 (cons (car (aref state 3)) (aref state 3)))
            (aset state 4 (cons 0 (aref state 4))))))))))

(defun l2--elif-wait (state)
  "The depth at which the innermost elif of STATE waits for the if
continuing its chain, 0 when none does (one whose block closed waits no
more)."
  (let ((depth (length (aref state 0))))
    (while (and (aref state 8) (> (car (aref state 8)) depth))
      (aset state 8 (cdr (aref state 8))))
    (or (car (aref state 8)) 0)))

(defun l2--elif-take (state)
  "Whether an elif of STATE waits at the innermost block's level, which is
taken: an if there continues its chain, an end there closes it."
  (let ((depth (length (aref state 0))))
    (when (and (> depth 0) (= (l2--elif-wait state) depth))
      (aset state 8 (cdr (aref state 8)))
      t)))

(defun l2--track (token rest state)
  "Open or close the block TOKEN opens or closes in STATE (REST: the
tokens after it on its line)."
  (if (aref state 6)
      (aset state 6 nil)
    (when (member token '("word" "block-opener"))
      (aset state 6 t))
    (let ((top (car (aref state 0))))
      (cond
       ;; (an elif: the first if after it in its block, the blocks of the
       ;; condition between them closed, continues its chain)
       ((equal token "elif")
        (when (aref state 0)
          (aset state 8 (cons (length (aref state 0)) (aref state 8)))))
       ((and (equal token "if") (l2--elif-take state))
        (aset state 4 (cons (1+ (car (aref state 4))) (cdr (aref state 4)))))
       ((equal token "match") (l2--push state ?M))
       ((equal token "begin") (l2--push state ?b))
       ((l2--opener-p token) (l2--push state ?e))
       ((equal token "macro") (l2--push state ?\;))
       ((or (equal token "{") (string-suffix-p "){" token)) (l2--push state ?\}))
       ;; (quot.sl's quotation: its `)' closes it)
       ((and (equal token "q(") (not (member "q" l2--own))) (l2--push state ?\)))
       ((equal token ")") (when (eq top ?\)) (l2--pop state)))
       ((equal token "=>") (when (eq top ?M) (l2--push state ?C)))
       ((equal token "end")
        (l2--elif-take state)
        (l2--end state rest))
       ((equal token "again") (when (memq top '(?b ?e)) (l2--pop state)))
       ((equal token ";") (when (eq top ?\;) (l2--pop state)))
       ((string-prefix-p "}" token) (when (eq top ?\}) (l2--pop state)))))))

(defun l2--clause-start (state tokens)
  "End a match clause in STATE before a line of TOKENS that starts the next
one ([PATTERN] ... =>) or holds the match's `end'."
  (when (and tokens (eq (car (aref state 0)) ?C))
    (when (or (equal (car tokens) "end")
              (and (string-prefix-p "[" (car tokens))
                   (or (member "=>" tokens) (member "when" tokens))))
      (l2--pop state))))

(defun l2--step (line state)
  "The level of LINE (nil: keep its indentation); STATE moves past it."
  (aset state 5 (1+ (aref state 5)))
  (let ((asm (aref state 2)))
    (cond
     (asm
      (when (string-match-p l2--asm-end-re line)
        (aset state 2 nil))
      (if (or (string-match-p "\\`[ \t]*}" line) (string-match-p l2--asm-label-re line))
          asm
        (1+ asm)))
     ((aref state 1)
      (let ((rest (l2--split line state)))
        (while rest
          (l2--track (car rest) (cdr rest) state)
          (setq rest (cdr rest))))
      nil)
     ((not (string-match-p "[^ \t]" line))
      (l2--level state (length (aref state 0))))
     (t
      (let* ((tokens (l2--split line state))
             (depth (progn (l2--clause-start state tokens) (length (aref state 0))))
             (level (if (and tokens (> depth 0)
                             (or (member (car tokens) '("end" "again" "else" "elif" "do" ";" "}"))
                                 (and (member (car tokens) '("catch" "finally"))
                                      (not (member "try" l2--own)))
                                 (and (equal (car tokens) "=>") (not (eq (car (aref state 0)) ?M)))
                                 (and (equal (car tokens) ")") (eq (car (aref state 0)) ?\)))))
                        (l2--open-level state)
                      (l2--level state depth)))
             (after-else nil)
             (base 0)
             (rest tokens))
        (while rest
          (let ((token (car rest)))
            (cond
             ((equal token ":asm")
              ;; :asm NAME { body } ;  -- the body is not L2.
              (let* ((text (mapconcat #'identity rest " "))
                     (brace (string-match "{" text)))
                (when (and brace (not (string-match-p "}" text (1+ brace))))
                  (aset state 2 level)))
              (setq rest nil))
             (t
              ;; `else ... if': the if is the chain's in the else's own
              ;; block, the blocks opened after the else closed.
              (cond
               ((equal token "else")
                (setq after-else t
                      base (length (aref state 0))))
               ((and after-else (equal token "if") (= (length (aref state 0)) base))
                (setq after-else nil)
                (when (> base 0)
                  (aset state 4 (cons (1+ (car (aref state 4))) (cdr (aref state 4))))))
               (t
                (l2--track token (cdr rest) state)
                (when (and after-else (< (length (aref state 0)) base))
                  (setq after-else nil))))
              (setq rest (cdr rest))))))
        level)))))

(defun l2--line-string ()
  "The current line."
  (buffer-substring-no-properties (line-beginning-position) (line-end-position)))

(defun l2--scan (state to)
  "Move STATE from the start of the buffer to TO (the start of a line).
Only the lines that can change the state are looked at."
  (save-excursion
    (goto-char (point-min))
    (let ((case-fold-search nil)
          (changes (l2--changes-re)))
      (while (and (< (point) to)
                  (re-search-forward (cond ((aref state 2) l2--asm-end-re)
                                           ((aref state 1) (char-to-string (aref state 1)))
                                           ((aref state 6) "^")
                                           (t changes))
                                     to t))
        (beginning-of-line)
        (aset state 7 (point))
        (l2--step (l2--line-string) state)
        (forward-line 1)))))

(defun l2-indent-line ()
  "Indent the current line as `l2 fmt' does."
  (interactive)
  (l2--refresh)
  (let ((state (l2--new-state))
        (case-fold-search nil))
    (l2--scan state (line-beginning-position))
    (aset state 7 (line-beginning-position))
    (let ((level (l2--step (l2--line-string) state)))
      (if (not level)
          'noindent
        (let ((column (* level l2-indent-offset)))
          (if (<= (current-column) (current-indentation))
              (indent-line-to column)
            (save-excursion (indent-line-to column))))))))

(defun l2-indent-region (start end)
  "Indent the lines from START to END in one pass."
  (l2--refresh)
  (save-excursion
    (let ((state (l2--new-state))
          (case-fold-search nil)
          (end-marker (copy-marker end)))
      (goto-char start)
      (beginning-of-line)
      (l2--scan state (point))
      (while (and (< (point) end-marker) (not (eobp)))
        (aset state 7 (point))
        (let* ((line (l2--line-string))
               (level (l2--step line state)))
          (when level
            (indent-line-to (if (string-match-p "[^ \t]" line) (* level l2-indent-offset) 0))))
        (forward-line 1))
      (set-marker end-marker nil))))

(defun l2--electric-indent-p (_char)
  "Whether the line up to point is a word that sits at its block's level:
end, fend, else, elif, catch, finally, again, do, =>, ; or }."
  (let ((case-fold-search nil))
    (string-match-p (rx string-start (* (any " \t"))
                        (or "end" "fend" "else" "elif" "catch" "finally" "again" "do" "=>" ";" "}")
                        string-end)
                    (buffer-substring-no-properties (line-beginning-position) (point)))))

;;;; Commands

(defun l2-format-buffer ()
  "Format the buffer with `l2 fmt'."
  (interactive)
  (let ((output (generate-new-buffer " *l2 fmt*")))
    (unwind-protect
        (let ((status (call-process-region (point-min) (point-max) l2-command nil
                                           (list output nil) nil "fmt" "-")))
          (if (eq status 0)
              (replace-buffer-contents output)
            (message "l2 fmt failed (%s)" status)))
      (kill-buffer output))))

(defun l2-check ()
  "Check the current file with `l2 check'."
  (interactive)
  (unless buffer-file-name
    (user-error "The buffer has no file"))
  (compile (concat l2-command " check " (shell-quote-argument buffer-file-name))))

(defvar l2-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-f") #'l2-format-buffer)
    (define-key map (kbd "C-c C-c") #'l2-check)
    map)
  "Keymap for `l2-mode'.")

(defvar l2-imenu-generic-expression
  `(("Words" ,(concat "^[ \t]*\\(?:inline[ \t]+\\)?\\(?:word\\|:asm\\)[ \t]+\\(" l2--name-re "\\)") 1)
    ("Macros" ,(concat "^[ \t]*macro[ \t]+\\(" l2--name-re "\\)") 1)
    ("Constants" ,(concat "^[ \t]*const[ \t]+\\(" l2--name-re "\\)") 1)
    ("Structs" ,(concat "^[ \t]*\\(?:struct\\|cstruct\\|cunion\\)[ \t]+\\(" l2--name-re "\\)") 1))
  "Imenu entries for `l2-mode'.")

;;;###autoload
(define-derived-mode l2-mode prog-mode "L2"
  "Major mode for editing L2 source files.

\\{l2-mode-map}"
  :syntax-table l2-mode-syntax-table
  (setq-local comment-start "# ")
  (setq-local comment-end "")
  (setq-local comment-start-skip "#+[ \t]*")
  (setq-local font-lock-defaults '(l2-font-lock-keywords nil nil))
  (setq-local syntax-propertize-function #'l2-syntax-propertize)
  (setq-local indent-line-function #'l2-indent-line)
  (setq-local indent-region-function #'l2-indent-region)
  (setq-local indent-tabs-mode nil)
  (setq-local tab-width l2-indent-offset)
  (add-hook 'electric-indent-functions #'l2--electric-indent-p nil t)
  (setq-local imenu-generic-expression l2-imenu-generic-expression))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.sl\\'" . l2-mode))

;;;###autoload
(add-to-list 'interpreter-mode-alist '("l2" . l2-mode))

;; The language server: M-x eglot.
(defvar eglot-server-programs)
(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(l2-mode "l2" "lsp")))

;; `l2 check' diagnostics in *compilation*: "  --> file:line:column".
(defvar compilation-error-regexp-alist-alist)
(defvar compilation-error-regexp-alist)
(with-eval-after-load 'compile
  (add-to-list 'compilation-error-regexp-alist-alist
               '(l2 "^ *--> \\([^ \n:][^\n:]*\\):\\([0-9]+\\)\\(?::\\([0-9]+\\)\\)?" 1 2 3))
  (add-to-list 'compilation-error-regexp-alist 'l2))

(provide 'l2-mode)

;;; l2-mode.el ends here
