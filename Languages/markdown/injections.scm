; Headings and the like keep their style where the text has none of its own.
([(inline) (pipe_table_cell)] @injection.content
  (#set! injection.language "markdown-inline")
  (#set! injection.keeps-styles))

; Its own children are the `>` and indentation of the lines, which are left out.
(fenced_code_block
  (info_string (language) @injection.language)
  (code_fence_content) @injection.content)

((html_block) @injection.content
  (#set! injection.language "html"))

((minus_metadata) @injection.content
  (#set! injection.language "yaml"))
((plus_metadata) @injection.content
  (#set! injection.language "toml")
  (#set! injection.keeps-styles))
