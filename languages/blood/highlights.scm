;;; Blood syntax highlighting for Zed.
;;; Covers Blood v0.0.23+ constructs and matches the VS Code Blood TextMate grammar.
;;; Precedence: Zed applies later patterns over earlier patterns (last match wins).

;;; Comments (`//` line comments and `///` doc comments; Blood forbids `/* */`)
(doc_comment) @comment.doc
(line_comment) @comment
(shebang) @comment

;;; Strings, chars, escapes, and interpolation
;;; Placed before expression rules so `${expr}` tokens highlight cleanly on top.
(string) @string
(raw_string) @string
(block_string) @string
(bytes_string) @string
(c_string) @string
(char) @string
(test_item name: (string) @string.special)
(escape_sequence) @string.escape
(string_dollar) @string.escape
(interpolation_name) @string.special
(interpolation_expression) @punctuation.special
(interpolation_expression (_) @embedded)

;;; Base identifiers and raw identifiers (`r#fn`, `r#requires`, `r#type`)
(path_segment name: (identifier) @variable)
(raw_identifier) @variable
(loop_state name: [(identifier) (raw_identifier)] @variable)
((identifier) @variable.special
  (#eq? @variable.special "_"))

;;; Numbers and booleans
(number) @number
(boolean) @boolean

;;; Visibility & keywords
(visibility) @keyword

[
  "namespace"
  "struct"
  "enum"
  "const"
  "test"
  "prop"
  "trait"
  "impl"
  "type"
  "service"
  "shareable"
  "extern"
  "default"
  "layer"
  "bundle"
  "linear"
  "dyn"
  "requires"
  "ensures"
  "needs"
  "fails"
  "where"
  "let"
  "mut"
  "move"
  "view"
  "is"
  "as"
  "in"
  "from"
  "catch"
  "provide"
  "defer"
  "errdefer"
  "fn"
] @keyword

[
  "if"
  "else"
  "match"
  "loop"
  "while"
  "for"
  "continue"
  "return"
  "break"
  "try"
  "assert"
  "fail"
  "scope"
  "fork"
  "all"
  "race"
  "race_ok"
  "with_timeout"
] @keyword

(quote_open) @keyword
(self) @variable.special
(self_type) @type.builtin

;;; Types & type declarations (match all segments of dotted names like `Greeter.Plain`)
(type_path) @type
(type_segment (identifier) @type)
(type_parameter name: [(identifier) (raw_identifier)] @type)
(scalar_type) @type.builtin
((type_segment (identifier) @type.builtin)
  (#any-of? @type.builtin "simd" "buf"))

(struct_item [(identifier) (raw_identifier)] @type)
(enum_item [(identifier) (raw_identifier)] @type)
(trait_item [(identifier) (raw_identifier)] @type)
(type_item [(identifier) (raw_identifier)] @type)
(service_item [(identifier) (raw_identifier)] @type)
(layer_item [(identifier) (raw_identifier)] @type)
(bundle_item [(identifier) (raw_identifier)] @type)
(namespace_item [(identifier) (raw_identifier)] @type)

;;; Constants
(const_item [(identifier) (raw_identifier)] @constant)

;;; Types in effect/failure brace lists (`needs { std.sys.Fs } fails { LimitError }`)
((brace_list (identifier) @type)
  (#match? @type "^[A-Z]"))

;;; Members, fields, parameters, and labeled arguments
(path (path_segment) (path_segment name: [(identifier) (raw_identifier)] @property))
(member_expr property: [(identifier) (raw_identifier)] @property)
(applied_member_expr property: [(identifier) (raw_identifier)] @property)
(tuple_index) @property
(field name: [(identifier) (raw_identifier)] @property)
(field_initializer name: [(identifier) (raw_identifier)] @property)
(argument label: [(identifier) (raw_identifier)] @property)
(attribute_argument key: [(identifier) (raw_identifier)] @property)
(parameter name: [(identifier) (raw_identifier)] @variable.parameter)
(closure_parameter name: [(identifier) (raw_identifier)] @variable.parameter)
(block_params name: [(identifier) (raw_identifier)] @variable.parameter)

;;; Capitalized type paths, variants, and ALL_CAPS constants in expressions
((path_segment name: (identifier) @type)
  (#match? @type "^[A-Z]"))
((path (path_segment) (path_segment name: (identifier) @variant))
  (#match? @variant "^[A-Z]"))
((member_expr property: (identifier) @variant)
  (#match? @variant "^[A-Z]"))
((applied_member_expr property: (identifier) @variant)
  (#match? @variant "^[A-Z]"))
((member_expr
  object: (member_expr property: (identifier) @type))
  (#match? @type "^[A-Z]"))
((path_segment name: (identifier) @constant)
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
((member_expr property: (identifier) @constant)
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))

;;; Functions & method calls (owner type stays @type in `fn Type.method`)
(fn_item [(identifier) (raw_identifier)] @function)
((fn_item (identifier) @type)
  (#match? @type "^[A-Z]"))

(call_expr
  function: (primary (path (path_segment name: (identifier) @function) .)))
(call_expr
  function: (member_expr property: (identifier) @function.method))
(call_expr
  function: (applied_member_expr property: (identifier) @function.method))
(generic_call_expr
  function: (primary (path (path_segment name: (identifier) @function) .)))
(generic_call_expr
  function: (member_expr property: (identifier) @function.method))
(generic_call_expr
  function: (applied_member_expr property: (identifier) @function.method))

;;; Constructors and variants (uppercase calls like `Option.Some(x)` -> @constructor)
((call_expr
  function: (primary (path (path_segment name: (identifier) @constructor) .)))
  (#match? @constructor "^[A-Z]"))
((call_expr
  function: (member_expr property: (identifier) @constructor))
  (#match? @constructor "^[A-Z]"))
((generic_call_expr
  function: (primary (path (path_segment name: (identifier) @constructor) .)))
  (#match? @constructor "^[A-Z]"))
((generic_call_expr
  function: (member_expr property: (identifier) @constructor))
  (#match? @constructor "^[A-Z]"))

(construct_expr
  (path (path_segment name: (identifier) @constructor) .))
(construct_expr
  (member_expr property: (identifier) @constructor))
(construct_expr
  (applied_member_expr property: (identifier) @constructor))
(implicit_variant) @variant
(manifest_item ["Package" "Workspace"] @constructor)
(variant name: [(identifier) (raw_identifier)] @variant)

;;; Attributes and pins (preserves inner type/string/number highlights in `@derive(...)`)
(attribute "@" @punctuation.special)
(attribute (identifier) @attribute)
(pin) @attribute

;;; Quote holes and splices
(dollar_hole) @string.special.symbol

;;; Operators
[
  "+"
  "-"
  "*"
  "/"
  "%"
  "&"
  "|"
  "^"
  "!"
  "~"
  ".."
  "..="
  "..."
  "->"
  "=>"
  "=="
  "!="
  "<="
  ">="
  "<<"
  ">>"
  "&&"
  "||"
  "??"
  "+="
  "-="
  "*="
  "/="
  "%="
  "&="
  "|="
  "^="
  "<<="
  ">>="
  "="
  "<"
  ">"
  "?"
] @operator

;;; Punctuation
["(" ")" "[" "]" "{" "}"] @punctuation.bracket
(type_parameters ["<" ">"] @punctuation.bracket)
(type_arguments ["<" ">"] @punctuation.bracket)
(spread ".." @punctuation.special)
["," ";" ":" "::" "."] @punctuation.delimiter
