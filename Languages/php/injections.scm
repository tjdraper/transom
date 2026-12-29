; Everything outside the PHP tags is one HTML file.
((text) @injection.content
  (#set! injection.language "html")
  (#set! injection.combined))

; <<<SQL and <<<'HTML'
(heredoc
  identifier: (heredoc_start) @injection.language
  value: (heredoc_body) @injection.content
  (#set! injection.only "string_content"))
(nowdoc
  identifier: (heredoc_start) @injection.language
  value: (nowdoc_body) @injection.content
  (#set! injection.include-children))

; /** @lang SQL */ 'select …'
((comment) @injection.language
  .
  [(string) (encapsed_string)] @injection.content
  (#match? @injection.language "@lang |language=")
  (#set! injection.only "string_content"))
; // language=SQL
; $query = 'select …';
((comment) @injection.language
  .
  (expression_statement
    (assignment_expression
      right: [(string) (encapsed_string)] @injection.content))
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (return_statement [(string) (encapsed_string)] @injection.content)
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content"))
((comment) @injection.language
  .
  (argument [(string) (encapsed_string)] @injection.content)
  (#match? @injection.language "language=|@lang ")
  (#set! injection.only "string_content"))
