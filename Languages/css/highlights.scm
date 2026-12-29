; include common.scm

; What Less's parser has no such nodes for.
(js_comment) @comment
"@keyframes" @keyword
[(from) (to)] @keyword
(attribute_flag) @keyword
(range_operator) @operator
(plain_url) @string
(url_expression "url(" @function)
(url_expression (plain_value) @string)
["if(" "returns"] @keyword

(escape_sequence) @escape
(important_value) @keyword
"@scope" @keyword
(scope_statement "to" @keyword)
