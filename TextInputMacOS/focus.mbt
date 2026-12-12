///|
/// The keyboard focus, as macOS Accessibility reports it. Looking never
/// changes it.
pub struct MacFocus {
  priv types_anywhere : Array[String]
  priv mut last : Element?
  priv mut id : Int32
}

///|
/// `types_anywhere` are bundle identifiers, or their beginnings, of apps that
/// take typed text even when Accessibility shows no text field: terminals and
/// editors that draw their own. They always get ⌘V, and nothing while a
/// password prompt is open.
pub fn MacFocus::new(types_anywhere~ : Array[String] = []) -> MacFocus {
  { types_anywhere, last: None, id: 0, }
}

///|
pub impl @TextInput.FocusContext for MacFocus with fn focus(self) {
  let front = @AppKit.NSWorkspace::shared_workspace().frontmost_application()
  let pid = front.map_or(0, app => app.process_identifier())
  guard @ApplicationServices.ax_check_process_trusted() else {
    return { target: { pid, field: None, }, kind: NoAccess, text: None, }
  }
  guard front is Some(front) && Element::app(pid) is Some(app) else {
    return { target: { pid, field: None, }, kind: NotEditable, text: None, }
  }
  let bundle = front.bundle_identifier().unwrap_or("")
  let typed = self.types_anywhere.iter().any(id => bundle.has_prefix(id))
  let found = app.focused()
  let kind : @TextInput.Kind = match found.map(kind_of) {
    Some(Editable) => Editable
    Some(Secure) => Secure
    _ if !typed => NotEditable
    _ if @Carbon.is_secure_event_input_enabled() => Secure
    _ => Editable
  }
  {
    target: { pid, field: found.bind(el => self.identify(app, el)), },
    kind,
    text: match found {
      Some(el) if kind is Editable && !typed => Some(el)
      _ => None
    },
  }
}

///|
/// The same number for the same element. Some apps hand out a new element for
/// every look; asking again right away tells them apart from a moved focus.
fn MacFocus::identify(self : MacFocus, app : Element, el : Element) -> Int32? {
  if self.last is Some(last) && same(last, el) {
    return Some(self.id)
  }
  guard app.focused() is Some(again) && same(again, el) else { return None }
  self.last = Some(el)
  self.id += 1
  Some(self.id)
}

///|
fn same(a : Element, b : Element) -> Bool {
  @Objc2Runtime.cf_equal(a.0.raw(), b.0.raw())
}

///|
fn kind_of(el : Element) -> @TextInput.Kind {
  let role = el.string("AXRole").unwrap_or("")
  let subrole = el.string("AXSubrole").unwrap_or("")
  if role == "AXSecureTextField" || subrole == "AXSecureTextField" {
    return Secure
  }
  // A read-only text view has a caret too, so its role proves nothing.
  if el.is_text_view() {
    return if el.settable("AXSelectedText") { Editable } else { NotEditable }
  }
  match role {
    "AXTextField" | "AXTextArea" | "AXComboBox" | "AXSearchField" => Editable
    _ if subrole == "AXSearchField" => Editable
    _ if el.settable("AXSelectedTextRange") => Editable
    _ => NotEditable
  }
}
