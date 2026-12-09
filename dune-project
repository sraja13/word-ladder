(lang dune 3.24)

(name word_ladder)

(generate_opam_files true)

(source
 (github sraja13/word-ladder))

(authors "Kyle Li" "Sahana Raja")

(maintainers "Kyle Li" "Sahana Raja")

(package
 (name word_ladder)
 (allow_empty)
 (synopsis "A word ladder game in OCaml")
 (description
  "Turn one word into another, changing one letter at a time. Includes a general breadth-first search library and a Dream web server.")
 (depends
  (ocaml
   (>= 5.3))
  (dune
   (>= 3.24))
  (yojson
   (>= 3.0))
  ppx_deriving_yojson
  (dream
   (>= 1.0.0~alpha8))
  lwt
  lwt_ppx
  (ounit2 :with-test)
  (qcheck-core :with-test)
  (qcheck-ounit :with-test)
  (bisect_ppx_ng :with-test)))
