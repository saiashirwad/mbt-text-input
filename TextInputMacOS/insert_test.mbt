///|
/// The real clipboard code and clock, with the keyboard and the focus faked:
/// nothing here reaches another app or the user's clipboard.
priv struct Desk {
  board : @AppKit.NSPasteboard
  mut field : String
}

///|
impl @TextInput.FocusContext for Desk with fn focus(_self) {
  { target: { pid: 1, field: None, }, kind: Editable, text: None, }
}

///|
impl @TextInput.Keys for Desk with fn modifiers_held(_self) {
  false
}

///|
impl @TextInput.Keys for Desk with fn copy(_self) {
  false
}

///|
impl @TextInput.Keys for Desk with fn paste(self) {
  self.field += self.board.text().unwrap_or("")
  true
}

///|
test "an insert runs on the main loop and gives the clipboard back" {
  let board = @AppKit.NSPasteboard::pasteboard_with_unique_name()
  ignore(board.set_text("old"))
  let desk : Desk = { board, field: "", }
  let injector = @TextInput.Injector::new(
    focus=desk,
    keys=desk,
    clipboard=@TextInputMacOS.MacClipboard::new(board~),
    clock=@TextInputMacOS.MainLoop::new(),
    timing={ ..@TextInput.Timing::default(), confirm: 0.05, },
  )
  let out : Array[@TextInput.Outcome] = []
  injector.insert("a", o => out.push(o))
  injector.insert("b", o => out.push(o))
  assert_eq(out, [])
  for _ in 0..<100 {
    if out.length() == 2 {
      break
    }
    @Foundation.NSRunLoop::main_run_loop().run_until_date(
      @Foundation.NSDate::date_with_time_interval_since_now(0.02),
    )
  }
  let sent : @TextInput.Outcome = Unverified(Paste, Restored(lost=[]))
  assert_eq(out, [sent, sent])
  assert_eq((desk.field, board.text()), ("ab", Some("old")))
  board.release_globally()
}

///|
test "plain paste stages ordinary text on a private pasteboard and restores it" {
  let board = @AppKit.NSPasteboard::pasteboard_with_unique_name()
  ignore(board.set_text("old"))
  let desk : Desk = { board, field: "", }
  let injector = @TextInput.Injector::new(
    focus=desk,
    keys=desk,
    clipboard=@TextInputMacOS.MacClipboard::new(board~),
    clock=@TextInputMacOS.MainLoop::new(),
    timing={ ..@TextInput.Timing::default(), confirm: 0.05, },
  )
  let out : Array[@TextInput.Outcome] = []
  injector.paste("a", o => out.push(o))
  assert_eq(board.text(), Some("a"))

  injector.paste("b", o => out.push(o))
  assert_eq(out, [])
  for _ in 0..<100 {
    if out.length() == 2 {
      break
    }
    @Foundation.NSRunLoop::main_run_loop().run_until_date(
      @Foundation.NSDate::date_with_time_interval_since_now(0.02),
    )
  }
  let sent : @TextInput.Outcome = Unverified(Paste, Restored(lost=[]))
  assert_eq(out, [sent, sent])
  assert_eq((desk.field, board.text()), ("ab", Some("old")))
  board.release_globally()
}

///|
/// Why `AXSelectedText` is trusted in AppKit text views: it replaces the
/// selection, leaves the caret behind it, and undo takes it back out.
test "an offscreen text view undoes an accessibility insert" {
  ignore(@AppKit.ns_app())
  let window = @AppKit.NSWindow::new_with_content_rect_style_mask_backing_defer(
    @CoreFoundation.CGRect::new(-30000.0, -30000.0, 200.0, 100.0),
    @AppKit.NSWindowStyleMask::borderless(),
    @AppKit.NSBackingStoreType::buffered(),
    true,
  )
  let view = @AppKit.NSTextView::new_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 200.0, 100.0),
  )
  view.set_allows_undo(true)
  window.set_content_view(Some(view.as_nsview()))
  view.as_nstext().set_string("hello world")
  view.set_selected_range(@Foundation.NSRange::new(6UL, 5UL))
  view
  .as_nsaccessibility()
  .set_accessibility_selected_text(Some(@Foundation.NSString::of("a\nb")))
  assert_eq(view.as_nstext().string(), "hello a\nb")
  guard view.as_nsresponder().undo_manager() is Some(undo) else {
    fail("no undo manager")
  }
  assert_true(undo.can_undo())
  undo.undo()
  assert_eq(view.as_nstext().string(), "hello world")
}
