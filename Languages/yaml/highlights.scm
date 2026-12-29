(string_scalar) @string
[(double_quote_scalar) (single_quote_scalar) (block_scalar)] @string
(escape_sequence) @escape
[(integer_scalar) (float_scalar) (timestamp_scalar)] @number
[(boolean_scalar) (null_scalar)] @keyword
(comment) @comment

; A key is one whatever it looks like, so these go over the values' styles.
(block_mapping_pair
  key: (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(block_mapping_pair
  key: (flow_node (plain_scalar (_) @property)))
(flow_pair
  key: (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(flow_pair
  key: (flow_node (plain_scalar (_) @property)))
; `{ a, b }` is keys without values.
(flow_mapping
  (flow_node [(double_quote_scalar) (single_quote_scalar)] @property))
(flow_mapping
  (flow_node (plain_scalar (_) @property)))

[(anchor) (alias)] @variable
(tag) @type
[(yaml_directive) (tag_directive) (reserved_directive)] @annotation

["-" "?" ":" "," "[" "]" "{" "}" "---" "..."] @punctuation
