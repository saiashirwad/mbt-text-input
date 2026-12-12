///|
/// Puts text into the focused field of another app, and copies its selection.
///
/// Each insert runs alone, in the order asked for, so one never mistakes
/// another's text for the user's clipboard. Inserts and copies report exactly
/// once, after the call has returned.
pub struct Injector {
  priv focus : &FocusContext
  priv clipboard : &Clipboard
  priv keys : &Keys
  priv clock : &Clock
  priv timing : Timing
  priv mut busy : Bool
  priv waiting : Array[() -> Unit]
}

///|
pub fn Injector::new(
  focus~ : &FocusContext,
  clipboard~ : &Clipboard,
  keys~ : &Keys,
  clock~ : &Clock,
  timing~ : Timing = Timing::default(),
) -> Injector {
  { focus, clipboard, keys, clock, timing, busy: false, waiting: [], }
}

///|
fn Injector::run(self : Injector, job : () -> Unit) -> Unit {
  if self.busy {
    self.waiting.push(job)
  } else {
    self.busy = true
    job()
  }
}

///|
fn Injector::finish(self : Injector, report : () -> Unit) -> Unit {
  self.busy = false
  report()
  if !self.busy && !self.waiting.is_empty() {
    self.run(self.waiting.remove(0))
  }
}

///|
/// Insert `text` where the selection is, replacing it.
///
/// The text goes into `into`, or the field that has focus now. If something
/// else has focus by the time it can be sent, nothing is. Nothing is ever sent
/// twice: a text that can't be confirmed is reported as `Unverified`.
pub fn Injector::insert(
  self : Injector,
  text : String,
  into? : Target,
  on_done : (Outcome) -> Unit,
) -> Unit {
  let target = into.unwrap_or_else(() => self.focus.focus().target)
  let done = fn(outcome : Outcome) { self.finish(() => on_done(outcome)) }
  self.run(() => {
    let deadline = self.clock.now() + self.timing.modifiers
    self.clock.after(self.timing.poll, () => {
      self.when_released(deadline, text, target, done)
    })
  })
}

///|
fn Injector::when_released(
  self : Injector,
  deadline : Double,
  text : String,
  target : Target,
  done : (Outcome) -> Unit,
) -> Unit {
  if text.is_empty() {
    done(NotSent(Empty, Untouched))
  } else if !self.keys.modifiers_held() {
    self.send(text, target, done)
  } else if self.clock.now() >= deadline {
    done(NotSent(ModifiersHeld, Untouched))
  } else {
    self.clock.after(self.timing.poll, () => {
      self.when_released(deadline, text, target, done)
    })
  }
}

///|
/// The focus, if `target` still has it and takes text.
fn Injector::accepting(
  self : Injector,
  target : Target,
) -> Result[Focus, Refusal] {
  let focus = self.focus.focus()
  match focus.kind {
    NoAccess => Err(NoAccess)
    _ if !target.holds(focus.target) => Err(FocusChanged)
    Secure => Err(SecureField)
    NotEditable => Err(NoTextField)
    Editable => Ok(focus)
  }
}

///|
fn Injector::send(
  self : Injector,
  text : String,
  target : Target,
  done : (Outcome) -> Unit,
) -> Unit {
  let focus = match self.accepting(target) {
    Ok(focus) => focus
    Err(why) => return done(NotSent(why, Untouched))
  }
  let before = focus.text.bind(field => field.caret())
  let landed = fn() {
    guard (focus.text, before) is (Some(field), Some(before)) else {
      return false
    }
    has_landed(field, before, text)
  }
  if focus.text is Some(field) && field.insert(text) is Sent {
    return self.confirm(landed, Direct, () => Untouched, done)
  }
  let (saved, revision) = match self.lend(text) {
    Ok(lent) => lent
    Err((why, contents)) => return done(NotSent(why, contents))
  }
  let give_back = () => self.give_back(saved, revision)
  // Reading a large clipboard takes time, so look again right before the key.
  let refusal : Refusal? = if self.keys.modifiers_held() {
    Some(ModifiersHeld)
  } else {
    match self.accepting(target) {
      Err(why) => Some(why)
      Ok(_) if self.clipboard.revision() != revision => Some(ClipboardBusy)
      Ok(_) if !self.keys.paste() => Some(KeysRejected)
      Ok(_) => None
    }
  }
  match refusal {
    Some(why) => done(NotSent(why, give_back()))
    None => self.confirm(landed, Paste, give_back, done)
  }
}

///|
/// The text is where the selection was, the caret is right after it and the
/// field grew by the difference. Asking for all three keeps a selection that
/// already read the same from counting as proof.
fn has_landed(field : &FieldText, before : Caret, text : String) -> Bool {
  let length = text.length()
  let after : Caret = {
    start: before.start + length,
    length: 0,
    total: before.total - before.length + length,
  }
  field.caret() == Some(after) &&
  field.read(start=before.start, length~) == Some(text)
}

///|
/// Look for the text until the deadline, then give the clipboard back.
fn Injector::confirm(
  self : Injector,
  landed : () -> Bool,
  route : Route,
  give_back : () -> Contents,
  done : (Outcome) -> Unit,
) -> Unit {
  let deadline = self.clock.now() + self.timing.confirm
  letrec look = fn() -> Unit {
    if landed() {
      done(Inserted(route, give_back()))
    } else if self.clock.now() >= deadline {
      done(Unverified(route, give_back()))
    } else {
      self.clock.after(self.timing.confirm_poll, look)
    }
  }
  look()
}

