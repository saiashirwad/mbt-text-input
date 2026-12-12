///|
fn restored(lost~ : Array[String] = []) -> @TextInput.Contents {
  Restored(lost~)
}

///|
test "a paste is read back, and every clipboard format returns" {
  let d = desk(field(text="Hi "))
  assert_eq(d.insert("there\nyou"), Inserted(Paste, restored()))
  assert_eq(d.field.text, "Hi there\nyou")
  assert_eq(d.board, mixed)
  assert_eq(d.pastes, 1)
}

///|
test "an empty clipboard is empty again afterwards" {
  let d = desk(field())
  d.board = []
  assert_eq(d.insert("a"), Inserted(Paste, restored()))
  assert_eq(d.board, [])
}

///|
test "a slow app still pastes the text, not the old clipboard" {
  let d = desk(field())
  d.latency = 0.45
  assert_eq(d.insert("a"), Inserted(Paste, restored()))
  assert_eq(d.field.text, "a")
}

///|
test "a field that can't be read is unverified, and gets the text once" {
  let d = desk(field(readable=false))
  assert_eq(d.insert("a"), Unverified(Paste, restored()))
  assert_eq(d.field.text, "a")
  assert_eq(d.pastes, 1)
  assert_eq(d.board, mixed)
}

///|
test "a key the app ignores is unverified, never retried" {
  let d = desk(field())
  d.latency = 1000.0
  d.board = []
  assert_eq(d.insert("a"), Unverified(Paste, restored()))
  assert_eq(d.pastes, 1)
}

///|
test "replacing a selection with the same words is not proof until the caret moves" {
  let f = field(text="same")
  f.start = 0
  f.length = 4
  let d = desk(f)
  d.latency = 0.2
  assert_eq(d.insert("same"), Inserted(Paste, restored()))
  // Confirmed only after the app got to the key, so it pasted the text.
  assert_true(d.now >= 0.2)
  assert_eq(f.text, "same")
}

///|
test "a direct insert leaves the clipboard and the keyboard alone" {
  let d = desk(field(text="x", direct=Sent))
  assert_eq(d.insert("a"), Inserted(Direct, Untouched))
  assert_eq(d.field.text, "xa")
  assert_eq((d.pastes, d.saves, d.revision), (0, 0, 10L))
}

///|
test "a direct insert that can't be seen is not followed by a paste" {
  for
    f in [field(direct=Sent, honest=false), field(direct=Sent, readable=false)] {
    let d = desk(f)
    assert_eq(d.insert("a"), Unverified(Direct, Untouched))
    assert_eq((d.pastes, f.direct_calls, d.revision), (0, 1, 10L))
  }
}

///|
test "a refused direct insert pastes once" {
  let d = desk(field())
  assert_eq(d.insert("a"), Inserted(Paste, restored()))
  assert_eq((d.pastes, d.field.direct_calls, d.field.text), (1, 1, "a"))
}

///|
test "the key waits for modifiers to be let go" {
  let d = desk(field())
  d.held = true
  d.at(0.8, () => if d.revision == 10L && d.pastes == 0 { d.held = false })
  assert_eq(d.insert("a"), Inserted(Paste, restored()))
  assert_eq(d.field.text, "a")
}

///|
test "modifiers that stay down send nothing" {
  let d = desk(field())
  d.held = true
  assert_eq(d.insert("a"), NotSent(ModifiersHeld, Untouched))
  assert_eq((d.field.text, d.pastes, d.revision), ("", 0, 10L))
}

///|
test "a modifier pressed while the clipboard is saved stops the key" {
  let d = desk(field())
  d.on_save = () => d.held = true
  assert_eq(d.insert("a"), NotSent(ModifiersHeld, restored()))
  assert_eq((d.pastes, d.board), (0, mixed))
}

///|
test "focus that moves before the key gets nothing" {
  // Another field of the same app, and another app.
  for pid in [7, 8] {
    let first = field()
    let second = field(id=Some(2))
    let d = desk(first)
    d.held = true
    d.at(0.1, () => {
      d.pid = pid
      d.field = second
      d.held = false
    })
    assert_eq(d.insert("a"), NotSent(FocusChanged, Untouched))
    assert_eq((first.text, second.text, d.pastes), ("", "", 0))
  }
}

