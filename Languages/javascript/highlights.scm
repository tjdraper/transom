; include ecmascript.scm
; include jsx.scm

(formal_parameters (identifier) @parameter)
(formal_parameters (assignment_pattern left: (identifier) @parameter))
(formal_parameters (rest_pattern (identifier) @parameter))
(formal_parameters (object_pattern (shorthand_property_identifier_pattern) @parameter))
(formal_parameters (object_pattern (object_assignment_pattern left: (shorthand_property_identifier_pattern) @parameter)))
(formal_parameters (object_pattern (rest_pattern (identifier) @parameter)))
(formal_parameters (object_pattern (pair_pattern value: (identifier) @parameter)))
(formal_parameters (array_pattern (identifier) @parameter))
["using" "meta"] @keyword
