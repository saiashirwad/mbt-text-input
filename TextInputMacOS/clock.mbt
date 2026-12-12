///|
/// Timers on the main run loop, which also run while a menu is open.
pub struct MainLoop {
  /// Keeps each timer, and the callback it owns, alive until it has fired.
  priv timers : Array[@Foundation.NSTimer]
}

///|
pub fn MainLoop::new() -> MainLoop {
  { timers: [], }
}

///|
pub impl @TextInput.Clock for MainLoop with fn now(_self) {
  @QuartzCore.ca_current_media_time()
}

///|
pub impl @TextInput.Clock for MainLoop with fn after(self, seconds, f) {
  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    seconds,
    false,
    block=_ => f(),
  )
  @Foundation.NSRunLoop::main_run_loop().add_timer(
    timer,
    for_mode="kCFRunLoopCommonModes",
  )
  self.timers.retain(t => t.is_valid())
  self.timers.push(timer)
}
