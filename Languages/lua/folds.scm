; One with an `else` folds up to it, and the `else` by itself.
(if_statement !alternative) @fold
(if_statement consequence: (block) @fold.body alternative: (_))
(elseif_statement consequence: (block) @fold.body)
(else_statement body: (block) @fold.body)
[
  (function_declaration) (function_definition) (for_statement) (while_statement) (repeat_statement) (do_statement)
  (table_constructor) (arguments) (parameters) (parenthesized_expression) (string) (comment)
] @fold