///|
test "focus that moves while the clipboard is saved gets nothing" {
  let d = desk(field())
  d.on_save = () => d.pid = 8
  assert_eq(d.insert("a"), NotSent(FocusChanged, restored()))
  assert_eq((d.pastes, d.board), (0, mixed))
}

///|
test "apps that don't identify their fields are compared by app" {
  let d = desk(field(id=None))
  assert_eq(
    d.insert("a", into={ pid: 7, field: Some(1), }),
    Inserted(Paste, restored()),
  )
  assert_eq(
    d.insert("a", into={ pid: 8, field: None, }),
    NotSent(FocusChanged, Untouched),
  )
}

///|
test "any_field follows focus inside the app, but not out of it" {
  let d = desk(field(id=Some(2)))
  let early : @TextInput.Target = { pid: 7, field: Some(1), }
  assert_eq(d.insert("a", into=early), NotSent(FocusChanged, Untouched))
  assert_eq(d.insert("a", into=early.any_field()), Inserted(Paste, restored()))
  d.pid = 8
  assert_eq(
    d.insert("a", into=early.any_field()),
    NotSent(FocusChanged, Untouched),
  )
}

///|
test "password fields, other controls and missing access are left alone" {
  let cases : Array[(Field, Bool, @TextInput.Refusal)] = [
    (field(secure=true), true, SecureField),
    (field(editable=false), true, NoTextField),
    (field(), false, NoAccess),
  ]
  for c in cases {
    let d = desk(c.0)
    d.access = c.1
    assert_eq(d.insert("a"), NotSent(c.2, Untouched))
    assert_eq((d.pastes, d.saves, d.revision), (0, 0, 10L))
  }
}

///|
test "a password prompt that opens at the last moment gets nothing" {
  let d = desk(field(id=None))
  d.on_save = () => d.field = field(id=None, secure=true)
  assert_eq(d.insert("a"), NotSent(SecureField, restored()))
  assert_eq((d.pastes, d.field.text, d.board), (0, "", mixed))
}

///|
test "something the user copies during a paste is kept" {
  let d = desk(field(readable=false))
  d.at(0.2, () => d.put("theirs"))
  assert_eq(d.insert("a"), Unverified(Paste, Newer))
  assert_eq((d.field.text, d.plain()), ("a", Some("theirs")))
}

///|
test "a write that beats the key is saved and restored instead" {
  // While saving, and right after the text went up.
  for during_save in [true, false] {
    let d = desk(field())
    let mut raced = false
    let race = () => {
      if !raced {
        raced = true
        d.put("theirs")
      }
    }
    if during_save {
      d.on_save = race
    } else {
      d.on_lend = race
    }
    assert_eq(d.insert("a"), Inserted(Paste, restored()))
    assert_eq((d.field.text, d.plain()), ("a", Some("theirs")))
  }
}

///|
test "a writer that never stops keeps the clipboard, and nothing is pasted" {
  let d = desk(field())
  d.on_lend = () => d.put("theirs")
  assert_eq(d.insert("a"), NotSent(ClipboardBusy, Newer))
  assert_eq((d.pastes, d.plain()), (0, Some("theirs")))
}

///|
test "a clipboard that can't be read is not replaced" {
  let d = desk(field())
  d.readable = false
  assert_eq(d.insert("a"), NotSent(ClipboardUnreadable, Untouched))
  assert_eq((d.pastes, d.revision), (0, 10L))
}

///|
test "formats that don't come back are named" {
  let d = desk(field())
  d.lost = ["com.example.promise"]
  assert_eq(
    d.insert("a"),
    Inserted(Paste, restored(lost=["com.example.promise"])),
  )
  d.restorable = false
  assert_eq(d.insert("b"), Inserted(Paste, Lost))
}

///|
test "a key that can't be sent puts the clipboard back" {
  let d = desk(field())
  d.keys_work = false
  assert_eq(d.insert("a"), NotSent(KeysRejected, restored()))
  assert_eq(d.board, mixed)
}

///|
test "nothing to insert is refused" {
  let d = desk(field())
  assert_eq(d.insert(""), NotSent(Empty, Untouched))
}

///|
test "inserts run one at a time and end with the user's clipboard" {
  let d = desk(field(readable=false))
  let injector = d.injector()
  let log : Array[String] = []
  injector.insert("a", _ => log.push("a:\{d.field.text}"))
  injector.insert("b", _ => log.push("b:\{d.field.text}"))
  d.run()
  assert_eq(log, ["a:a", "b:ab"])
  assert_eq((d.board, d.pastes), (mixed, 2))
}

