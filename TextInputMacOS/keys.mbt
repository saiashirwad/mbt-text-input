///|
/// ⌘C and ⌘V as keyboard events.
pub(all) struct MacKeys {}

///|
/// The C and V keys of an ANSI keyboard (`kVK_ANSI_C`, `kVK_ANSI_V`).
let key_c : UInt16 = 8

///|
let key_v : UInt16 = 9

///|
fn command(key : UInt16) -> Bool {
  @CoreGraphics.cg_post_key_combo(
    key,
    @CoreGraphics.CGEventFlags::mask_command(),
  )
}

///|
pub impl @TextInput.Keys for MacKeys with fn modifiers_held(_self) {
  let held = @CoreGraphics.cg_held_modifiers()
  held.contains(@CoreGraphics.CGEventFlags::mask_control()) ||
  held.contains(@CoreGraphics.CGEventFlags::mask_alternate()) ||
  held.contains(@CoreGraphics.CGEventFlags::mask_shift())
}

///|
pub impl @TextInput.Keys for MacKeys with fn copy(_self) {
  command(key_c)
}

///|
pub impl @TextInput.Keys for MacKeys with fn paste(_self) {
  command(key_v)
}
