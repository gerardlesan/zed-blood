; Bracketed constructs indent their contents until their matching closer (@end),
; so single-line `(1, 2)` or `{ x: 1 }` never outdents the following line.
(_ "{" "}" @end) @indent
(_ "[" "]" @end) @indent
(_ "(" ")" @end) @indent
(type_parameters "<" ">" @end) @indent
(type_arguments "<" ">" @end) @indent

; Multi-line binary expression continuations (e.g. `&&` / `||` / `??` chains).
(binary_expr) @indent
