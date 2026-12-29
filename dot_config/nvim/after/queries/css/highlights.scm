; extends

; What VS Code's CSS grammar tells apart and the parser's own query doesn't. The
; colors are the @….css groups in colors/palette.lua. Svelte's <style> uses this too.

; Values. The parser can't tell a keyword (flex) from a name of your own (MyFont).
(plain_value) @constant.builtin

(keyword_query) @constant.builtin

; Other at-rules hold names: @apply px-4, @utility btn, @container sidebar
(at_rule
  (keyword_query) @variable)

(at_rule
  (ERROR
    (keyword_query) @variable))

(postcss_statement
  (plain_value) @variable)

(attribute_selector
  (plain_value) @string)

(escape_sequence) @string.escape

(color_value) @constant.builtin

(color_value
  "#" @constant.builtin)

(unit) @keyword.unit

(declaration
  ":" @operator)

(feature_query
  ":" @operator)

; Custom properties: where they are set, and where var() uses them
((property_name) @variable.definition
  (#lua-match? @variable.definition "^%-%-"))

((plain_value) @variable.argument
  (#lua-match? @variable.argument "^%-%-"))

((property_name) @property.vendor
  (#lua-match? @property.vendor "^%-%a"))

; Selectors
(class_selector
  "." @punctuation.selector)

(id_selector
  "#" @punctuation.selector)

(pseudo_class_selector
  ":" @punctuation.pseudo)

(pseudo_element_selector
  "::" @punctuation.pseudo)

(pseudo_element_selector
  "::"
  (tag_name) @type)

(pseudo_class_selector
  (arguments
    [
      "("
      ")"
    ] @punctuation.pseudo))

; :nth-child(odd), (2n + 1)
((pseudo_class_selector
  (class_name) @_class
  (arguments
    [
      (plain_value)
      (tag_name)
    ] @number))
  (#lua-match? @_class "^nth%-"))

[
  (nesting_selector)
  (universal_selector)
] @tag

(universal_selector
  "*" @tag)

; Names
(keyframes_name) @variable.parameter

((at_rule
  (at_keyword) @_rule
  (keyword_query) @variable.parameter)
  (#eq? @_rule "@layer"))

((call_expression
  (function_name) @_function
  (arguments
    (plain_value) @variable.parameter))
  (#eq? @_function "url"))

; Steps of an animation: from, 50%, to
(keyframe_block
  [
    (from)
    (to)
  ] @variable)

(keyframe_block
  (integer_value) @variable
  (#set! priority 101))

(keyframe_block
  (integer_value
    (unit) @variable)
  (#set! priority 101))
