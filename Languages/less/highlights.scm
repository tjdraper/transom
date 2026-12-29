; include ../css/common.scm

[(variable) (interpolated_variable) (expand_variable) (property_variable)] @variable
(interpolated_variable ["@{" "${" "}"] @punctuation)
(interpolated_variable (variable_name) @variable)
(suffix) @type

; Mixins

(mixin_def name: (class_selector (class_name) @function))
(mixin_def name: (id_selector (id_name) @namespace))
(mixin name: (class_selector (class_name) @function))
(mixin name: (id_selector (id_name) @function))
(mixin name: (variable) @function)
(mixin namespace: (class_selector (class_name) @namespace))
(mixin namespace: (id_selector (id_name) @namespace))
(mixin_value name: (class_selector (class_name) @function))
(mixin_value name: (id_selector (id_name) @function))
(mixin_value namespace: (class_selector (class_name) @namespace))
(mixin_value namespace: (id_selector (id_name) @namespace))
(params (variable) @parameter)
(keyword_param var: (variable) @parameter)
(variadic_param (variable) @parameter)
(keyword_argument var: (variable) @parameter)

; Words

["@plugin" "when" "from" "to" "true" "false" ":extend("] @keyword
(keyword) @keyword
(import_option) @constant
; The `all` of `:extend(.card all)`.
(extend_statement (descendant_selector descendant: (tag_name) @keyword)
  (#eq? @keyword "all"))

["%" "..." "=<" "./" "+_"] @operator
(escaped_value "~" @string)
(javascript_value) @string
(permissive_value) @plain
; The same where it's part of a selector, which the parser reads as a pseudo-class.
((pseudo_class_selector name: (class_name) @keyword)
  (#eq? @keyword "extend"))
((pseudo_class_selector
  name: (class_name) @_name
  args: (arguments (descendant_selector descendant: (tag_name) @keyword)))
  (#eq? @_name "extend")
  (#eq? @keyword "all"))
