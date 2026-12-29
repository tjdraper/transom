; What's put into a string is code again, so this goes first for the rest to go over.
(interpolated_string) @string
(interpolated_string (_) @plain)
(string) @string

[(comment) (inline_comment)] @comment

["embedded_begin" "embedded_end"] @tag
(interpolated_string ["embedded_begin" "embedded_end"] @punctuation)

; Names

(variable) @variable
(property) @property
(function) @function
(call_expression name: (member_expression property: (property) @function))
(block name: (identifier) @function)
(macro name: (identifier) @function)
(macro (identifier) @function)
(import variable: (variable) @namespace)
(from variable: (variable) @function)
(from variable: (as_operator (variable) @function))
(use variable: (as_operator (variable) @function))
(parameter) @parameter
(macro arguments: (arguments (variable) @parameter))
(macro arguments: (arguments (named_argument key: (string) @parameter)))
(named_argument key: (string) @parameter)
(pair key: (variable) @property)
(types_key) @property

; Values

(number) @number
[(boolean) (null)] @keyword

; Words

"keyword" @keyword

; Marks

["=" "." "?." "?" "=>" "..." "+" "-"] @operator
["," ":" "(" ")" "[" "]" "{" "}"] @punctuation
"operator" @operator
; Some are words, such as `and` and `starts with`.
("operator" @keyword
  (#match? @keyword "^[a-z]"))
["not" "with" "same as" "divisible by"] @keyword
; What's tested for, as in `is defined`, is a name to the parser.
((binary_expression
  operator: _ @_operator
  right: [(variable) @keyword (call_expression name: (function) @keyword)])
  (#any-of? @_operator "is" "is not"))
