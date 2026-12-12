///|
/// Where text goes: an app, and the field in it that had focus.
#derive(Eq, Debug)
pub(all) struct Target {
  pid : Int32
  /// Stands for one field for as long as the focus context lives. `None` when
  /// the app doesn't give its fields a stable identity; then only the app is
  /// compared.
  field : Int32?
}

///|
/// The same app, whichever of its fields has focus. For text whose target was
/// picked long before it is ready, such as dictation.
pub fn Target::any_field(self : Target) -> Target {
  { ..self, field: None, }
}

///|
/// Whether `now` still is this target.
pub fn Target::holds(self : Target, now : Target) -> Bool {
  self.pid == now.pid &&
  (match (self.field, now.field) {
    (Some(a), Some(b)) => a == b
    _ => true
  })
}

///|
/// What has the keyboard focus.
#derive(Eq, Debug)
pub(all) enum Kind {
  Editable
  /// A password field, or a secure prompt. Never read from or written to.
  Secure
  NotEditable
  /// The system doesn't let this process look at other apps or send them keys.
  NoAccess
}

///|
/// One look at the focus. `text` reads and writes the field directly, for
/// apps that allow it.
pub(all) struct Focus {
  target : Target
  kind : Kind
  text : &FieldText?
}

///|
/// Selection and length of a field, in UTF-16 units.
#derive(Eq, Debug)
pub(all) struct Caret {
  start : Int32
  length : Int32
  total : Int32
}

///|
/// What became of a direct insert.
#derive(Eq, Debug)
pub(all) enum Direct {
  /// The field can't take a direct insert, and nothing was changed.
  Refused
  /// The field was asked to insert. The answer is not proof that it did.
  Sent
}

///|
/// The field that had focus when it was looked up, even if focus has moved
/// since.
pub(open) trait FieldText {
  fn caret(Self) -> Caret?
  fn read(Self, start~ : Int32, length~ : Int32) -> String?
  /// Replace the selection without the keyboard or the clipboard. Answer
  /// `Refused` unless the field is known to keep its undo history.
  fn insert(Self, String) -> Direct
}

///|
/// Looks up the focus. Bring your own to share one Accessibility client with
/// the rest of an app, or to test.
pub(open) trait FocusContext {
  fn focus(Self) -> Focus
}

///|
/// A clipboard's contents, in every format that could be read.
pub(all) struct Saved {
  /// Formats that could not be read and won't come back.
  lost : Array[String]
  restore : () -> Bool
}

///|
pub(open) trait Clipboard {
  /// Goes up on every write, by anyone.
  fn revision(Self) -> Int64
  /// `None` when there is something on it that can't be read at all, so
  /// replacing it would lose it.
  fn save(Self) -> Saved?
  /// Put text up for a moment, marked so that clipboard managers skip it.
  fn lend(Self, String) -> Bool
  /// Put text up to stay.
  fn write(Self, String) -> Bool
  fn read(Self) -> String?
}

///|
pub(open) trait Keys {
  /// Whether a modifier that would change ⌘V into another shortcut is down.
  fn modifiers_held(Self) -> Bool
  /// Send ⌘C or ⌘V. `false` means no key was sent.
  fn copy(Self) -> Bool
  fn paste(Self) -> Bool
}

///|
pub(open) trait Clock {
  /// Seconds, never going back.
  fn now(Self) -> Double
  fn after(Self, Double, () -> Unit) -> Unit
}

///|
#derive(Eq, Debug)
pub(all) enum Route {
  /// Written into the field, with the clipboard untouched.
  Direct
  /// ⌘V.
  Paste
}

///|
/// What the clipboard holds now.
#derive(Eq, Debug)
pub(all) enum Contents {
  /// It was never changed.
  Untouched
  /// What was there before, apart from the formats in `lost`.
  Restored(lost~ : Array[String])
  /// Someone else wrote to it in the meantime, and theirs was kept.
  Newer
  /// Putting the old contents back failed.
  Lost
}

///|
/// Why nothing was sent.
#derive(Eq, Debug)
pub(all) enum Refusal {
  Empty
  NoAccess
  NoTextField
  SecureField
  FocusChanged
  ModifiersHeld
  /// Holds something that can't be read, so it couldn't be put back.
  ClipboardUnreadable
  /// Other writers kept replacing the text.
  ClipboardBusy
  KeysRejected
  /// Another insert or copy is still running.
  Busy
}

///|
#derive(Eq, Debug)
pub(all) enum Outcome {
  /// The text was read back from the field.
  Inserted(Route, Contents)
  /// The text was sent, and the field can't confirm it. It may have landed, so
  /// sending it again could insert it twice.
  Unverified(Route, Contents)
  /// Nothing was sent. Keep the text, or offer it some other way.
  NotSent(Refusal, Contents)
}

///|
#derive(Eq, Debug)
pub(all) enum Copied {
  Text(String, Contents)
  /// The app copied something that isn't text.
  NoText(Contents)
  /// The app didn't copy in time. If it does so later, its copy stays.
  TimedOut
  NotCopied(Refusal, Contents)
}

///|
/// Waits, in seconds.
pub(all) struct Timing {
  /// Between looks at the modifier keys or the clipboard, and before the first,
  /// so a window that just closed has given the focus back.
  poll : Double
  /// For held modifiers to be let go.
  modifiers : Double
  /// For an app that can't confirm the text, before its clipboard is restored.
  confirm : Double
  /// Between attempts to read the text back.
  confirm_poll : Double
  /// For an app to answer ⌘C.
  copy : Double
  /// For a copy to stop changing the clipboard before it is restored.
  copy_quiet : Double
}

///|
pub fn Timing::default() -> Timing {
  {
    poll: 0.01,
    modifiers: 2.0,
    confirm: 0.5,
    confirm_poll: 0.05,
    copy: 0.3,
    copy_quiet: 0.02,
  }
}
