; extends

; Imported components, classes and types, where they are imported. The parser's
; own queries take any capitalized name for a type. All-caps ones stay constants.
; javascript, typescript and tsx inherit this one, and svelte's scripts with them.
(import_clause
  ((identifier) @variable.import
    (#lua-match? @variable.import "^%u.*%l")))

(import_specifier
  ((identifier) @variable.import
    (#lua-match? @variable.import "^%u.*%l")))

(namespace_import
  (identifier) @variable.import)
