///|
test "the selection is copied and every clipboard format returns" {
  let d = desk(field(editable=false))
  assert_eq(d.copy(), Text("selected", Restored(lost=[])))
  assert_eq((d.board, d.copies), (mixed, 1))
}

///|
test "the key is sent before the call returns" {
  let d = desk(field())
  d.injector().copy_selection(_ => ())
  assert_eq(d.copies, 1)
}

///|
test "a copy written in steps is restored after the last one" {
  let d = desk(field())
  d.on_copy = () => {
    d.put("sel")
    d.at(0.012, () => d.put("selected"))
  }
  assert_eq(d.copy(), Text("selected", Restored(lost=[])))
  assert_eq(d.board, mixed)
}

///|
test "no selection, or one without text, gives no text" {
  let d = desk(field())
  d.on_copy = () => ()
  assert_eq(d.copy(), TimedOut)
  assert_eq(d.revision, 10L)
  d.on_copy = () => {
    d.board = [("public.png", "…")]
    d.revision += 1L
  }
  assert_eq(d.copy(), NoText(Restored(lost=[])))
  assert_eq(d.board, mixed)
}

///|
test "a clipboard that keeps changing is left to its writer" {
  let d = desk(field())
  letrec again = fn() -> Unit {
    d.put("theirs")
    if d.now < 2.0 {
      d.at(0.005, again)
    }
  }
  d.on_copy = again
  assert_eq(d.copy(), NotCopied(ClipboardBusy, Newer))
  assert_eq(d.plain(), Some("theirs"))
}

///|
test "a change after switching apps isn't taken for the selection" {
  let d = desk(field())
  d.at(0.01, () => d.pid = 8)
  assert_eq(d.copy(), NotCopied(FocusChanged, Newer))
  assert_eq(d.plain(), Some("selected"))
}

///|
test "copying never asks a password field, and never risks the clipboard" {
  let secure = desk(field(secure=true))
  assert_eq(secure.copy(), NotCopied(SecureField, Untouched))
  let denied = desk(field())
  denied.access = false
  assert_eq(denied.copy(), NotCopied(NoAccess, Untouched))
  let unreadable = desk(field())
  unreadable.readable = false
  assert_eq(unreadable.copy(), NotCopied(ClipboardUnreadable, Untouched))
  let mute = desk(field())
  mute.keys_work = false
  assert_eq(mute.copy(), NotCopied(KeysRejected, Untouched))
  for d in [secure, denied, unreadable, mute] {
    assert_eq((d.copies, d.revision), (0, 10L))
  }
}

///|
test "a copy is refused during an insert, and delays the next one" {
  let d = desk(field())
  let injector = d.injector()
  let log : Array[@TextInput.Copied] = []
  injector.insert("a", _ => ())
  injector.copy_selection(c => log.push(c))
  d.run()
  assert_eq(log, [NotCopied(Busy, Untouched)])
  assert_eq((d.copies, d.field.text), (0, "a"))
  injector.copy_selection(c => log.push(c))
  injector.insert("b", _ => ())
  d.run()
  assert_eq(log[1], Text("selected", Restored(lost=[])))
  assert_eq((d.field.text, d.board), ("ab", mixed))
}
