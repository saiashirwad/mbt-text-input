///|
/// An injector for the real desktop. Call it, and everything it returns, from
/// the main thread of a process with a run loop and Accessibility access.
pub fn injector(
  focus~ : &@TextInput.FocusContext = MacFocus::new(),
  timing~ : @TextInput.Timing = @TextInput.Timing::default(),
) -> @TextInput.Injector {
  @TextInput.Injector::new(
    focus~,
    clipboard=MacClipboard::new(),
    keys=MacKeys::{ },
    clock=MainLoop::new(),
    timing~,
  )
}
