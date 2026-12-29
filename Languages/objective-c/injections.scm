; The parser leaves what a macro stands for as one piece of text.
(preproc_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "objc")
  (#set! injection.include-children))
(preproc_function_def
  value: (preproc_arg) @injection.content
  (#set! injection.language "objc")
  (#set! injection.include-children))
