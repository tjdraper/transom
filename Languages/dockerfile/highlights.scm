; The signal has no node of its own, so it's whatever isn't the instruction's name.
(stopsignal_instruction) @constant

; Instructions

[
  "ADD" "ARG" "AS" "CMD" "COPY" "CROSS_BUILD" "ENTRYPOINT" "ENV" "EXPOSE" "FROM" "HEALTHCHECK" "LABEL" "MAINTAINER"
  "NONE" "ONBUILD" "RUN" "SHELL" "STOPSIGNAL" "USER" "VOLUME" "WORKDIR"
] @keyword

; A flag's name and value are one piece to the parser.
(param) @attribute
(mount_param ["--" "mount"] @attribute)
(mount_param_param) @string

; Images

[(image_name) (image_alias)] @type
[(image_tag) (image_digest)] @constant

; Settings

(env_pair name: (unquoted_string) @property)
(label_pair key: (_) @property)
(arg_instruction name: (unquoted_string) @property)

(env_pair value: (_) @string)
(label_pair value: (_) @string)
(arg_instruction default: (_) @string)
[(json_string) (double_quoted_string) (single_quoted_string)] @string
(label_pair key: (_) @property)
(escape_sequence) @escape
(expose_port) @number
["/tcp" "/udp"] @keyword

[(heredoc_marker) (heredoc_end)] @keyword
(heredoc_line) @string
(comment) @comment

; What's put into a string is code again.
(expansion) @variable

; Marks

["=" "@"] @operator
(image_digest "@" @constant)
["," ":" "[" "]" "{" "}"] @punctuation
(image_tag ":" @constant)
(expansion ["$" "{" "}"] @variable)
