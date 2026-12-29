; Interpolations first, so that the code in them is styled again.
(string [(expansion) (command_substitution) (arithmetic_expansion)] @plain)
(heredoc_body [(expansion) (command_substitution)] @plain)

; Names

[(variable_name) (simple_variable_name) (special_variable_name)] @variable
(variable_ref "$" @variable)

((declaration_command (word) @variable)
  (#match? @variable "^[A-Za-z_]"))

(function_definition name: (word) @function)
(command_name (word) @function)
(arithmetic_call name: (word) @function)

; Loop control and leaving are commands to the parser, but read as words of the language.
((command_name (word) @keyword)
  (#any-of? @keyword "break" "continue" "exit" "return"))

; Words

[
  "always" "case" "coproc" "do" "done" "elif" "else" "end" "esac" "fi" "for" "foreach" "function" "if" "in"
  "repeat" "select" "then" "until" "while"
] @keyword

; Builtins that the parser has words of its own for.
["declare" "export" "float" "integer" "local" "readonly" "typeset" "unset" "unsetenv"] @function

; Values

(number) @number
; The parser reads a number with a point as a word.
((variable_assignment value: (word) @number)
  (#match? @number "^-?[0-9]+\\.[0-9]*([eE][-+]?[0-9]+)?$"))
(file_descriptor) @number
[(string) (raw_string) (ansi_c_string) (translated_string)] @string
(comment) @comment

(heredoc_body) @string
[(heredoc_start) (heredoc_end)] @keyword

(binary_expression operator: "=~" right: (regex) @string)

; Marks

(test_operator) @operator
[(expansion_flags) (expansion_style) (zsh_glob_qualifier) (zsh_glob_modifier) (zsh_extended_glob_flags)
 (zsh_array_subscript_flags) (expansion_modifier)] @operator
(expansion_pattern ":" @operator)
(expansion_array ":" @operator)

; The braces are read as one with these.
["} elif" "} else"] @keyword
[
  "=" "==" "=~" "!=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "**" "++" "--"
  "<" ">" "<=" ">=" "<>" "&&" "||" "!" "&" "|" "|&" "^" "~" "~~" "?" "<<" ">>" "<<-" "<<<" "&>" "&>>" "<&" ">&"
  ">|" "<&-" ">&-" ">!" ">>|" ">>!" "&>|" "&>!" "&>>|" "&>>!" "&|" "&!"
  "#" "%%" "//" ":-" ":=" "::=" ":+" ":?" ":G"
] @operator
["," ";" ";;" ":" "(" ")" "((" "))" "[" "]" "[[" "]]" "{" "}" "$(" "$((" "$[" "`" "<(" ">(" "=("] @punctuation
[(case_fallthrough) (case_test_next)] @punctuation
(expansion ["${" "}"] @punctuation)
(ternary_expression ":" @operator)
