; What's put into a string is code again. It comes first, so that a name that is all of it keeps its style.

(interpolated_expression) @plain

; Words, early, since many of them can also be names.

[
  "actor" "any" "as" "as!" "as?" "associatedtype" "async" "await" "borrowing" "break" "case" "class" "consume"
  "consuming" "continue" "convenience" "copy" "deinit" "didSet" "discard" "distributed" "do" "dynamic" "each"
  "enum" "extension" "fallthrough" "false" "fileprivate" "final" "for" "func" "get" "guard" "if" "import" "in"
  "indirect" "infix" "init" "inout" "internal" "is" "isolated" "lazy" "let" "macro" "mutating" "nonisolated"
  "nonmutating" "nonsending" "of" "open" "operator" "optional" "override" "package" "postfix" "precedencegroup"
  "prefix" "private" "protocol" "public" "repeat" "required" "return" "self" "sending" "set" "some" "static"
  "struct" "subscript" "switch" "true" "try" "typealias" "unowned" "unowned(safe)" "unowned(unsafe)" "unsafe" "var"
  "weak" "while" "willSet" "yield" "_modify" "Protocol" "Type"
  (visibility_modifier) (member_modifier) (function_modifier) (property_modifier) (parameter_modifier)
  (inheritance_modifier) (property_behavior_modifier) (mutation_modifier) (ownership_modifier)
  (throws) (throws_clause) (where_keyword) (default_keyword) (catch_keyword) (throw_keyword) (try_operator)
  (as_operator) (else) (getter_specifier) (setter_specifier) (modify_specifier)
  (self_expression) (super_expression) (nil_literal) (boolean_literal) (wildcard_pattern)
] @keyword

; Names

(simple_identifier) @variable
((simple_identifier) @keyword
  (#any-of? @keyword "self" "_" "fallthrough"))
((simple_identifier) @parameter
  (#match? @parameter "^\\$[0-9]+$"))
(type_identifier) @type
((type_identifier) @keyword
  (#any-of? @keyword "Any" "Self"))
(statement_label) @namespace
(control_transfer_statement ["break" "continue"] result: (simple_identifier) @namespace)

; Members

(class_body (property_declaration name: (pattern bound_identifier: (simple_identifier) @property)))
(enum_class_body (property_declaration name: (pattern bound_identifier: (simple_identifier) @property)))
(protocol_property_declaration name: (pattern bound_identifier: (simple_identifier) @property))
(navigation_suffix suffix: (simple_identifier) @property)
(tuple_type_item name: (simple_identifier) @property)
(tuple_expression name: (simple_identifier) @property)

; Functions

(function_declaration name: (simple_identifier) @function)
(protocol_function_declaration name: (simple_identifier) @function)
(macro_declaration (simple_identifier) @function)
(call_expression . (simple_identifier) @function)
(call_expression . (navigation_expression suffix: (navigation_suffix suffix: (simple_identifier) @function)))
(call_expression . (prefix_expression operation: "." target: (simple_identifier) @function))

; A capital means a type, and all capitals a constant.

((simple_identifier) @type
  (#match? @type "^[A-Z]"))
((simple_identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))

(import_declaration (identifier (simple_identifier) @namespace))
(import_declaration
  ["class" "enum" "protocol" "struct" "typealias"]
  (identifier (simple_identifier) @type .))

; Enum cases, and other values named after a dot

(enum_entry name: (simple_identifier) @constant)
(prefix_expression operation: "." target: (simple_identifier) @constant)
(pattern "." . (simple_identifier) @constant)
(switch_pattern
  (pattern (navigation_expression suffix: (navigation_suffix suffix: (simple_identifier) @constant))))
(if_statement "." . (simple_identifier) @constant)
(guard_statement "." . (simple_identifier) @constant)
; PriceError.self
(pattern (user_type) "." (simple_identifier) @keyword
  (#eq? @keyword "self"))

; Parameters and argument names

(parameter external_name: (simple_identifier) @parameter)
(parameter name: (simple_identifier) @parameter)
(lambda_parameter external_name: (simple_identifier) @parameter)
(lambda_parameter name: (simple_identifier) @parameter)
(value_argument_label (simple_identifier) @parameter)
(enum_type_parameters (simple_identifier) @parameter)
(pattern (simple_identifier) @parameter . ":")
(call_suffix name: (simple_identifier) @parameter)
; Attributes, macros, and what the compiler reads

(attribute "@" @annotation)
(attribute (user_type (type_identifier) @annotation))
["@autoclosure" "@escaping"] @annotation
(macro_invocation "#" @annotation . (simple_identifier) @annotation)
[(diagnostic) (special_literal) (playground_literal) (external_macro_definition)] @annotation
["#if" "#elseif" "#else" "#endif"] @annotation
(directive ["arch" "canImport" "compiler" "hasAttribute" "hasFeature" "os" "swift" "targetEnvironment"] @annotation)
(directive (simple_identifier) @constant)
(availability_condition ["#" "available" "unavailable"] @annotation)
(availability_condition (identifier (simple_identifier) @constant))

; Values

[(integer_literal) (hex_literal) (oct_literal) (bin_literal) (real_literal)] @number
[(line_string_literal) (multi_line_string_literal) (raw_string_literal) (regex_literal)] @string
(str_escaped_char) @escape
[(comment) (multiline_comment) (shebang_line)] @comment

["\\(" (raw_str_interpolation_start)] @punctuation
(line_string_literal ")" @punctuation)
(multi_line_string_literal ")" @punctuation)
(raw_str_interpolation ")" @punctuation)

; Marks

[
  "!" "!=" "!==" "%" "%=" "&" "&&" "*" "*=" "+" "++" "+=" "-" "--" "-=" "->" "." "..." "..<" "/" "/=" "<" "<<"
  "<=" "=" "==" "===" ">" ">=" ">>" "?" "??" "^" "|" "||" "~"
  (bang) (custom_operator)
] @operator
; An escape in a string also starts with one.
(key_path_expression "\\" @operator)
["," ";" ":" "(" ")" "[" "]" "{" "}" "^{"] @punctuation
(type_arguments ["<" ">"] @punctuation)
(type_parameters ["<" ">"] @punctuation)