///|
test "a write waits for the running insert, then stays" {
  let d = desk(field())
  let injector = d.injector()
  injector.insert("a", _ => ())
  injector.write("kept")
  assert_eq(d.plain(), Some("old"))
  d.run()
  assert_eq((d.field.text, d.plain()), ("a", Some("kept")))
}

///|
test "text can be offered on the clipboard from its own refusal" {
  let d = desk(field(secure=true))
  let injector = d.injector()
  injector.insert("a", o => if o is NotSent(_, _) { injector.write("a") })
  d.run()
  assert_eq(d.plain(), Some("a"))
}

///|
test "whatever happens on the way, the report is true" {
  let mut seed = 1U
  let roll = fn(n : Int32) -> Int32 {
    seed = seed * 1664525U + 1013904223U
    ((seed >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  for round in 0..<3000 {
    let f = field(
      text="start ",
      id=if roll(4) == 0 { None } else { Some(1) },
      readable=roll(3) != 0,
      direct=if roll(4) == 0 { Sent } else { Refused },
      honest=roll(2) == 0,
    )
    let d = desk(f)
    d.latency = roll(45).to_double() / 100.0
    d.held = roll(3) == 0
    d.at(roll(250).to_double() / 100.0, () => d.held = false)
    let mut theirs : String? = None
    if roll(3) == 0 {
      d.at(roll(100).to_double() / 100.0, () => {
        theirs = Some("theirs")
        d.put("theirs")
      })
    }
    if roll(3) == 0 {
      d.at(roll(60).to_double() / 100.0, () => {
        d.pid = 8
        d.field = field(id=Some(2), secure=roll(2) == 0)
      })
    }
    let outcome = d.insert("text")
    let sends = d.pastes + (if f.direct is Sent { f.direct_calls } else { 0 })
    let untouched = f.text == "start " &&
      (d.field.text == "" || d.field.text == "start ")
    let honest = match outcome {
      Inserted(_, _) => sends == 1 && f.text == "start text"
      Unverified(_, _) => sends == 1
      NotSent(_, _) => sends == 0 && untouched
    }
    let kept = match theirs {
      Some(t) => d.plain() == Some(t)
      None => d.board == mixed
    }
    if !honest || !kept {
      fail("round \{round}: honest \{honest}, clipboard kept \{kept}")
    }
  }
}

///|
test "a prepared Paste action uses the temporary clipboard exactly once" {
  let d = desk(field())
  let out = []
  let calls = []
  d
  .injector()
  .insert(
    "from menu",
    prepare_paste=pid => {
      Some(fn() {
        calls.push(pid)
        d.field.replace(d.plain().unwrap())
        true
      })
    },
    o => out.push(o),
  )
  d.run()
  assert_eq(calls, [d.pid])
  assert_eq(d.pastes, 0)
  assert_eq(d.field.text, "from menu")
  assert_eq(d.board, mixed)
  assert_eq(out, [Inserted(Paste, restored())])
}

///|
test "a prepared Paste command is never followed by a key, even on timeout" {
  let d = desk(field())
  let out = []
  d
  .injector()
  .insert("once", prepare_paste=_ => Some(() => true), o => out.push(o))
  d.run()
  assert_eq(out, [Unverified(Paste, restored())])
  assert_eq(d.pastes, 0)
  assert_eq(d.board, mixed)
}

///|
test "changing fields during menu resolution cancels even an app-wide target" {
  let d = desk(field())
  let out = []
  d
  .injector()
  .insert(
    "private",
    into={ pid: d.pid, field: None, },
    prepare_paste=_ => {
      d.field = field(id=Some(2))
      Some(fn() { abort("wrong target") })
    },
    o => out.push(o),
  )
  d.run()
  assert_eq(out, [NotSent(FocusChanged, restored())])
  assert_eq(d.pastes, 0)
  assert_eq(d.board, mixed)
}

///|
test "a missing Paste command falls back to one key" {
  let d = desk(field())
  let out = []
  d.injector().insert("once", prepare_paste=_ => None, o => out.push(o))
  d.run()
  assert_eq(out, [Inserted(Paste, restored())])
  assert_eq(d.pastes, 1)
}
