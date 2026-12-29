; include ../c/cfamily.scm

; Scopes. A capital means a class, and anything else a namespace.

(namespace_identifier) @namespace
((namespace_identifier) @type
  (#match? @type "^[A-Z]"))
(namespace_definition name: (namespace_identifier) @namespace)
(namespace_definition name: (nested_namespace_specifier (namespace_identifier) @namespace))
(using_declaration "namespace" (identifier) @namespace)
(using_declaration "namespace" (qualified_identifier name: (identifier) @namespace))
(module_name (identifier) @namespace)

; Color::Red, as an enum's case looks
((qualified_identifier
  scope: (namespace_identifier) @_scope
  name: (identifier) @constant)
  (#match? @_scope "^[A-Z]")
  (#match? @constant "^[A-Z]"))

; Types

(auto) @keyword
(this) @keyword
(concept_definition name: (identifier) @type)
; template <Shape T> reads as a value of the type Shape.
(template_parameter_list
  (parameter_declaration type: (type_identifier) declarator: (identifier) @type))

; Functions

(call_expression function: (qualified_identifier name: (identifier) @function))
(call_expression function: (qualified_identifier name: (qualified_identifier name: (identifier) @function)))
(function_declarator declarator: (qualified_identifier name: (identifier) @function))
(function_declarator
  declarator: (qualified_identifier name: (qualified_identifier name: (identifier) @function)))
(function_declarator declarator: (field_identifier) @function)
(template_function name: (identifier) @function)
(template_method name: (field_identifier) @function)
(destructor_name (identifier) @function)
(operator_name) @function
(operator_name (identifier) @function)

; Parameters

(parameter_declaration declarator: (reference_declarator (identifier) @parameter))
(optional_parameter_declaration declarator: (identifier) @parameter)
(optional_parameter_declaration declarator: (reference_declarator (identifier) @parameter))
(optional_parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(variadic_parameter_declaration declarator: (variadic_declarator (identifier) @parameter))
(variadic_parameter_declaration
  declarator: (reference_declarator (variadic_declarator (identifier) @parameter)))

; Attributes

(attribute namespace: (identifier) @annotation)
["[[" "]]"] @annotation

; Words

[
  "__except" "__leave" "and" "and_eq" "bitand" "bitor" "catch" "class" "co_await" "co_return" "co_yield" "compl"
  "concept" "consteval" "constinit" "decltype" "delete" "explicit" "export" "final" "friend" "import" "module"
  "mutable" "namespace" "new" "noexcept" "not" "not_eq" "operator" "or" "or_eq" "override" "private" "protected"
  "public" "requires" "static_assert" "template" "throw" "try" "typename" "using" "virtual" "xor" "xor_eq"
] @keyword

; Values

(raw_string_literal) @string
(user_defined_literal (number_literal)) @number
(user_defined_literal [(string_literal) (raw_string_literal) (char_literal)]) @string

; Marks

["<=>" "->*" ".*"] @operator
(template_argument_list ["<" ">"] @punctuation)
(template_parameter_list ["<" ">"] @punctuation)
