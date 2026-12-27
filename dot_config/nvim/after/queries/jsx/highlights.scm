; extends

; Components, unlike HTML elements: <Button>, <Card.Root>. Both the
; javascript and tsx queries inherit this one.
(jsx_opening_element
  name: ((identifier) @tag.component
    (#lua-match? @tag.component "^%u")))

(jsx_closing_element
  name: ((identifier) @tag.component
    (#lua-match? @tag.component "^%u")))

(jsx_self_closing_element
  name: ((identifier) @tag.component
    (#lua-match? @tag.component "^%u")))

(jsx_opening_element
  name: (member_expression
    (identifier) @tag.component
    (property_identifier) @tag.component))

(jsx_closing_element
  name: (member_expression
    (identifier) @tag.component
    (property_identifier) @tag.component))

(jsx_self_closing_element
  name: (member_expression
    (identifier) @tag.component
    (property_identifier) @tag.component))
