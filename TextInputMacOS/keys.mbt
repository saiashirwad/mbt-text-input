///|
/// ⌘C and ⌘V as keyboard events.
pub(all) struct MacKeys {}

///|
/// The C and V keys of an ANSI keyboard (`kVK_ANSI_C`, `kVK_ANSI_V`).
let key_c : UInt16 = 8

///|
let key_v : UInt16 = 9

///|
/// Press and release `key` with ⌘ alone. Both events are made before either is
/// posted, so `false` means nothing was sent.
fn command(key : UInt16) -> Bool {
  try {
    let source = @CoreGraphics.cg_event_source_create(
      @CoreGraphics.CGEventSourceStateID::combined_session_state(),
    )
    let event = fn(down : Bool) raise {
      @CoreGraphics.cg_event_create_keyboard_event(
        source.map(s => s.raw()),
        key,
        down,
      )
    }
    guard (event(true), event(false)) is (Some(down), Some(up)) else {
      return false
    }
    for e in [down, up] {
      @CoreGraphics.cg_event_set_flags(
        Some(e.raw()),
        @CoreGraphics.CGEventFlags::mask_command(),
      )
    }
    for e in [down, up] {
      @CoreGraphics.cg_event_post(
        @CoreGraphics.CGEventTapLocation::annotated_session_event_tap(),
        Some(e.raw()),
      )
    }
    true
  } catch {
    _ => false
  }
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
