[
  (identity_escape) (control_letter_escape) (character_class_escape) (control_escape) (unicode_character_escape)
  (decimal_escape) (backreference_escape) (named_group_backreference) (any_character)
  (start_assertion) (end_assertion) (boundary_assertion) (non_boundary_assertion) (posix_character_class)
] @escape
["|" "(" ")" "(?" "(?:" "(?<" "(?P<" "[" "]" "=" "!" "<"] @operator
(class_range "-" @operator)
(character_class "^" @operator)
[(zero_or_more) (one_or_more) (optional) (count_quantifier) (lazy)] @operator
(group_name) @property
