; The parser leaves what a macro stands for as one piece of text.
(preproc_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "cpp")
  (#set! injection.include-children))
(preproc_function_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "cpp")
  (#set! injection.include-children))

; R"sql(…)sql"
(raw_string_literal
  delimiter: (raw_string_delimiter) @injection.language
  (raw_string_content) @injection.content)
