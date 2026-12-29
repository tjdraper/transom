; // language=SQL
; query := `select …`
((comment) @injection.language
  .
  (short_var_declaration right: (expression_list (raw_string_literal) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "raw_string_literal_content"))
((comment) @injection.language
  .
  (short_var_declaration right: (expression_list (interpreted_string_literal) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "interpreted_string_literal_content"))
; const query = /* language=SQL */ `select …`
((comment) @injection.language
  .
  (raw_string_literal) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "raw_string_literal_content"))
((comment) @injection.language
  .
  (interpreted_string_literal) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "interpreted_string_literal_content"))
