///|
/// A desktop with one clipboard, a keyboard and a clock that only moves when
/// `run` says so.
priv struct Desk {
  mut now : Double
  timers : Array[(Double, () -> Unit)]
  mut pid : Int32
  mut field : Field
  mut access : Bool
  /// What the clipboard holds: format and value.
  mut board : Array[(String, String)]
  mut revision : Int64
  mut readable : Bool
  mut restorable : Bool
  mut lost : Array[String]
  mut saves : Int32
  /// Runs at the end of every save and lend.
  mut on_save : () -> Unit
  mut on_lend : () -> Unit
  mut held : Bool
  mut keys_work : Bool
  mut pastes : Int32
  mut copies : Int32
  /// How long the app takes to answer a key.
  mut latency : Double
  /// What the app does with ⌘C.
  mut on_copy : () -> Unit
}

///|
priv struct Field {
  id : Int32?
  secure : Bool
  editable : Bool
  readable : Bool
  direct : @TextInput.Direct
  /// Whether a direct insert does what it says.
  honest : Bool
  mut direct_calls : Int32
  mut text : String
  mut start : Int32
  mut length : Int32
}

///|
fn field(
  text~ : String = "",
  id~ : Int32? = Some(1),
  secure~ : Bool = false,
  editable~ : Bool = true,
  readable~ : Bool = true,
  direct~ : @TextInput.Direct = Refused,
  honest~ : Bool = true,
) -> Field {
  {
    id,
    secure,
    editable,
    readable,
    direct,
    honest,
    direct_calls: 0,
    text,
    start: text.length(),
    length: 0,
  }
}

///|
fn Field::replace(self : Field, text : String) -> Unit {
  let old = self.text
  let head = old.clamped_view(end=self.start)
  let tail = old.clamped_view(start=self.start + self.length)
  self.text = "\{head}\{text}\{tail}"
  self.start += text.length()
  self.length = 0
}

///|
impl @TextInput.FieldText for Field with fn caret(self) {
  guard self.readable else { return None }
  Some({ start: self.start, length: self.length, total: self.text.length(), })
}

///|
impl @TextInput.FieldText for Field with fn read(self, start~, length~) {
  guard self.readable else { return None }
  Some(self.text.clamped_view(start~, end=start + length).to_owned())
}

///|
impl @TextInput.FieldText for Field with fn insert(self, text) {
  self.direct_calls += 1
  if self.direct is Sent && self.honest {
    self.replace(text)
  }
  self.direct
}

///|
let mixed : Array[(String, String)] = [
  ("public.rtf", "{\\rtf1 old}"),
  ("public.utf8-plain-text", "old"),
  ("com.example.private", "\u{0}\u{1}"),
]

///|
fn desk(field : Field) -> Desk {
  let d : Desk = {
    now: 0.0,
    timers: [],
    pid: 7,
    field,
    access: true,
    board: mixed,
    revision: 10L,
    readable: true,
    restorable: true,
    lost: [],
    saves: 0,
    on_save: () => (),
    on_lend: () => (),
    held: false,
    keys_work: true,
    pastes: 0,
    copies: 0,
    latency: 0.03,
    on_copy: () => (),
  }
  d.on_copy = () => d.put("selected")
  d
}

///|
/// Another program writes to the clipboard.
fn Desk::put(self : Desk, text : String) -> Unit {
  self.board = [("public.utf8-plain-text", text)]
  self.revision += 1L
}

///|
fn Desk::plain(self : Desk) -> String? {
  self.board
  .iter()
  .find_first(fn(e) { e.0 == "public.utf8-plain-text" })
  .map(e => e.1)
}

///|
impl @TextInput.FocusContext for Desk with fn focus(self) {
  let f = self.field
  {
    target: { pid: self.pid, field: f.id, },
    kind: if !self.access {
      NoAccess
    } else if f.secure {
      Secure
    } else if f.editable {
      Editable
    } else {
      NotEditable
    },
    text: if f.secure {
      None
    } else {
      Some(f as &@TextInput.FieldText)
    },
  }
}

///|
impl @TextInput.Clipboard for Desk with fn revision(self) {
  self.revision
}

///|
impl @TextInput.Clipboard for Desk with fn save(self) {
  self.saves += 1
  guard self.readable else { return None }
  let board = self.board
  (self.on_save)()
  Some({
    lost: self.lost,
    restore: () => {
      self.revision += 1L
      self.board = if self.restorable { board } else { [] }
      self.restorable
    },
  })
}

///|
impl @TextInput.Clipboard for Desk with fn lend(self, text) {
  self.put(text)
  (self.on_lend)()
  true
}

///|
impl @TextInput.Clipboard for Desk with fn write(self, text) {
  self.put(text)
  true
}

///|
impl @TextInput.Clipboard for Desk with fn read(self) {
  self.plain()
}

///|
impl @TextInput.Keys for Desk with fn modifiers_held(self) {
  self.held
}

///|
impl @TextInput.Keys for Desk with fn copy(self) {
  guard self.keys_work else { return false }
  self.copies += 1
  self.at(self.latency, () => (self.on_copy)())
  true
}

///|
/// The app with focus now pastes whatever is on the clipboard once it gets to
/// the key.
impl @TextInput.Keys for Desk with fn paste(self) {
  guard self.keys_work else { return false }
  self.pastes += 1
  let field = self.field
  self.at(self.latency, () => {
    if field.editable && self.plain() is Some(text) {
      field.replace(text)
    }
  })
  true
}

///|
impl @TextInput.Clock for Desk with fn now(self) {
  self.now
}

///|
impl @TextInput.Clock for Desk with fn after(self, seconds, f) {
  self.at(seconds, f)
}

///|
fn Desk::at(self : Desk, seconds : Double, f : () -> Unit) -> Unit {
  self.timers.push((self.now + seconds, f))
}

///|
/// Run every timer, in order, until none is left.
fn Desk::run(self : Desk) -> Unit {
  for steps in 0..<100000 {
    ignore(steps)
    guard !self.timers.is_empty() else { return }
    let mut next = 0
    for i in 1..<self.timers.length() {
      if self.timers[i].0 < self.timers[next].0 {
        next = i
      }
    }
    let (when, f) = self.timers.remove(next)
    self.now = when
    f()
  }
  abort("the clock never settles")
}

///|
fn Desk::injector(self : Desk) -> @TextInput.Injector {
  @TextInput.Injector::new(focus=self, clipboard=self, keys=self, clock=self)
}

///|
/// Insert, let everything settle, and return the one report.
fn Desk::insert(
  self : Desk,
  text : String,
  into? : @TextInput.Target,
) -> @TextInput.Outcome raise {
  let out : Array[@TextInput.Outcome] = []
  self.injector().insert(text, into?, o => out.push(o))
  assert_eq(out.length(), 0)
  self.run()
  assert_eq(out.length(), 1)
  out[0]
}

///|
fn Desk::copy(self : Desk) -> @TextInput.Copied raise {
  let out : Array[@TextInput.Copied] = []
  self.injector().copy_selection(c => out.push(c))
  assert_eq(out.length(), 0)
  self.run()
  assert_eq(out.length(), 1)
  out[0]
}