///|
/// Save the clipboard and put `text` on it. A write by someone else on the way
/// is newer than what was saved, so start over from theirs.
fn Injector::lend(
  self : Injector,
  text : String,
) -> Result[(Saved, Int64), (Refusal, Contents)] {
  for _ in 0..<3 {
    let before = self.clipboard.revision()
    guard self.clipboard.save() is Some(saved) else {
      return Err((ClipboardUnreadable, Untouched))
    }
    if self.clipboard.revision() != before {
      continue
    }
    let ok = self.clipboard.lend(text)
    let revision = self.clipboard.revision()
    if !ok {
      return Err((ClipboardBusy, self.give_back(saved, revision)))
    }
    if self.clipboard.read() == Some(text) &&
      self.clipboard.revision() == revision {
      return Ok((saved, revision))
    }
  }
  Err((ClipboardBusy, Newer))
}

///|
/// Restore `saved`, unless someone has written since `revision`.
fn Injector::give_back(
  self : Injector,
  saved : Saved,
  revision : Int64,
) -> Contents {
  if self.clipboard.revision() != revision {
    Newer
  } else if (saved.restore)() {
    Restored(lost=saved.lost)
  } else {
    Lost
  }
}

///|
/// Copy the focused app's selection with ⌘C, then restore the clipboard.
///
/// ⌘C is sent before this returns, so the caller can take the focus right
/// after. That leaves no time to wait: held modifiers are ignored, and `Busy`
/// is reported while an insert runs.
pub fn Injector::copy_selection(
  self : Injector,
  on_done : (Copied) -> Unit,
) -> Unit {
  let later = fn(copied : Copied) {
    self.clock.after(0.0, () => on_done(copied))
  }
  if self.busy {
    return later(NotCopied(Busy, Untouched))
  }
  let focus = self.focus.focus()
  match focus.kind {
    Secure => return later(NotCopied(SecureField, Untouched))
    NoAccess => return later(NotCopied(NoAccess, Untouched))
    Editable | NotEditable => ()
  }
  guard self.clipboard.save() is Some(saved) else {
    return later(NotCopied(ClipboardUnreadable, Untouched))
  }
  let before = self.clipboard.revision()
  guard self.keys.copy() else {
    return later(NotCopied(KeysRejected, Untouched))
  }
  self.busy = true
  let app = focus.target.any_field()
  let deadline = self.clock.now() + self.timing.copy
  let done = fn(copied : Copied) { self.finish(() => on_done(copied)) }
  // `seen` is the last revision; a copy is over once it stops changing.
  letrec look = fn(seen : Int64) -> Unit {
    let revision = self.clipboard.revision()
    if revision == before {
      if self.clock.now() >= deadline {
        done(TimedOut)
      } else {
        self.clock.after(self.timing.poll, () => look(revision))
      }
    } else if revision != seen {
      if self.clock.now() >= deadline + self.timing.copy {
        done(NotCopied(ClipboardBusy, Newer))
      } else {
        self.clock.after(self.timing.copy_quiet, () => look(revision))
      }
    } else if !app.holds(self.focus.focus().target) {
      done(NotCopied(FocusChanged, Newer))
    } else {
      let text = self.clipboard.read()
      let contents = self.give_back(saved, revision)
      match text {
        Some(text) if !text.is_empty() => done(Text(text, contents))
        _ => done(NoText(contents))
      }
    }
  }
  self.clock.after(self.timing.poll, () => look(before))
}

///|
/// Put `text` on the clipboard to stay, after any insert that is running.
pub fn Injector::write(
  self : Injector,
  text : String,
  on_done~ : (Bool) -> Unit = _ => (),
) -> Unit {
  self.run(() => {
    let ok = self.clipboard.write(text)
    self.finish(() => on_done(ok))
  })
}

///|
/// Plain clipboard paste. Write ordinary text, allow the target a run-loop
/// turn to see it, then send one Command-V. No direct insertion or readback.
pub fn Injector::paste(
  self : Injector,
  text : String,
  into? : Target,
  on_done : (Outcome) -> Unit,
) -> Unit {
  let target = into.unwrap_or_else(() => self.focus.focus().target)
  self.run(() => {
    let done = fn(result) { self.finish(() => on_done(result)) }
    guard !text.is_empty() else { return done(NotSent(Empty, Untouched)) }
    if self.accepting(target) is Err(why) {
      return done(NotSent(why, Untouched))
    }
    let before = self.clipboard.revision()
    guard self.clipboard.save() is Some(saved) else {
      return done(NotSent(ClipboardUnreadable, Untouched))
    }
    guard self.clipboard.revision() == before else {
      return done(NotSent(ClipboardBusy, Newer))
    }
    let ok = self.clipboard.write(text)
    let revision = self.clipboard.revision()
    let restore = () => self.give_back(saved, revision)
    guard ok else { return done(NotSent(ClipboardBusy, restore())) }
    letrec tick = fn(attempt : Int32) -> Unit {
      self.clock.after(0.01, () => {
        if self.clipboard.revision() != revision {
          return done(NotSent(ClipboardBusy, Newer))
        }
        if self.keys.modifiers_held() && attempt < 50 {
          return tick(attempt + 1)
        }
        if self.accepting(target) is Err(why) {
          return done(NotSent(why, restore()))
        }
        if self.clipboard.revision() != revision {
          return done(NotSent(ClipboardBusy, Newer))
        }
        guard self.keys.paste() else {
          return done(NotSent(KeysRejected, restore()))
        }
        self.clock.after(0.18, () => done(Unverified(Paste, restore())))
      })
    }
    tick(0)
  })
}
