; # language=SQL
; query = "select …"
((comment) @injection.language
  .
  (assignment right: (string) @injection.content)
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (expression_statement (assignment right: (string) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (string) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
