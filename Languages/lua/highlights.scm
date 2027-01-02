; Names, first, so that what they're used for goes over them.

(identifier) @variable
; A word of Lua 5.5 that's still a name in the others.
"global" @variable
(dot_index_expression field: (identifier) @property)
(field name: (identifier) @property)
; `[name] = value` has a variable for its key.
(field "[" . name: (identifier) @variable)

((identifier) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))

; Functions

(function_call name: [
  (identifier) @function
  (dot_index_expression field: (identifier) @function)
  (method_index_expression method: (identifier) @function)
])
(function_declaration name: [
  (identifier) @function
  (dot_index_expression field: (identifier) @function)
  (method_index_expression method: (identifier) @function)
])
(assignment_statement
  (variable_list . name: [
    (identifier) @function
    (dot_index_expression field: (identifier) @function)
  ] .)
  (expression_list . value: (function_definition) .))
(field name: (identifier) @function value: (function_definition))

(parameters name: (identifier) @parameter)

((identifier) @keyword
  (#eq? @keyword "self"))

; Labels, and what's said about a variable, such as `<const>`

(label_statement (identifier) @namespace)
(goto_statement (identifier) @namespace)
(attribute (identifier) @annotation)

; Values

[(nil) (true) (false)] @keyword
(number) @number
(string) @string
(escape_sequence) @escape
[(comment) (hash_bang_line)] @comment

; Marks

(binary_expression operator: _ @operator)
(unary_expression operator: _ @operator)
(compound_assignment_statement operator: _ @operator)
["=" "." "?." "->" (vararg_expression)] @operator
(method_index_expression ":" @operator)
(ternary_expression ["?" ":"] @operator)
["," ";" "::" "(" ")" "[" "]" "{" "}"] @punctuation
(attribute ["<" ">"] @punctuation)
(parameters ["|" "||"] @punctuation)
(implicit_variable_declaration "*" @operator)

; Words

[
  "and" "do" "else" "elseif" "end" "for" "function" "goto" "if" "in" "local" "not" "or" "repeat" "return" "then"
  "until" "while" (break_statement) (continue_statement)
] @keyword
; These two are names anywhere else.
(function_declaration ["const" "global"] @keyword)
(variable_declaration ["const" "global"] @keyword)
(implicit_variable_declaration "global" @keyword)
