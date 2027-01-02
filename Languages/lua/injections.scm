; LuaJIT's ffi.cdef[[ … ]]
((function_call
  name: [
    (identifier) @_name
    (dot_index_expression field: (identifier) @_name)
  ]
  arguments: (arguments (string) @injection.content))
  (#eq? @_name "cdef")
  (#set! injection.language "c")
  (#set! injection.only "string_content"))

; -- language=SQL
; local query = [[select …]]
((comment) @injection.language
  .
  (variable_declaration (assignment_statement (expression_list . (string) @injection.content)))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (assignment_statement (expression_list . (string) @injection.content))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
; Above a block's first statement, it's outside of the block to the parser.
((comment) @injection.language
  .
  (block . (variable_declaration (assignment_statement (expression_list . (string) @injection.content))))
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
; f(--[[ language=SQL ]] [[select …]])
((comment) @injection.language
  .
  (string) @injection.content
  (#match? @injection.language "language=")
  (#set! injection.only "string_content"))
