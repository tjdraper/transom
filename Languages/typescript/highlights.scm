; include ../javascript/ecmascript.scm

(type_identifier) @type
[(predefined_type) (this_type)] @keyword
(nested_type_identifier module: (identifier) @namespace)
(nested_identifier [(identifier) (property_identifier)] @namespace)
(internal_module name: (identifier) @namespace)
(module name: (identifier) @namespace)
(enum_declaration name: (identifier) @type)
(enum_body name: (property_identifier) @constant)
(enum_assignment name: (property_identifier) @constant)
(abstract_class_declaration name: (type_identifier) @type)

(function_signature name: (identifier) @function)
(method_signature name: (property_identifier) @function)
(abstract_method_signature name: (property_identifier) @function)
(public_field_definition
  name: [(property_identifier) (private_property_identifier)] @function
  value: [(function_expression) (arrow_function)])
(property_signature
  name: (property_identifier) @function
  type: (type_annotation (function_type)))

(required_parameter pattern: (identifier) @parameter)
(required_parameter pattern: (this) @keyword)
(required_parameter pattern: (rest_pattern (identifier) @parameter))
(required_parameter pattern: (object_pattern (shorthand_property_identifier_pattern) @parameter))
(required_parameter
  pattern: (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(required_parameter pattern: (object_pattern (rest_pattern (identifier) @parameter)))
(required_parameter pattern: (object_pattern (pair_pattern value: (identifier) @parameter)))
(required_parameter pattern: (array_pattern (identifier) @parameter))
(optional_parameter pattern: (identifier) @parameter)
(index_signature name: (identifier) @parameter)
(type_predicate name: (identifier) @parameter)

(template_literal_type) @string
(template_type) @plain
(template_type ["${" "}"] @punctuation)

[
  "abstract" "accessor" "asserts" "declare" "enum" "global" "implements" "infer" "interface" "is" "keyof" "module"
  "namespace" "override" "private" "protected" "public" "readonly" "require" "satisfies" "type" "unique symbol"
] @keyword
(type_arguments ["<" ">"] @punctuation)
(type_parameters ["<" ">"] @punctuation)
["?:" "-?:" "+?:"] @operator
