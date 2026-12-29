; include ../c/cfamily.scm

; Classes and protocols

(class_declaration (identifier) @type)
(class_interface "@interface" . (identifier) @type)
(class_interface superclass: (identifier) @type)
(class_interface category: (identifier) @namespace)
(class_implementation "@implementation" . (identifier) @type)
(class_implementation superclass: (identifier) @type)
(class_implementation category: (identifier) @namespace)
(protocol_declaration "@protocol" . (identifier) @type)
(protocol_forward_declaration (identifier) @type)
(protocol_reference_list (identifier) @type)
(module_import path: (identifier) @namespace)
((type_identifier) @keyword
  (#eq? @keyword "instancetype"))

; A capital before a dot or as a receiver is a class.
((field_expression argument: (identifier) @type)
  (#match? @type "^[A-Z]+[a-z]"))
((message_expression receiver: (identifier) @type)
  (#match? @type "^[A-Z]+[a-z]"))

; Methods, whose names come in parts

(method_declaration (identifier) @function)
(method_definition (identifier) @function)
(method_parameter (identifier) @parameter)
(message_expression method: (identifier) @function)
; A selector with colons has no nodes for its parts.
(selector_expression) @function
((method_declaration (identifier) @annotation)
  (#match? @annotation "^[A-Z0-9]+_[A-Z0-9_]+$"))

; Properties and instance variables

(struct_declarator (identifier) @property)
(struct_declarator (pointer_declarator declarator: (identifier) @property))
(struct_declarator
  (function_declarator
    declarator: (parenthesized_declarator (block_pointer_declarator declarator: (identifier) @property))))
(property_implementation (identifier) @property)
(property_attribute (identifier) @keyword)
(property_attribute "=" . (identifier) @function)

; A block's type is named as a variable or a parameter is.
(parameter_declaration
  declarator: (function_declarator
    declarator: (parenthesized_declarator (block_pointer_declarator declarator: (identifier) @parameter))))

; Attributes

(availability_attribute_specifier) @annotation
([(identifier) (type_identifier)] @annotation
  (#any-of? @annotation "IBOutlet" "IBAction" "IBInspectable" "IB_DESIGNABLE"))

; The parser can't read NS_ENUM, or a macro that stands alone before a declaration. These keep what's around
; them looking right.
((identifier) @keyword
  (#eq? @keyword "typedef"))
([(identifier) (type_identifier)] @annotation
  (#any-of? @annotation "NS_ASSUME_NONNULL_BEGIN" "NS_ASSUME_NONNULL_END"))

; Words

(preproc_undef name: (identifier) @constant)
["#import" "#undef"] @annotation
[
  "@autoreleasepool" "@available" "@catch" "@compatibility_alias" "@defs" "@dynamic" "@encode" "@end" "@finally"
  "@implementation" "@import" "@interface" "@optional" "@package" "@private" "@property" "@protected" "@protocol"
  "@public" "@required" "@selector" "@synchronized" "@synthesize" "@throw" "@try" "__builtin_available"
  "auto" "in" "typeof" "__typeof" "__typeof__" "va_arg" "__catch" "__const" "__real" "__imag" "_Complex" "__complex"
  "bycopy" "byref" "inout" "oneway" "out" "nullable" "nothrow" "__autoreleasing" "__block" "__bridge"
  "__bridge_retained" "__bridge_transfer" "__contravariant" "__covariant" "__kindof" "__nonnull" "__nullable"
  "_Null_unspecified" "_Nullable" "_Nullable_result" "__strong" "__unsafe_unretained" "__unused" "__weak"
  "BOOL" "IMP" "SEL" "Class" "id"
] @keyword
(class_declaration ["@" "class"] @keyword)
((identifier) @keyword
  (#any-of? @keyword "self" "super" "YES" "NO" "nil" "Nil"))
(platform) @constant
(available_expression (identifier) @constant)

; Values

(version) @number
; @42, @YES, and @(…) make objects.
(at_expression "@" @operator)
(at_expression "@" @number (number_literal))
(at_expression "@" @string (char_literal))
(at_expression "@" @keyword (identifier) @_name
  (#any-of? @_name "YES" "NO"))
; @protocol(…) reads as a call of a function.
(at_expression
  "@" @keyword
  (call_expression function: (identifier) @keyword @_name arguments: (argument_list (identifier) @type))
  (#eq? @_name "protocol"))
(array_literal "@" @punctuation)
(dictionary_literal "@" @punctuation)

"^" @operator
(parameterized_arguments ["<" ">"] @punctuation)
(protocol_reference_list ["<" ">"] @punctuation)
