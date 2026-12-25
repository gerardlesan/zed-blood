(fn_item
  (visibility)? @context
  "fn" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(struct_item
  (visibility)? @context
  "struct" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(enum_item
  (visibility)? @context
  "enum" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(variant
  name: [(identifier) (raw_identifier)] @name) @item

(trait_item
  (visibility)? @context
  "trait" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(type_item
  (visibility)? @context
  "type" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(const_item
  (visibility)? @context
  "const" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(service_item
  (visibility)? @context
  "service" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(layer_item
  (visibility)? @context
  "layer" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(bundle_item
  (visibility)? @context
  "bundle" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(impl_item
  "impl" @context
  trait: (type_path) @name
  "for" @context
  type: (_) @context.extra) @item

(namespace_item
  "namespace" @context
  [(identifier) (raw_identifier)] @name
  ("." @name [(identifier) (raw_identifier)] @name)*) @item

(test_item
  ["test" "prop"] @context
  name: (string) @name) @item
