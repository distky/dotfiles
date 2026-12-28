; extends

; The colors dockerls gives a Dockerfile, for where it can't: the examples in its
; own hover, and a file before it has attached.
(image_name) @type

(image_alias) @module

[
  (path)
  (expose_port)
  (json_string_array)
  (stopsignal_instruction)
  (maintainer_instruction)
] @variable.parameter

(json_string) @string

(param) @variable.parameter

(param
  "=" @operator)

(env_pair
  "=" @operator)

(arg_instruction
  "=" @operator)

(label_pair
  "=" @variable.parameter)

(label_pair
  key: (_) @variable.parameter)

(label_pair
  value: (unquoted_string) @variable.parameter)

(env_pair
  value: (unquoted_string) @variable.parameter)

(arg_instruction
  default: (unquoted_string) @variable.parameter)

(user_instruction
  (unquoted_string) @variable.parameter)

; It has one color for a whole shell command. Those with variables, strings or
; comments keep bash's, or they would lose them in the file too.
((shell_command) @variable.parameter
  (#not-lua-match? @variable.parameter "[$\"'#`]")
  (#set! priority 105))

((line_continuation) @function.macro
  (#set! priority 106))

; These take in their keyword, so it comes last
[
  "STOPSIGNAL"
  "MAINTAINER"
] @keyword

(healthcheck_instruction
  "NONE" @keyword)
