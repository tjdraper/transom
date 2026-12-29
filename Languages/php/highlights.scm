; Names, first, so that what they're used for goes over them.

(name) @constant
(namespace_name (name) @namespace)
(relative_name "namespace" @keyword)

; A variable's name is a node of its own inside it, so both have to be named.
(variable_name "$" @variable (name) @variable)
((variable_name "$" @keyword (name) @keyword) @_variable
  (#eq? @_variable "$this"))
(relative_scope) @keyword

; Types

(namespace_use_clause (name) @type)
(namespace_use_clause (qualified_name (name) @type))
(namespace_use_clause alias: (name) @type)
(namespace_use_group (namespace_use_clause (name) @type))
(namespace_use_clause type: "function" (qualified_name (name) @function))
(namespace_use_clause type: "function" (name) @function)
(namespace_use_clause type: "const" (qualified_name (name) @constant))
(namespace_use_clause type: "const" (name) @constant)

(class_declaration name: (name) @type)
(interface_declaration name: (name) @type)
(trait_declaration name: (name) @type)
(enum_declaration name: (name) @type)
(base_clause [(name) @type (qualified_name (name) @type)])
(class_interface_clause [(name) @type (qualified_name (name) @type)])
(use_declaration [(name) @type (qualified_name (name) @type)])
(named_type [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
((named_type (name) @keyword)
  (#any-of? @keyword "self" "static" "parent"))
(primitive_type) @keyword
(cast_type) @keyword
(object_creation_expression [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
(scoped_call_expression scope: [(name) @type (qualified_name (name) @type) (relative_name (name) @type)])
(scoped_property_access_expression scope: [(name) @type (qualified_name (name) @type)])
(class_constant_access_expression . [(name) @type (qualified_name (name) @type)])
(binary_expression operator: "instanceof" right: [(name) @type (qualified_name (name) @type)])

; Functions

(function_definition name: (name) @function)
(method_declaration name: (name) @function)
(function_call_expression
  function: [(name) @function (qualified_name (name) @function) (relative_name (name) @function)])
(scoped_call_expression name: (name) @function)
(member_call_expression name: (name) @function)
(nullsafe_member_call_expression name: (name) @function)

; Members

(property_element name: (variable_name "$" @property (name) @property))
(property_promotion_parameter name: (variable_name "$" @property (name) @property))
(member_access_expression name: (name) @property)
(nullsafe_member_access_expression name: (name) @property)
(scoped_property_access_expression name: (variable_name "$" @property (name) @property))
(simple_parameter name: (variable_name "$" @parameter (name) @parameter))
(variadic_parameter name: (variable_name "$" @parameter (name) @parameter))
(argument name: (name) @parameter)

; Attributes

(attribute_group ["#[" "]"] @annotation)
(attribute [(name) @annotation (qualified_name (name) @annotation)])

; Words

[
  "and" "as" "break" "case" "catch" "class" "clone" "const" "continue" "declare" "default" "do" "echo" "else"
  "elseif" "enddeclare" "endfor" "endforeach" "endif" "endswitch" "endwhile" "enum" "exit" "extends" "finally"
  "fn" "for" "foreach" "function" "global" "goto" "if" "implements" "include" "include_once" "instanceof"
  "insteadof" "interface" "match" "namespace" "new" "or" "print" "require" "require_once" "return" "switch"
  "throw" "trait" "try" "unset" "use" "while" "xor" "yield" "yield from"
  (abstract_modifier) (final_modifier) (readonly_modifier) (static_modifier) (visibility_modifier) (var_modifier)
] @keyword
(function_static_declaration "static" @keyword)
(array_creation_expression "array" @keyword)
(list_literal "list" @keyword)
[(boolean) (null)] @keyword

; Values

[(integer) (float)] @number
[(string) (encapsed_string) (heredoc) (nowdoc) (shell_command_expression)] @string
(escape_sequence) @escape
[(heredoc_start) (heredoc_end)] @keyword
"<<<" @operator
(comment) @comment

; What's put into a string is code again.
(encapsed_string (_ [(name) (variable_name)]) @plain
  (#not-match? @plain "^\\\\"))
(encapsed_string [(member_access_expression) (subscript_expression)] @plain)
(heredoc_body [(member_access_expression) (subscript_expression)] @plain)
(encapsed_string ["{" "}"] @punctuation)
(heredoc_body ["{" "}"] @punctuation)

; Marks

[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" ".=" "??=" "&=" "|=" "^=" "<<=" ">>="
  "+" "-" "*" "/" "%" "**" "." "==" "===" "!=" "!==" "<>" "<" ">" "<=" ">=" "<=>" "&&" "||" "!" "??" "?"
  "&" "|" "^" "~" "<<" ">>" "++" "--" "->" "?->" "=>" "::" "..." "@" "|>"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}" "\\"] @punctuation
(encapsed_string ["\""] @string)

[(php_tag) (php_end_tag)] @tag
