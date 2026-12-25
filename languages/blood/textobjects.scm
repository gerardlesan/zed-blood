(fn_item
  body: (block
    "{"
    (_)* @function.inside
    "}")) @function.around

(test_item
  body: (block
    "{"
    (_)* @function.inside
    "}")) @function.around

(struct_item
  "{"
  (_)* @class.inside
  "}") @class.around

(enum_item
  "{"
  (_)* @class.inside
  "}") @class.around

(trait_item
  "{"
  (_)* @class.inside
  "}") @class.around

(service_item
  "{"
  (_)* @class.inside
  "}") @class.around

(layer_item
  "{"
  (_)* @class.inside
  "}") @class.around

[
  (doc_comment)
  (line_comment)
]+ @comment.around
