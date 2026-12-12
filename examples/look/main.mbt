///|
/// Describe what has the keyboard focus, without changing or printing any of
/// its text. Read-only: no key, no clipboard, no focus change.
fn main {
  let context : &@TextInput.FocusContext = @TextInputMacOS.MacFocus::new()
  let first = context.focus()
  let again = context.focus()
  println(
    "app \{first.target.pid}, field \{@debug.to_string(first.target.field)}",
  )
  println("kind \{@debug.to_string(first.kind)}")
  println("still the same: \{first.target.holds(again.target)}")
  guard first.text is Some(field) else { return }
  let caret = field.caret()
  println("caret \{@debug.to_string(caret)}")
  if caret is Some({ start, .. }) {
    let length = if start > 5 { 5 } else { start }
    let seen = field.read(start=start - length, length~)
    println(
      "reads back \{@debug.to_string(seen.map(s => s.length()))} of \{length} units",
    )
  }
}
