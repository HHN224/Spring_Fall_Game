extends RefCounted

## Single source of truth for the game's palette.
##
## The jam build kept four near-identical copies of these constants (one each in
## the art layer, the HUD, the lab HUD and the component base). Re-colouring the
## game meant editing all four and hoping they stayed in sync; now they live here
## and every layer reads them.
##
## Keep this file free of logic: it is imported by both the runtime and @tool
## scripts, so anything with side effects would run in the editor too.

# Interface chrome.
const BG := Color("0c141e")
const PANEL := Color("111f2b")
const LINE := Color("2a414e")
const WHITE := Color("e2f0ef")
const MUTED := Color("8fa9b3")

# Accents: mint = safe / player, amber = charge / danger.
const MINT := Color("7ef2ce")
const AMBER := Color("ffb476")

# Shaft materials.
const INK := Color("0a111b")
const STEEL := Color("263f4d")
const DEEP := Color("172a37")
const EDGE := Color("446475")
const PALE := Color("d9f7ed")

# Component materials.
const ICE := Color("8fd7ff")
const FILM := Color("8ff5d6")
