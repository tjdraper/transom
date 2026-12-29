; include ../javascript/ecmascript.scm

(type_identifier) @type
(predefined_type) @keyword
(nested_type_identifier module: (identifier) @namespace)

(required_parameter pattern: (identifier) @parameter)
(optional_parameter pattern: (identifier) @parameter)

; Objects. One that starts with a small letter is a group of properties, such as anchors.

(ui_object_definition type_name: (identifier) @type)
(ui_object_definition type_name: (nested_identifier (identifier) @type))
(ui_object_definition type_name: (nested_identifier object: (_) @namespace))
((ui_object_definition type_name: (identifier) @property)
  (#match? @property "^[a-z]"))
(ui_object_definition_binding type_name: (identifier) @type)
(ui_inline_component name: (identifier) @type)
(enum_declaration name: (identifier) @type)
(enum_body name: (identifier) @constant)
(enum_assignment name: (identifier) @constant)

; Properties

(ui_binding name: (identifier) @property)
(ui_binding name: (nested_identifier (identifier) @property))
(ui_binding name: (nested_identifier (nested_identifier (identifier) @property)))
(ui_object_definition_binding name: (identifier) @property)
(ui_object_definition_binding name: (nested_identifier (identifier) @property))
; The object a property is attached by, such as Layout.
((ui_binding name: (nested_identifier . (identifier) @type))
  (#match? @type "^[A-Z]"))
(ui_property name: (identifier) @property)
(ui_required name: (identifier) @property)

(ui_signal name: (identifier) @function)
(ui_signal_parameter name: (identifier) @parameter)

; Value types that are part of the language.
((type_identifier) @keyword
  (#any-of? @keyword "alias" "bool" "double" "int" "list" "real" "string" "url" "var" "variant"))

; Enum values, such as Text.AlignRight
((member_expression object: (identifier) @_object property: (property_identifier) @constant)
  (#match? @_object "^[A-Z]")
  (#match? @constant "^[A-Z]"))

; Imports and pragmas

(ui_import source: (identifier) @namespace)
(ui_import source: (nested_identifier (identifier) @namespace))
(ui_import source: (nested_identifier (nested_identifier (identifier) @namespace)))
(ui_import alias: (identifier) @namespace)
(ui_version_specifier (number) @number)
(ui_pragma name: (identifier) @annotation)
(ui_pragma value: (identifier) @constant)

(ui_annotation "@" @annotation)
(ui_annotation type_name: (identifier) @annotation)

[
  "component" "default" "enum" "final" "on" "override" "pragma" "property" "readonly" "required" "signal" "virtual"
] @keyword
(ui_list_property_type ["<" ">"] @punctuation)
