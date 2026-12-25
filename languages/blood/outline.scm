(fn_item
  "fn" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(struct_item
  "struct" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(enum_item
  "enum" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(trait_item
  "trait" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(type_item
  "type" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(const_item
  "const" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(service_item
  "service" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(layer_item
  "layer" @context
  name: [(identifier) (raw_identifier)] @name
  ("." @name name: [(identifier) (raw_identifier)] @name)*) @item

(bundle_item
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
