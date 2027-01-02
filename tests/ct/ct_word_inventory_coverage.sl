import stdlib.sl
import lang/meta.sl

word verify_ct_word_inventory_coverage
  "CT" ct-def-exists? static-assert
  "add-token" ct-def-exists? 0 == static-assert
  "add-token-chars" ct-def-exists? 0 == static-assert
  "ct-tokenizer-get-config" ct-def-exists? static-assert
  "ct-tokenizer-set-config" ct-def-exists? static-assert
  "ct-tokenizer-run" ct-def-exists? static-assert
  "ct-tokens-at" ct-def-exists? static-assert
  "source-cursor-new" ct-def-exists? static-assert
  "source-cursor-peek" ct-def-exists? static-assert
  "source-cursor-read" ct-def-exists? static-assert
  "source-cursor-eof?" ct-def-exists? static-assert
  "source-cursor-pos" ct-def-exists? static-assert
  "source-cursor-set-pos" ct-def-exists? static-assert
  "source-cursor-slice" ct-def-exists? static-assert
  "source-cursor-span" ct-def-exists? static-assert
  "diagnostic-new" ct-def-exists? static-assert
  "diagnostic-severity" ct-def-exists? static-assert
  "diagnostic-code" ct-def-exists? static-assert
  "diagnostic-category" ct-def-exists? static-assert
  "diagnostic-phase" ct-def-exists? static-assert
  "diagnostic-message" ct-def-exists? static-assert
  "diagnostic-primary" ct-def-exists? static-assert
  "diagnostic-related" ct-def-exists? static-assert
  "ct-diagnostic-raise" ct-def-exists? static-assert
  "ct-diagnostic-list" ct-def-exists? static-assert
  "ct-parser-error-at" ct-def-exists? static-assert
  "ct-diagnostic-warning" ct-def-exists? static-assert
  "ct-diagnostic-note" ct-def-exists? static-assert
  "ct-event-subscribe" ct-def-exists? static-assert
  "ct-event-unsubscribe" ct-def-exists? static-assert
  "ct-event-emit" ct-def-exists? static-assert
  "ct-event-emit-object" ct-def-exists? static-assert
  "event-new" ct-def-exists? static-assert
  "event-payload-set" ct-def-exists? static-assert
  "event-payload-get" ct-def-exists? static-assert
  "event-name" ct-def-exists? static-assert
  "event-timestamp" ct-def-exists? static-assert
  "event-payload" ct-def-exists? static-assert
  "ct-event-enabled?" ct-def-exists? static-assert
  "ct-event-set-enabled" ct-def-exists? static-assert
  "ct-recovery-list-restore-points" ct-def-exists? static-assert
  "ct-recovery-get-restore-point" ct-def-exists? static-assert
  "ct-recovery-jump" ct-def-exists? static-assert
  "ct-recovery-resume" ct-def-exists? static-assert
  "ct-recovery-get-retry-limit" ct-def-exists? static-assert
  "ct-recovery-set-retry-limit" ct-def-exists? static-assert
  "event-subscribe" ct-def-exists? 0 == static-assert
  "event-unsubscribe" ct-def-exists? 0 == static-assert
  "event-emit" ct-def-exists? 0 == static-assert
  "event-object-create" ct-def-exists? 0 == static-assert
  "event-object-prop-append" ct-def-exists? 0 == static-assert
  "event-object-prop-get" ct-def-exists? 0 == static-assert
  "event-object-emit" ct-def-exists? 0 == static-assert
  "get-event-type" ct-def-exists? 0 == static-assert
  "get-event-name" ct-def-exists? 0 == static-assert
  "get-event-timestamp" ct-def-exists? 0 == static-assert
  "get-event-payload" ct-def-exists? 0 == static-assert
  "bss-append" ct-def-exists? 0 == static-assert
  "bss-clear" ct-def-exists? 0 == static-assert
  "bss-set" ct-def-exists? 0 == static-assert
  "clear-token-hook" ct-def-exists? 0 == static-assert
  "ct-add-grammar-rewrite" ct-def-exists? 0 == static-assert
  "ct-add-grammar-rewrite-named" ct-def-exists? 0 == static-assert
  "ct-add-grammar-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-add-reader-rewrite" ct-def-exists? 0 == static-assert
  "ct-add-reader-rewrite-named" ct-def-exists? 0 == static-assert
  "ct-add-reader-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-capture-args" ct-def-exists? 0 == static-assert
  "ct-capture-assert-shape" ct-def-exists? 0 == static-assert
  "ct-capture-clone" ct-def-exists? 0 == static-assert
  "ct-capture-coerce-number" ct-def-exists? 0 == static-assert
  "ct-capture-coerce-string" ct-def-exists? 0 == static-assert
  "ct-capture-coerce-tokens" ct-def-exists? 0 == static-assert
  "ct-capture-compress" ct-def-exists? 0 == static-assert
  "ct-capture-count" ct-def-exists? 0 == static-assert
  "ct-capture-decompress" ct-def-exists? 0 == static-assert
  "ct-capture-deserialize" ct-def-exists? 0 == static-assert
  "ct-capture-diff" ct-def-exists? 0 == static-assert
  "ct-capture-equal?" ct-def-exists? 0 == static-assert
  "ct-capture-filter" ct-def-exists? 0 == static-assert
  "ct-capture-freeze" ct-def-exists? 0 == static-assert
  "ct-capture-get" ct-def-exists? 0 == static-assert
  "ct-capture-global-clear" ct-def-exists? 0 == static-assert
  "ct-capture-global-delete" ct-def-exists? 0 == static-assert
  "ct-capture-global-get" ct-def-exists? 0 == static-assert
  "ct-capture-global-set" ct-def-exists? 0 == static-assert
  "ct-capture-globals" ct-def-exists? 0 == static-assert
  "ct-capture-has?" ct-def-exists? 0 == static-assert
  "ct-capture-hash" ct-def-exists? 0 == static-assert
  "ct-capture-join" ct-def-exists? 0 == static-assert
  "ct-capture-lifetime" ct-def-exists? 0 == static-assert
  "ct-capture-lifetime-assert" ct-def-exists? 0 == static-assert
  "ct-capture-lifetime-live?" ct-def-exists? 0 == static-assert
  "ct-capture-lint" ct-def-exists? 0 == static-assert
  "ct-capture-locals" ct-def-exists? 0 == static-assert
  "ct-capture-map" ct-def-exists? 0 == static-assert
  "ct-capture-mutable?" ct-def-exists? 0 == static-assert
  "ct-capture-normalize" ct-def-exists? 0 == static-assert
  "ct-capture-origin" ct-def-exists? 0 == static-assert
  "ct-capture-pretty" ct-def-exists? 0 == static-assert
  "repr" ct-def-exists? static-assert
  "ct-capture-replay-clear" ct-def-exists? 0 == static-assert
  "ct-capture-replay-log" ct-def-exists? 0 == static-assert
  "ct-capture-schema-get" ct-def-exists? 0 == static-assert
  "ct-capture-schema-put" ct-def-exists? 0 == static-assert
  "ct-capture-schema-validate" ct-def-exists? 0 == static-assert
  "ct-capture-separate" ct-def-exists? 0 == static-assert
  "ct-capture-serialize" ct-def-exists? 0 == static-assert
  "ct-capture-shape" ct-def-exists? 0 == static-assert
  "ct-capture-slice" ct-def-exists? 0 == static-assert
  "ct-capture-taint-get" ct-def-exists? 0 == static-assert
  "ct-capture-taint-set" ct-def-exists? 0 == static-assert
  "ct-capture-tainted?" ct-def-exists? 0 == static-assert
  "ct-capture-thaw" ct-def-exists? 0 == static-assert
  "ct-clear-ct-call-memo" ct-def-exists? 0 == static-assert
  "ct-clear-ct-call-side-effect-log" ct-def-exists? 0 == static-assert
  "ct-clear-grammar-rewrites" ct-def-exists? 0 == static-assert
  "ct-clear-reader-rewrites" ct-def-exists? 0 == static-assert
  "ct-clear-rewrite-loop-reports" ct-def-exists? 0 == static-assert
  "ct-clear-rewrite-profile" ct-def-exists? 0 == static-assert
  "ct-clear-rewrite-trace-log" ct-def-exists? 0 == static-assert
  "ct-clone-macro" ct-def-exists? 0 == static-assert
  "ct-control-add-close-op" ct-def-exists? static-assert
  "ct-control-depth" ct-def-exists? static-assert
  "ct-control-frame-new" ct-def-exists? static-assert
  "ct-control-get" ct-def-exists? static-assert
  "token-slice" ct-def-exists? static-assert
  "token?" ct-def-exists? static-assert
  "ct-block-define" ct-def-exists? static-assert
  "ct-modifier-word" ct-def-exists? static-assert
  "ct-control-peek" ct-def-exists? static-assert
  "ct-control-pop" ct-def-exists? static-assert
  "ct-control-push" ct-def-exists? static-assert
  "ct-control-set" ct-def-exists? static-assert
  "ct-control-take" ct-def-exists? static-assert
  "ct-ctrand-int" ct-def-exists? 0 == static-assert
  "ct-ctrand-range" ct-def-exists? 0 == static-assert
  "ct-ctrand-seed" ct-def-exists? 0 == static-assert
  "ct-parser-current" ct-def-exists? static-assert
  "ct-detect-pattern-conflicts" ct-def-exists? 0 == static-assert
  "ct-detect-pattern-conflicts-named" ct-def-exists? 0 == static-assert
  "ct-emit-op" ct-def-exists? 0 == static-assert
  "ct-export-rewrite-pack" ct-def-exists? 0 == static-assert
  "gensym" ct-def-exists? static-assert
  "ct-get-ct-call-contract" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-exception-policy" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-memo" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-memo-size" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-recursion-limit" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-sandbox-allowlist" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-sandbox-mode" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-side-effect-log" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-side-effects" ct-def-exists? 0 == static-assert
  "ct-get-ct-call-timeout-ms" ct-def-exists? 0 == static-assert
  "ct-get-grammar-rewrite-enabled" ct-def-exists? 0 == static-assert
  "ct-get-grammar-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-get-macro-expansion" ct-def-exists? 0 == static-assert
  "ct-expansion-get-depth-limit" ct-def-exists? static-assert
  "ct-get-macro-preview" ct-def-exists? 0 == static-assert
  "ct-get-macro-signature" ct-def-exists? 0 == static-assert
  "ct-get-macro-template-mode" ct-def-exists? 0 == static-assert
  "ct-get-macro-template-program-size" ct-def-exists? 0 == static-assert
  "ct-get-macro-template-version" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-clause-details" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-clauses" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-enabled" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-group" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-priority" ct-def-exists? 0 == static-assert
  "ct-get-pattern-macro-scope" ct-def-exists? 0 == static-assert
  "ct-get-reader-rewrite-enabled" ct-def-exists? 0 == static-assert
  "ct-get-reader-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-index-stats" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-loop-detection" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-loop-reports" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-max-steps" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-pipeline" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-profile" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-provenance" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-saturation" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-specificity" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-trace" ct-def-exists? 0 == static-assert
  "ct-get-rewrite-trace-log" ct-def-exists? 0 == static-assert
  "ct-import-rewrite-pack" ct-def-exists? 0 == static-assert
  "ct-import-rewrite-pack-replace" ct-def-exists? 0 == static-assert
  "ct-last-token-line" ct-def-exists? 0 == static-assert
  "ct-list-active-pattern-groups" ct-def-exists? 0 == static-assert
  "ct-list-active-pattern-scopes" ct-def-exists? 0 == static-assert
  "ct-list-grammar-rewrites" ct-def-exists? 0 == static-assert
  "ct-list-pattern-macros" ct-def-exists? 0 == static-assert
  "ct-list-reader-rewrites" ct-def-exists? 0 == static-assert
  "ct-list-rewrite-active-pipelines" ct-def-exists? 0 == static-assert
  "ct-macro-attrs-get" ct-def-exists? 0 == static-assert
  "ct-macro-attrs-set" ct-def-exists? 0 == static-assert
  "ct-macro-doc-get" ct-def-exists? 0 == static-assert
  "ct-macro-doc-set" ct-def-exists? 0 == static-assert
  "ct-new-label" ct-def-exists? 0 == static-assert
  "ct-parser-get-pos" ct-def-exists? static-assert
  "ct-parser-remaining" ct-def-exists? static-assert
  "ct-rebuild-rewrite-index" ct-def-exists? 0 == static-assert
  "ct-register-block-opener" ct-def-exists? 0 == static-assert
  "ct-register-control-override" ct-def-exists? 0 == static-assert
  "ct-register-pattern-macro" ct-def-exists? 0 == static-assert
  "ct-register-text-macro" ct-def-exists? 0 == static-assert
  "ct-register-text-macro-signature" ct-def-exists? 0 == static-assert
  "ct-remove-grammar-rewrite" ct-def-exists? 0 == static-assert
  "ct-remove-reader-rewrite" ct-def-exists? 0 == static-assert
  "ct-rename-macro" ct-def-exists? 0 == static-assert
  "ct-rewrite-compatibility-matrix" ct-def-exists? 0 == static-assert
  "ct-rewrite-dry-run" ct-def-exists? static-assert
  "ct-rewrite-generate-fixture" ct-def-exists? 0 == static-assert
  "ct-rewrite-txn-begin" ct-def-exists? 0 == static-assert
  "ct-rewrite-txn-commit" ct-def-exists? 0 == static-assert
  "ct-rewrite-txn-rollback" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-contract" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-exception-policy" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-memo" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-recursion-limit" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-sandbox-allowlist" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-sandbox-mode" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-side-effects" ct-def-exists? 0 == static-assert
  "ct-set-ct-call-timeout-ms" ct-def-exists? 0 == static-assert
  "ct-set-grammar-rewrite-enabled" ct-def-exists? 0 == static-assert
  "ct-set-grammar-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-set-macro-expansion" ct-def-exists? 0 == static-assert
  "ct-expansion-set-depth-limit" ct-def-exists? static-assert
  "ct-set-macro-preview" ct-def-exists? 0 == static-assert
  "ct-set-pattern-group-active" ct-def-exists? 0 == static-assert
  "ct-set-pattern-macro-clause-guard" ct-def-exists? 0 == static-assert
  "ct-set-pattern-macro-enabled" ct-def-exists? 0 == static-assert
  "ct-set-pattern-macro-group" ct-def-exists? 0 == static-assert
  "ct-set-pattern-macro-priority" ct-def-exists? 0 == static-assert
  "ct-set-pattern-macro-scope" ct-def-exists? 0 == static-assert
  "ct-set-pattern-scope-active" ct-def-exists? 0 == static-assert
  "ct-set-reader-rewrite-enabled" ct-def-exists? 0 == static-assert
  "ct-set-reader-rewrite-priority" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-loop-detection" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-max-steps" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-pipeline" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-pipeline-active" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-saturation" ct-def-exists? 0 == static-assert
  "ct-set-rewrite-trace" ct-def-exists? 0 == static-assert
  "ct-unregister-block-opener" ct-def-exists? 0 == static-assert
  "ct-unregister-control-override" ct-def-exists? 0 == static-assert
  "ct-unregister-pattern-macro" ct-def-exists? 0 == static-assert
  "ct-word-is-pattern-macro" ct-def-exists? 0 == static-assert
  "ct-word-is-text-macro" ct-def-exists? 0 == static-assert
  "emit-definition" ct-def-exists? 0 == static-assert
  "identifier?" ct-def-exists? static-assert
  "ct-parser-inject" ct-def-exists? static-assert
  "ct-parser-inject-end" ct-def-exists? static-assert
  "int>string" ct-def-exists? static-assert
  "lexer-collect-brace" ct-def-exists? 0 == static-assert
  "lexer-expect" ct-def-exists? 0 == static-assert
  "lexer-new" ct-def-exists? 0 == static-assert
  "lexer-peek" ct-def-exists? 0 == static-assert
  "lexer-pop" ct-def-exists? 0 == static-assert
  "lexer-push-back" ct-def-exists? 0 == static-assert
  "list-append" ct-def-exists? static-assert
  "list-clear" ct-def-exists? static-assert
  "list-clone" ct-def-exists? static-assert
  "list-deep-clone" ct-def-exists? static-assert
  "list-contains?" ct-def-exists? static-assert
  "list-empty?" ct-def-exists? static-assert
  "list-extend" ct-def-exists? static-assert
  "list-find" ct-def-exists? static-assert
  "list-get" ct-def-exists? static-assert
  "list-insert" ct-def-exists? static-assert
  "list-join" ct-def-exists? 0 == static-assert
  "list-last" ct-def-exists? static-assert
  "list-length" ct-def-exists? static-assert
  "list-new" ct-def-exists? static-assert
  "list-peek-front" ct-def-exists? static-assert
  "list-pop" ct-def-exists? static-assert
  "list-pop-front" ct-def-exists? static-assert
  "list-push-front" ct-def-exists? static-assert
  "list-remove" ct-def-exists? static-assert
  "list-reverse" ct-def-exists? static-assert
  "list-set" ct-def-exists? static-assert
  "list-slice" ct-def-exists? static-assert
  "map-clear" ct-def-exists? static-assert
  "map-clone" ct-def-exists? static-assert
  "map-delete" ct-def-exists? static-assert
  "map-empty?" ct-def-exists? static-assert
  "map-get" ct-def-exists? static-assert
  "map-has?" ct-def-exists? static-assert
  "map-keys" ct-def-exists? static-assert
  "map-length" ct-def-exists? static-assert
  "map-new" ct-def-exists? static-assert
  "map-set" ct-def-exists? static-assert
  "map-merge" ct-def-exists? static-assert
  "map-values" ct-def-exists? static-assert
  "ct-parser-consume" ct-def-exists? static-assert
  "nil" ct-def-exists? static-assert
  "nil?" ct-def-exists? static-assert
  "ct-parser-error" ct-def-exists? static-assert
  "parse-error" ct-def-exists? 0 == static-assert
  "peek-token" ct-def-exists? 0 == static-assert
  "prelude-append" ct-def-exists? 0 == static-assert
  "prelude-clear" ct-def-exists? 0 == static-assert
  "prelude-set" ct-def-exists? 0 == static-assert
  "set-token-hook" ct-def-exists? 0 == static-assert
  "shunt" ct-def-exists? 0 == static-assert
  "static-assert" ct-def-exists? static-assert
  "string-append" ct-def-exists? static-assert
  "string-contains?" ct-def-exists? static-assert
  "string-ends-with?" ct-def-exists? static-assert
  "string-join" ct-def-exists? static-assert
  "string-length" ct-def-exists? static-assert
  "string-lower" ct-def-exists? static-assert
  "string-replace" ct-def-exists? static-assert
  "string-split" ct-def-exists? static-assert
  "string-starts-with?" ct-def-exists? static-assert
  "string-strip" ct-def-exists? static-assert
  "string-upper" ct-def-exists? static-assert
  "string-equal?" ct-def-exists? static-assert
  "try-string>int" ct-def-exists? static-assert
  "token-column" ct-def-exists? static-assert
  "token-from-lexeme" ct-def-exists? 0 == static-assert
  "token-clone" ct-def-exists? 0 == static-assert
  "inject-lexemes" ct-def-exists? 0 == static-assert
  "ct-parser-mark" ct-def-exists? 0 == static-assert
  "ct-parser-diff" ct-def-exists? 0 == static-assert
  "next-token" ct-def-exists? 0 == static-assert
  "inject-tokens" ct-def-exists? 0 == static-assert
  "ct-current-token" ct-def-exists? 0 == static-assert
  "ct-parser-pos" ct-def-exists? 0 == static-assert
  "ct-parser-slice" ct-def-exists? static-assert
  "ct-parser-checkpoint" ct-def-exists? static-assert
  "ct-parser-restore" ct-def-exists? static-assert
  "ct-parser-session-begin" ct-def-exists? static-assert
  "ct-parser-session-commit" ct-def-exists? static-assert
  "ct-parser-session-rollback" ct-def-exists? static-assert
  "ct-parser-collect-until" ct-def-exists? static-assert
  "ct-parser-collect-balanced" ct-def-exists? static-assert
  "ct-parser-expected" ct-def-exists? static-assert
  "ct-parser-tail" ct-def-exists? static-assert
  "ct-parser-peek" ct-def-exists? static-assert
  "ct-parser-eof?" ct-def-exists? static-assert
  "ct-parser-set-pos" ct-def-exists? static-assert
  "token-shift-column" ct-def-exists? 0 == static-assert
  "ct-get-word-asm" ct-def-exists? 0 == static-assert
  "ct-get-word-body" ct-def-exists? 0 == static-assert
  "ct-list-words" ct-def-exists? 0 == static-assert
  "ct-list-words-prefix" ct-def-exists? 0 == static-assert
  "ct-predef-all" ct-def-exists? 0 == static-assert
  "ct-unregister-word" ct-def-exists? 0 == static-assert
  "ct-word-exists?" ct-def-exists? 0 == static-assert
  "use-l2-ct" ct-def-exists? 0 == static-assert
  "ct-error-define" ct-def-exists? 0 == static-assert
  "ct-gensym" ct-def-exists? 0 == static-assert
  "ct-get-macro-expansion-limit" ct-def-exists? 0 == static-assert
  "ct-set-macro-expansion-limit" ct-def-exists? 0 == static-assert
  "syntax-length" ct-def-exists? static-assert
  "syntax-get" ct-def-exists? static-assert
  "syntax-slice" ct-def-exists? static-assert
  "syntax-concat" ct-def-exists? static-assert
  "syntax>list" ct-def-exists? static-assert
  "list>syntax" ct-def-exists? static-assert
  "emit" ct-def-exists? static-assert
  "ct-macro-get" ct-def-exists? static-assert
  "ct-macro-set" ct-def-exists? static-assert
  "ct-macro-context" ct-def-exists? static-assert
  "ct-lang-register-macro" ct-def-exists? static-assert
  "token-from-origin" ct-def-exists? static-assert
  "token-origin" ct-def-exists? static-assert
  "token-expansion-chain" ct-def-exists? static-assert
  "source-origin-path" ct-def-exists? static-assert
  "expansion-frame-kind" ct-def-exists? static-assert
  "token-lexeme" ct-def-exists? static-assert
  "token-line" ct-def-exists? static-assert
  "ct-rewrite-remove" ct-def-exists? static-assert
  "ct-rewrite-set-loop-detection" ct-def-exists? static-assert
  "ct-rewrite-loop-detection?" ct-def-exists? static-assert
  "ct-rewrite-get-loop-reports" ct-def-exists? static-assert
  "ct-rewrite-clear-loop-reports" ct-def-exists? static-assert
  "ct-rewrite-set-max-steps" ct-def-exists? static-assert
  "ct-rewrite-get-max-steps" ct-def-exists? static-assert
  "ct-rewrite-set-pipeline-active" ct-def-exists? static-assert
  "ct-rewrite-list-active-pipelines" ct-def-exists? static-assert
  "ct-rewrite-scope-push" ct-def-exists? static-assert
  "ct-rewrite-scope-pop" ct-def-exists? static-assert
  "ct-rewrite-run-on-list" ct-def-exists? static-assert
  "ct-rewrite-dry-run" ct-def-exists? static-assert
  "ct-rewrite-rule-set-priority" ct-def-exists? static-assert
  "ct-rewrite-rule-get-priority" ct-def-exists? static-assert
  "ct-rewrite-rule-set-enabled" ct-def-exists? static-assert
  "ct-rewrite-rule-get-enabled" ct-def-exists? static-assert
  "ct-rewrite-rule-set-pipeline" ct-def-exists? static-assert
  "ct-rewrite-rule-get-pipeline" ct-def-exists? static-assert
  "ct-rewrite-rule-set-guard" ct-def-exists? static-assert
  "ct-rewrite-rule-get-guard" ct-def-exists? static-assert
  "ct-parser-set-token-hook" ct-def-exists? 0 == static-assert
  "ct-parser-clear-token-hook" ct-def-exists? 0 == static-assert
  "ct-lang-list-active" ct-def-exists? static-assert
  "ct-lang-get-meta" ct-def-exists? static-assert
  "ct-lang-set-meta" ct-def-exists? static-assert
  "ct-lang-add-token-hook" ct-def-exists? static-assert
  "ct-lang-set-token-hook-priority" ct-def-exists? static-assert
  "ct-lang-set-token-hook-enabled" ct-def-exists? static-assert
  "ct-lang-set-token-hook-words" ct-def-exists? static-assert
  "ct-lang-remove-token-hook" ct-def-exists? static-assert
  "ct-lang-register-word" ct-def-exists? static-assert
  "ct-lang-set-resource-priority" ct-def-exists? static-assert
  "ct-lang-get-resource-priority" ct-def-exists? static-assert
  "ct-lang-unregister-resource" ct-def-exists? static-assert
  "ct-output-append-text-preamble" ct-def-exists? static-assert
  "ct-output-set-text-preamble" ct-def-exists? static-assert
  "ct-output-append-data" ct-def-exists? static-assert
  "ct-output-set-data" ct-def-exists? static-assert
  "ct-output-append-bss" ct-def-exists? static-assert
  "ct-output-set-bss" ct-def-exists? static-assert
  "ct-rng-seed" ct-def-exists? static-assert
  "ct-rng-int" ct-def-exists? static-assert
  "ct-rng-range" ct-def-exists? static-assert
  "ct-op-emit" ct-def-exists? static-assert
  "ct-label-new" ct-def-exists? static-assert
  "ct-parser-last-line" ct-def-exists? static-assert
  "ct-parser-local-kind" ct-def-exists? static-assert
  "ct-parser-register-block-opener" ct-def-exists? static-assert
  "ct-parser-unregister-block-opener" ct-def-exists? static-assert
  "ct-control-register-override" ct-def-exists? static-assert
  "ct-control-unregister-override" ct-def-exists? static-assert
  "repr" ct-def-exists? static-assert
  "static-assert" ct-def-exists? static-assert
  "string-utf8-length" ct-def-exists? static-assert
  "static_assert" ct-def-exists? 0 == static-assert
  "ct-repr" ct-def-exists? 0 == static-assert
  "ct-event-stream-enabled?" ct-def-exists? static-assert
  "ct-event-stream-set-enabled" ct-def-exists? static-assert
  "ct-def-asm" ct-def-exists? static-assert
  "ct-def-body" ct-def-exists? static-assert
  "ct-def-callees" ct-def-exists? static-assert
  "ct-def-callers" ct-def-exists? static-assert
  "ct-def-candidates" ct-def-exists? static-assert
  "ct-def-clone" ct-def-exists? static-assert
  "ct-def-doc" ct-def-exists? static-assert
  "ct-def-effect" ct-def-exists? static-assert
  "ct-def-exists?" ct-def-exists? static-assert
  "ct-def-find" ct-def-exists? static-assert
  "ct-def-find-ops" ct-def-exists? static-assert
  "ct-def-flag?" ct-def-exists? static-assert
  "ct-def-kind" ct-def-exists? static-assert
  "ct-def-kinds" ct-def-exists? static-assert
  "ct-def-made-by" ct-def-exists? static-assert
  "ct-def-name" ct-def-exists? static-assert
  "ct-def-names" ct-def-exists? static-assert
  "ct-def-ops" ct-def-exists? static-assert
  "ct-def-own?" ct-def-exists? static-assert
  "ct-def-place" ct-def-exists? static-assert
  "ct-def-predeclare-all" ct-def-exists? static-assert
  "ct-def-priority" ct-def-exists? static-assert
  "ct-def-reached?" ct-def-exists? static-assert
  "ct-def-register-source" ct-def-exists? static-assert
  "ct-def-rename" ct-def-exists? static-assert
  "ct-def-repeats" ct-def-exists? static-assert
  "ct-def-replace" ct-def-exists? static-assert
  "ct-value-law" ct-def-exists? static-assert
  "ct-optimizer-steps" ct-def-exists? static-assert
  "ct-optimizer-set-steps" ct-def-exists? static-assert
  "ct-def-set-asm" ct-def-exists? static-assert
  "ct-def-set-body" ct-def-exists? static-assert
  "ct-def-set-doc" ct-def-exists? static-assert
  "ct-def-set-effect" ct-def-exists? static-assert
  "ct-def-set-flag" ct-def-exists? static-assert
  "ct-def-set-kinds" ct-def-exists? static-assert
  "ct-def-set-priority" ct-def-exists? static-assert
  "ct-def-set-rstack-effect" ct-def-exists? static-assert
  "ct-def-source" ct-def-exists? static-assert
  "ct-def-tag" ct-def-exists? static-assert
  "ct-def-tokens" ct-def-exists? static-assert
  "ct-def-tokens-effect" ct-def-exists? static-assert
  "ct-def-tree" ct-def-exists? static-assert
  "ct-def-unregister" ct-def-exists? static-assert
  "ct-def-wrap" ct-def-exists? static-assert
  "ct-defs-tagged" ct-def-exists? static-assert
  "ct-event-current" ct-def-exists? static-assert
  "ct-file-words" ct-def-exists? static-assert
  "ct-file-write" ct-def-exists? static-assert
  "ct-kind-define" ct-def-exists? static-assert
  "ct-kind-fields" ct-def-exists? static-assert
  "ct-kind-info" ct-def-exists? static-assert
  "ct-kind-top" ct-def-exists? static-assert
  "ct-lang-activate" ct-def-exists? static-assert
  "ct-lang-active?" ct-def-exists? static-assert
  "ct-lang-add-rewrite" ct-def-exists? static-assert
  "ct-lang-create" ct-def-exists? static-assert
  "ct-lang-deactivate" ct-def-exists? static-assert
  "ct-lang-exists?" ct-def-exists? static-assert
  "ct-lang-list" ct-def-exists? static-assert
  "ct-lang-remove" ct-def-exists? static-assert
  "ct-lang-status" ct-def-exists? static-assert
  "ct-lint-define" ct-def-exists? static-assert
  "ct-lint-warn" ct-def-exists? static-assert
  "ct-macro-metadata" ct-def-exists? static-assert
  "ct-macro-metadata-set" ct-def-exists? static-assert
  "ct-modifier-define" ct-def-exists? static-assert
  "ct-modifier-error" ct-def-exists? static-assert
  "ct-modifier-later" ct-def-exists? static-assert
  "ct-modifier-name" ct-def-exists? static-assert
  "ct-modifier-place" ct-def-exists? static-assert
  "ct-modifier-warning" ct-def-exists? static-assert
  "ct-parser-collect-block" ct-def-exists? static-assert
  "ct-parser-collect-definitions" ct-def-exists? static-assert
  "ct-parser-definition" ct-def-exists? static-assert
  "ct-parser-inject-as" ct-def-exists? static-assert
  "ct-parser-local-type" ct-def-exists? static-assert
  "ct-parser-register-definition-form" ct-def-exists? static-assert
  "ct-parser-top-code" ct-def-exists? static-assert
  "ct-parser-warning" ct-def-exists? static-assert
  "ct-plugin-arg" ct-def-exists? static-assert
  "ct-program-add-source" ct-def-exists? static-assert
  "ct-program-at-start" ct-def-exists? static-assert
  "ct-program-call-lines" ct-def-exists? static-assert
  "ct-program-c-functions" ct-def-exists? static-assert
  "ct-program-code" ct-def-exists? static-assert
  "ct-program-defs" ct-def-exists? static-assert
  "ct-program-events?" ct-def-exists? static-assert
  "ct-program-files" ct-def-exists? static-assert
  "ct-program-frame-table" ct-def-exists? static-assert
  "ct-program-imports" ct-def-exists? static-assert
  "ct-program-point-blocks" ct-def-exists? static-assert
  "ct-program-point-code" ct-def-exists? static-assert
  "ct-program-points" ct-def-exists? static-assert
  "ct-program-type" ct-def-exists? static-assert
  "ct-program-types" ct-def-exists? static-assert
  "ct-rewrite-add" ct-def-exists? static-assert
  "ct-rewrite-clear" ct-def-exists? static-assert
  "ct-rewrite-list" ct-def-exists? static-assert
  "ct-scope-exit" ct-def-exists? static-assert
  "ct-scope-on-exit" ct-def-exists? static-assert
  "ct-source-token" ct-def-exists? static-assert
  "ct-struct-record" ct-def-exists? static-assert
  "ct-tags-of" ct-def-exists? static-assert
  "ct-type-last" ct-def-exists? static-assert
  "ct-type-words" ct-def-exists? static-assert
  "ct-let-names" ct-def-exists? static-assert
  "ct-address-word" ct-def-exists? static-assert
  "expansion-frame-call-site" ct-def-exists? static-assert
  "expansion-frame-definition-origin" ct-def-exists? static-assert
  "expansion-frame-name" ct-def-exists? static-assert
  "source-origin-end" ct-def-exists? static-assert
  "source-origin-end-column" ct-def-exists? static-assert
  "source-origin-end-line" ct-def-exists? static-assert
  "source-origin-start" ct-def-exists? static-assert
  "source-origin-start-column" ct-def-exists? static-assert
  "source-origin-start-line" ct-def-exists? static-assert
  "string-slice" ct-def-exists? static-assert
  "token-comment" ct-def-exists? static-assert
  "token-effect" ct-def-exists? static-assert
  "token-with-lexeme" ct-def-exists? static-assert
  "ct-diagnostic-error" ct-def-exists? 0 == static-assert
  "ct-diagnostic-error-at" ct-def-exists? 0 == static-assert
  "ct-control-get?" ct-def-exists? 0 == static-assert
  "lexeme" ct-def-exists? 0 == static-assert
  "ct-definition-set-effect" ct-def-exists? 0 == static-assert
  "ct-definition-effect" ct-def-exists? 0 == static-assert
  "ct-definition-asm-by-name" ct-def-exists? 0 == static-assert
  "ct-definition-body-by-name" ct-def-exists? 0 == static-assert
  "ct-definition-list-names" ct-def-exists? 0 == static-assert
  "ct-definition-list-names-prefix" ct-def-exists? 0 == static-assert
  "ct-definition-predeclare-all" ct-def-exists? 0 == static-assert
  "ct-definition-unregister-by-name" ct-def-exists? 0 == static-assert
  "ct-definition-exists?" ct-def-exists? 0 == static-assert
  "ct-macro-get-by-name" ct-def-exists? 0 == static-assert
  "ct-macro-set-by-name" ct-def-exists? 0 == static-assert
  "ct-definition-set-body" ct-def-exists? 0 == static-assert
  "ct-definition-set-body-by-name" ct-def-exists? 0 == static-assert
  "ct-definition-prefer-l2-by-name" ct-def-exists? 0 == static-assert
  "ct-rewrite-add-reader" ct-def-exists? 0 == static-assert
  "ct-rewrite-add-reader-named" ct-def-exists? 0 == static-assert
  "ct-rewrite-add-grammar" ct-def-exists? 0 == static-assert
  "ct-rewrite-add-grammar-named" ct-def-exists? 0 == static-assert
  "ct-rewrite-clear-reader" ct-def-exists? 0 == static-assert
  "ct-rewrite-clear-grammar" ct-def-exists? 0 == static-assert
  "ct-rewrite-list-reader" ct-def-exists? 0 == static-assert
  "ct-rewrite-list-grammar" ct-def-exists? 0 == static-assert
  "ct-output-clear-text-preamble" ct-def-exists? 0 == static-assert
  "ct-output-clear-data" ct-def-exists? 0 == static-assert
  "ct-output-clear-bss" ct-def-exists? 0 == static-assert
end compile-only
compile-time verify_ct_word_inventory_coverage

word main
  1 puti cr
end
