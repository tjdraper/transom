; Interpolations first, so that the code in them is styled again.
(string [(expansion) (command_substitution) (arithmetic_expansion)] @plain)
(heredoc_body [(expansion) (command_substitution)] @plain)

; Names

[(variable_name) (special_variable_name)] @variable
(simple_expansion) @variable

(function_definition name: (word) @function)
(command_name (word) @function)

; Loop control and leaving are commands to the parser, but read as words of the language.
((command_name (word) @keyword)
  (#any-of? @keyword "break" "continue" "exit" "return"))

; Words

["case" "do" "done" "elif" "else" "esac" "fi" "for" "function" "if" "in" "select" "then" "until" "while"] @keyword

; Builtins that the parser has words of its own for.
["declare" "export" "local" "readonly" "typeset" "unset" "unsetenv"] @function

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
[
  "=" "==" "=~" "!=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>="
  "+" "-" "*" "/" "%" "**" "++" "--" "<" ">" "<=" ">=" "&&" "||" "!" "&" "|" "|&" "^" "~" "?"
  "<<" ">>" "<<-" "<<<" "&>" "&>>" "<&" ">&" ">|" "<&-" ">&-"
  "#" "##" "%%" "//" "/#" "/%" ":-" ":=" ":+" ":?" ",," "^^" "@" "U" "u" "L" "Q" "E" "P" "A" "K" "a" "k"
] @operator
["," ";" ";;" ";&" ";;&" ":" "(" ")" "((" "))" "[" "]" "[[" "]]" "{" "}" "$(" "$((" "$[" "`" "$`" "<(" ">("] @punctuation
(expansion ["${" "}"] @punctuation)
(expansion operator: "," @operator)
(ternary_expression ":" @operator)
