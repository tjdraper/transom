; Names

(variable_name) @variable

(command name: (word) @function)
(function_definition name: [(word) (concatenation)] @function)

; Leaving is a command to the parser, but reads as a word of the language.
((command name: (word) @keyword)
  (#eq? @keyword "exit"))

; `[` is a command by another name.
((command name: (word) @punctuation)
  (#eq? @punctuation "["))
((command name: (word) @_name argument: (word) @punctuation)
  (#eq? @_name "[")
  (#eq? @punctuation "]"))

((command name: (word) @_name argument: (word) @operator)
  (#any-of? @_name "test" "[")
  (#match? @operator "^(!|!=|=|-[a-zA-Z]+)$"))

; `set` is how a variable is made. Its name is the first argument after the flags.
((command name: (word) @_set . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @variable "^[a-zA-Z_]"))
((command name: (word) @_set . argument: (word) @_flag . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @_flag "^-")
  (#match? @variable "^[a-zA-Z_]"))
((command name: (word) @_set . argument: (word) @_flag . argument: (word) @_other . argument: (word) @variable)
  (#eq? @_set "set")
  (#match? @_flag "^-")
  (#match? @_other "^-")
  (#match? @variable "^[a-zA-Z_]"))

; `read` names the variables it fills.
((command name: (word) @_read argument: (word) @variable)
  (#eq? @_read "read")
  (#match? @variable "^[a-zA-Z_][a-zA-Z0-9_]*$"))

((function_definition option: (word) @_flag option: (word) @parameter)
  (#any-of? @_flag "-a" "--argument-names")
  (#match? @parameter "^[a-zA-Z_]"))

; Values

[(integer) (float)] @number
[(double_quote_string) (single_quote_string)] @string
(comment) @comment

; What's put into a string is code again.
(double_quote_string [(variable_expansion) (command_substitution)] @plain)
(variable_expansion) @variable
(escape_sequence) @escape

; Words

[
  "and" "begin" "case" "else" "end" "for" "function" "if" "in" "not" "or" "return" "switch" "while"
  (break) (continue)
] @keyword

; Marks

["!" "&&" "||" "|" "&|" "2>|" "&" ".." "=" "!=" (direction) (stream_redirect)] @operator
[";" "," "(" ")" "{" "}"] @punctuation
(command_substitution "$" @punctuation)
(list_element_access ["[" "]"] @punctuation)
