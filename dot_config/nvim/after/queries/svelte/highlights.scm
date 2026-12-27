; extends

; Components, unlike HTML elements: <Button>, <Card.Root>, <item.icon>
((tag_name) @tag.component
  (#lua-match? @tag.component "^%u"))

((tag_name) @tag.component
  (#lua-match? @tag.component "%."))
