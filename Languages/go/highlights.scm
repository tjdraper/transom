(identifier) @variable
((identifier) @constant
  (#match? @constant "^[A-Z][A-Z0-9_]+$"))
(field_identifier) @property
(type_identifier) @type
[(package_identifier) (label_name)] @namespace
(const_spec name: (identifier) @constant)
(keyed_element . (literal_element (identifier) @property))
(composite_literal
  type: (map_type)
  body: (literal_value (keyed_element . (literal_element (identifier) @variable))))

; Functions

(function_declaration name: (identifier) @function)
(method_declaration name: (field_identifier) @function)
(method_elem name: (field_identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (selector_expression field: (field_identifier) @function))
(short_var_declaration
  left: (expression_list . (identifier) @function .)
  right: (expression_list . (func_literal) .))

; Parameters

(parameter_declaration name: (identifier) @parameter)
(variadic_parameter_declaration name: (identifier) @parameter)
(type_parameter_declaration name: (identifier) @type)

; Built-in types, also where they're used to convert.

((type_identifier) @keyword
  (#any-of? @keyword
    "any" "bool" "byte" "comparable" "complex64" "complex128" "error" "float32" "float64" "int" "int8" "int16" "int32"
    "int64" "nil" "rune" "string" "uint" "uint8" "uint16" "uint32" "uint64" "uintptr"))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword
    "any" "bool" "byte" "complex64" "complex128" "error" "float32" "float64" "int" "int8" "int16" "int32" "int64" "rune"
    "string" "uint" "uint8" "uint16" "uint32" "uint64" "uintptr"))

; Values

[(true) (false) (nil) (iota)] @keyword
[(int_literal) (float_literal) (imaginary_literal)] @number
[(interpreted_string_literal) (raw_string_literal) (rune_literal)] @string
(escape_sequence) @escape
(comment) @comment
; Lines such as //go:build say something to the compiler.
((comment) @annotation
  (#match? @annotation "^//go:"))

; Words

[
  "break" "case" "chan" "const" "continue" "default" "defer" "else" "fallthrough" "for" "func" "go" "goto" "if" "import"
  "interface" "map" "package" "range" "return" "select" "struct" "switch" "type" "var"
] @keyword

; Marks

[
  "!" "!=" "%" "%=" "&" "&&" "&=" "&^" "&^=" "*" "*=" "+" "++" "+=" "-" "--" "-=" "." "..." "/" "/=" ":=" "<" "<-" "<<"
  "<<=" "<=" "=" "==" ">" ">=" ">>" ">>=" "^" "^=" "|" "|=" "||" "~"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
