; The script of a workflow's step, as in GitHub's and GitLab's.
((block_mapping_pair
  key: (flow_node) @_key
  value: (block_node (block_scalar) @injection.content))
  (#any-of? @_key "run" "script" "before_script" "after_script")
  (#set! injection.language "bash")
  (#set! injection.after-first-line)
  (#set! injection.include-children))
((block_mapping_pair
  key: (flow_node) @_key
  value: (block_node
    (block_sequence (block_sequence_item (block_node (block_scalar) @injection.content)))))
  (#any-of? @_key "script" "before_script" "after_script")
  (#set! injection.language "bash")
  (#set! injection.after-first-line)
  (#set! injection.include-children))
