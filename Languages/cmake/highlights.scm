; Commands

(normal_command (identifier) @function)
[(if) (elseif) (else) (endif) (foreach) (endforeach) (while) (endwhile) (function) (endfunction) (macro) (endmacro)
  (block) (endblock)] @keyword
((normal_command (identifier) @keyword)
  (#any-of-ignoring-case? @keyword "break" "continue" "return"))

; Arguments

((unquoted_argument) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
((unquoted_argument) @number
  (#match? @number "^[0-9]+([.][0-9]+)*([.][.][.][0-9]+([.][0-9]+)*)?$"))
((unquoted_argument) @keyword
  (#any-of-ignoring-case? @keyword "on" "off" "true" "false" "yes" "no"))

; The names that commands give to variables and functions.

((normal_command (identifier) @_command (argument_list . (argument (unquoted_argument) @variable)))
  (#any-of-ignoring-case? @_command "set" "unset" "option"))
((normal_command
  (identifier) @_command
  (argument_list . (argument) @_action . (argument (unquoted_argument) @variable)))
  (#any-of-ignoring-case? @_command "list")
  (#any-of? @_action "APPEND" "PREPEND" "INSERT" "REMOVE_ITEM" "REMOVE_DUPLICATES" "SORT" "LENGTH" "GET" "FILTER"))
(foreach_command (argument_list . (argument (unquoted_argument) @variable)))
(function_command (argument_list (argument (unquoted_argument) @parameter)))
(macro_command (argument_list (argument (unquoted_argument) @parameter)))
(function_command (argument_list . (argument (unquoted_argument) @function)))
(macro_command (argument_list . (argument (unquoted_argument) @function)))

; Values

[(quoted_argument) (bracket_argument)] @string
(escape_sequence) @escape
[(line_comment) (bracket_comment)] @comment

; Variables, in strings and out of them.
(variable_ref) @plain
(variable) @variable
(normal_var ["$" "{" "}"] @punctuation)
(env_var ["$" "{" "}"] @punctuation)
(cache_var ["$" "{" "}"] @punctuation)
["ENV" "CACHE"] @keyword

["(" ")"] @punctuation
