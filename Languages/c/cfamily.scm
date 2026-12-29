; What C, C++, and Objective-C have in common.

(identifier) @variable
(field_identifier) @property
(statement_identifier) @namespace
((identifier) @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))

; Types

(type_identifier) @type
(primitive_type) @keyword
(enumerator name: (identifier) @constant)

; Functions

(function_declarator declarator: (identifier) @function)
(call_expression function: (identifier) @function)
(call_expression function: (field_expression field: (field_identifier) @function))
((call_expression function: (identifier) @keyword)
  (#any-of? @keyword "_Static_assert" "static_assert"))

; Parameters

(parameter_declaration declarator: (identifier) @parameter)
(parameter_declaration declarator: (pointer_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (pointer_declarator declarator: (identifier) @parameter)))
(parameter_declaration declarator: (array_declarator declarator: (identifier) @parameter))
(parameter_declaration
  declarator: (pointer_declarator declarator: (array_declarator declarator: (identifier) @parameter)))
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (pointer_declarator declarator: (identifier) @parameter))))

; The preprocessor

[
  "#include" "#define" "#if" "#ifdef" "#ifndef" "#elif" "#elifdef" "#elifndef" "#else" "#endif" "defined"
  (preproc_directive)
] @annotation
(preproc_call argument: (preproc_arg) @annotation)
(preproc_def name: (identifier) @function)
(preproc_function_def name: (identifier) @function)
(preproc_ifdef name: (identifier) @function)
(preproc_defined (identifier) @function)
((preproc_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_function_def name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_ifdef name: (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
((preproc_defined (identifier) @constant)
  (#match? @constant "^[A-Z_][A-Z0-9_]*$"))
(preproc_params (identifier) @parameter)
(system_lib_string) @string

; Attributes

["__attribute__" "__attribute" "__declspec"] @annotation
(attribute name: (identifier) @annotation)
(attribute prefix: (identifier) @annotation)
(attribute_specifier (argument_list (identifier) @annotation))
(attribute_specifier (argument_list (call_expression function: (identifier) @annotation)))
(attribute_specifier (argument_list (call_expression arguments: (argument_list (identifier) @annotation))))
(ms_declspec_modifier (identifier) @annotation)

; Words

[
  "break" "case" "const" "continue" "default" "do" "else" "enum" "extern" "for" "goto" "if" "inline" "register"
  "restrict" "return" "sizeof" "static" "struct" "switch" "typedef" "union" "volatile" "while"
  "alignas" "alignof" "constexpr" "noreturn" "offsetof" "thread_local" "long" "short" "signed" "unsigned"
  "_Alignas" "_Alignof" "_Atomic" "_Generic" "_Nonnull" "_Noreturn" "_alignof" "__alignof" "__alignof__" "_unaligned"
  "asm" "__asm" "__asm__" "__based" "__cdecl" "__clrcall" "__extension__" "__fastcall" "__finally"
  "__forceinline" "__inline" "__inline__" "__restrict__" "__stdcall" "__thiscall" "__thread" "__try" "__unaligned"
  "__vectorcall" "__volatile__"
] @keyword
[(true) (false) (null)] @keyword

; Values

(number_literal) @number
[(string_literal) (char_literal)] @string
(escape_sequence) @escape
(comment) @comment

; Marks

[
  "=" "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>=" "+" "-" "*" "/" "%" "++" "--" "==" "!=" "<" ">" "<="
  ">=" "&&" "||" "!" "&" "|" "^" "~" "<<" ">>" "?" "." "->" "..." "::"
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
