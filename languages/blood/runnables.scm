; Run individual Blood test or prop block
((test_item
  name: (string
    (string_content) @name @BLOOD_TEST_NAME)) @run
  (#set! tag blood-test))

; Run Blood entry point (`fn main` or `fn pkg.main`)
((fn_item
  (identifier) @_name) @run
  (#eq? @_name "main")
  (#set! tag blood-run))
