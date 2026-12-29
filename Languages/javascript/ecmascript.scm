; What JavaScript and TypeScript have in common.

(identifier) @variable
[(property_identifier) (private_property_identifier)] @property
[(shorthand_property_identifier) (shorthand_property_identifier_pattern)] @variable
(statement_identifier) @namespace

; Names that start with a capital are classes, and those all in capitals are constants.
((identifier) @type
  (#match? @type "^[A-Z]"))
([(identifier) (shorthand_property_identifier) (shorthand_property_identifier_pattern)] @constant
  (#match? @constant "^[A-Z_][A-Z0-9_]+$"))

; Functions

(function_expression name: (identifier) @function)
(function_declaration name: (identifier) @function)
(generator_function name: (identifier) @function)
(generator_function_declaration name: (identifier) @function)
(method_definition name: [(property_identifier) (private_property_identifier)] @function)
((method_definition name: (property_identifier) @keyword)
  (#eq? @keyword "constructor"))
(pair
  key: (property_identifier) @function
  value: [(function_expression) (arrow_function)])
(variable_declarator
  name: (identifier) @function
  value: [(function_expression) (arrow_function)])
(assignment_expression
  left: [(identifier) @function (member_expression property: (property_identifier) @function)]
  right: [(function_expression) (arrow_function)])
(call_expression function: (identifier) @function)
(call_expression function: (member_expression property: [(property_identifier) (private_property_identifier)] @function))
(new_expression constructor: (identifier) @type)
(new_expression constructor: (member_expression property: (property_identifier) @type))

; Parameters

(arrow_function parameter: (identifier) @parameter)
(catch_clause parameter: (identifier) @parameter)

; Values

[(this) (super)] @keyword
[(true) (false) (null) (undefined)] @keyword
(number) @number
((identifier) @number
  (#any-of? @number "NaN" "Infinity"))
[(string) (template_string)] @string
(escape_sequence) @escape
(regex) @string
(regex_flags) @keyword
[(comment) (html_comment)] @comment
(hash_bang_line) @comment

; What's put into a string is code again.
(template_substitution) @plain
(template_substitution ["${" "}"] @punctuation)

; Decorators

(decorator "@" @annotation)
(decorator (identifier) @annotation)
(decorator (call_expression function: (identifier) @annotation))
(decorator (member_expression property: (property_identifier) @annotation))
(decorator (call_expression function: (member_expression property: (property_identifier) @annotation)))

; Words

[
  "as" "async" "await" "break" "case" "catch" "class" "const" "continue" "debugger" "default" "delete" "do" "else"
  "export" "extends" "finally" "for" "from" "function" "get" "if" "import" "in" "instanceof" "let" "new" "of"
  "return" "set" "static" "switch" "target" "throw" "try" "typeof" "var" "void" "while" "with" "yield"
] @keyword
(import) @keyword
(meta_property) @keyword

; Marks

[
  "=" "+=" "-=" "*=" "/=" "%=" "**=" "&=" "|=" "^=" "<<=" ">>=" ">>>=" "&&=" "||=" "??="
  "+" "-" "*" "/" "%" "**" "++" "--" "==" "===" "!=" "!==" "<" ">" "<=" ">=" "&&" "||" "!" "??"
  "&" "|" "^" "~" "<<" ">>" ">>>" "=>" "..." "?" "." (optional_chain)
] @operator
["," ";" ":" "(" ")" "[" "]" "{" "}"] @punctuation
