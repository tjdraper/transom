; css`…`, html`…`, sql`…`, and styled.div`…`
((call_expression
  function: (identifier) @injection.language
  arguments: (template_string) @injection.content)
  (#any-of? @injection.language "css" "html" "sql" "json" "markdown" "md")
  (#set! injection.only "string_fragment"))
((call_expression
  function: [
    (member_expression object: (identifier) @_name)
    (call_expression function: (identifier) @_name)
    (identifier) @_name
  ]
  arguments: (template_string) @injection.content)
  (#any-of? @_name "styled" "keyframes" "createGlobalStyle")
  (#set! injection.language "scss")
  (#set! injection.only "string_fragment"))

; /* language=SQL */ `…`
((comment) @injection.language
  .
  [(string) (template_string)] @injection.content
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_fragment"))

((regex_pattern) @injection.content
  (#set! injection.language "javascript-regex")
  (#set! injection.keeps-styles))
