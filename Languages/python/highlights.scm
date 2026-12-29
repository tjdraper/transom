; Names, first, so that what they're used for goes over them.

(identifier) @variable
(attribute attribute: (identifier) @property)
(call function: (identifier) @function)
(call function: (attribute attribute: (identifier) @function))
(type (identifier) @type)

; Names that start with a capital are classes, and those all in capitals are constants.
((identifier) @type
  (#match? @type "^_*[A-Z]"))
((identifier) @constant
  (#match? @constant "^_*[A-Z][A-Z0-9_]+$"))

((identifier) @keyword
  (#any-of? @keyword
    "bool" "bytearray" "bytes" "complex" "dict" "float" "frozenset" "int" "list" "object" "set" "str" "tuple"))
((call function: (identifier) @keyword)
  (#eq? @keyword "type"))

; Imports

(import_statement name: (dotted_name (identifier) @namespace))
(import_statement name: (aliased_import name: (dotted_name (identifier) @namespace) alias: (identifier) @namespace))
(import_from_statement module_name: (dotted_name (identifier) @namespace))
(relative_import (dotted_name (identifier) @namespace))
(future_import_statement "__future__" @namespace)

; Members

(class_definition
  body: (block (expression_statement (assignment left: (identifier) @property)))
  (#not-match? @property "^_*[A-Z][A-Z0-9_]+$"))

; Declarations

(class_definition name: (identifier) @type)
(function_definition name: (identifier) @function)
(type_alias_statement left: (type (identifier) @type))

; Parameters

(parameters (identifier) @parameter)
(parameters [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(lambda_parameters (identifier) @parameter)
(lambda_parameters [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(typed_parameter . (identifier) @parameter)
(typed_parameter [(list_splat_pattern (identifier) @parameter) (dictionary_splat_pattern (identifier) @parameter)])
(default_parameter name: (identifier) @parameter)
(typed_default_parameter name: (identifier) @parameter)
(keyword_argument name: (identifier) @parameter)
(keyword_pattern . (identifier) @parameter)

((identifier) @keyword
  (#any-of? @keyword "self" "cls" "NotImplemented" "Ellipsis"))

; Decorators

(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (attribute object: (identifier) @annotation attribute: (identifier) @annotation))
(decorator (call function: (identifier) @annotation))
(decorator (call function: (attribute object: (identifier) @annotation attribute: (identifier) @annotation)))

; Values

[(true) (false) (none) (ellipsis)] @keyword
[(integer) (float)] @number
(string) @string
[(escape_sequence) (escape_interpolation)] @escape
(comment) @comment

; A string that stands alone documents what's around it.
(module (expression_statement (string) @comment))
(block (expression_statement (string) @comment))

; What's put into a string is code again.
(interpolation) @plain
(interpolation ["{" "}"] @punctuation)
(interpolation "=" @operator)
(type_conversion) @operator
(format_specifier) @string
(format_specifier (format_expression) @plain)
(format_expression ["{" "}"] @punctuation)

; Words

[
  "and" "as" "assert" "async" "await" "break" "case" "class" "continue" "def" "del" "elif" "else" "except" "exec"
  "finally" "for" "from" "global" "if" "import" "in" "is" "lambda" "match" "nonlocal" "not" "or" "pass" "print" "raise"
  "return" "try" "type" "while" "with" "yield" "is not" "not in"
] @keyword
((identifier) @keyword
  (#eq? @keyword "_"))
(case_pattern "_" @keyword)

; Marks

[
  "!=" "%" "%=" "&" "&=" "*" "**" "**=" "*=" "+" "+=" "-" "-=" "->" "." "/" "//" "//=" "/=" ":=" "<" "<<" "<<=" "<=" "<>"
  "=" "==" ">" ">=" ">>" ">>=" "@" "@=" "^" "^=" "|" "|=" "~"
] @operator
(decorator "@" @annotation)
(except_clause "*" @keyword)
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
(interpolation "=" @operator)
