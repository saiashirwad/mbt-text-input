///|
/// Accessibility across processes, against `testdata/field.m`. Skipped unless
/// `TEXT_INPUT_FIELD` names the running helper as `kind:pid`. The helper never
/// takes focus, and a key press here is a failure.
priv struct NoKeys {}

///|
impl @TextInput.Keys for NoKeys with fn modifiers_held(_self) {
  false
}

///|
impl @TextInput.Keys for NoKeys with fn copy(_self) {
  false
}

///|
impl @TextInput.Keys for NoKeys with fn paste(_self) {
  false
}

///|
priv struct Helper {
  pid : Int32
}

///|
impl @TextInput.FocusContext for Helper with fn focus(self) {
  let el = Element::app(self.pid).bind(app => app.focused())
  {
    target: { pid: self.pid, field: None, },
    kind: el.map_or(NotEditable, kind_of),
    text: el.map(el => el as &@TextInput.FieldText),
  }
}

///|
test "insert into another process" {
  guard @env.get_env_var("TEXT_INPUT_FIELD") is Some(helper) &&
    helper.split(":").collect() is [kind, pid] else {
    return
  }
  let helper : Helper = { pid: @string.parse_int(pid), }
  let focus = (helper as &@TextInput.FocusContext).focus()
  guard focus.text is Some(field) else { fail("no field") }
  let board = @AppKit.NSPasteboard::pasteboard_with_unique_name()
  ignore(board.set_text("old"))
  let injector = @TextInput.Injector::new(
    focus=helper,
    clipboard=MacClipboard::new(board~),
    keys=NoKeys::{ },
    clock=MainLoop::new(),
  )
  let mut out : @TextInput.Outcome? = None
  injector.insert("a\n\u{1F600}b", o => out = Some(o))
  for _ in 0..<100 {
    if out is Some(_) {
      break
    }
    @Foundation.NSRunLoop::main_run_loop().run_until_date(
      @Foundation.NSDate::date_with_time_interval_since_now(0.02),
    )
  }
  match kind {
    "view" => {
      assert_eq(out, Some(Inserted(Direct, Untouched)))
      assert_eq(field.read(start=0, length=11), Some("hello a\n\u{1F600}b"))
      assert_eq(field.caret(), Some({ start: 11, length: 0, total: 11, }))
    }
    "textfield" => {
      // Not a text view, so it would have been pasted.
      assert_eq(field.caret(), Some({ start: 6, length: 5, total: 11, }))
      assert_eq(out, Some(NotSent(KeysRejected, Restored(lost=[]))))
    }
    "readonly" => assert_eq(out, Some(NotSent(NoTextField, Untouched)))
    "secure" => assert_eq(out, Some(NotSent(SecureField, Untouched)))
    _ => fail("unknown kind \{kind}")
  }
  assert_eq(board.text(), Some("old"))
  board.release_globally()
}

///|
test "resolve Paste without pressing it" {
  if @env.get_env_var("TEXT_INPUT_READONLY_MENU_PID") is Some(pid) {
    assert_true(paste_menu_command(@string.parse_int(pid)) is Some(_))
  }
}
