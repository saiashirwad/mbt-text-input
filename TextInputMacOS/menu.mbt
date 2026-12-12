///|
/// Read the child elements of a menu without opening it.
fn Element::menu_children(self : Element) -> Array[Element] {
  guard self.copy("AXChildren") is Some(value) &&
    @CoreFoundation.CFArray::try_from_cftype(value.raw()) is Some(list) else {
    return []
  }
  let out = []
  for i in 0L..<@CoreFoundation.cf_array_count(list).min(64L) {
    if @CoreFoundation.cf_array_get_value(list, i) is Some(raw) &&
      @ApplicationServices.AXUIElement::try_from_cftype(raw) is Some(el) &&
      @Objc2Runtime.CFRetained::retain(el) is Some(owned) {
      out.push(Element(owned))
    }
  }
  out
}

///|
fn Element::plain_paste(self : Element) -> Bool {
  guard self.string("AXMenuItemCmdChar") == Some("V") &&
    self.string("AXTitle") == Some("Paste") &&
    self.copy("AXMenuItemCmdModifiers") is Some(flags) &&
    @CoreFoundation.CFNumber::try_from_cftype(flags.raw()) is Some(number) &&
    self.copy("AXEnabled") is Some(enabled) &&
    @CoreFoundation.CFBoolean::try_from_cftype(enabled.raw()) is Some(flag) &&
    @CoreFoundation.cf_boolean_get_value(flag) else {
    return false
  }
  let bits = Bytes::make(4, b'\xff')
  @CoreFoundation.cf_number_get_value(
    number,
    @CoreFoundation.CFNumberType::int_type(),
    bits,
  ) &&
  bits == b"\x00\x00\x00\x00"
}

///|
/// Resolve the enabled English Edit > Paste command for apps which ignore
/// posted keyboard events. Looking up the action never invokes it. A missing
/// command leaves the injector free to use the normal keyboard path.
pub fn paste_menu_command(pid : Int32) -> (() -> Bool)? {
  let deadline = @QuartzCore.ca_current_media_time() + 0.15
  guard pid > 0 &&
    Element::app(pid) is Some(app) &&
    app.copy("AXMenuBar") is Some(bar) &&
    @ApplicationServices.AXUIElement::try_from_cftype(bar.raw()) is Some(raw) &&
    @Objc2Runtime.CFRetained::retain(raw) is Some(owned) else {
    return None
  }
  for top in Element(owned).limit().menu_children() {
    if @QuartzCore.ca_current_media_time() >= deadline {
      return None
    }
    if top.limit().string("AXTitle") != Some("Edit") {
      continue
    }
    guard top.menu_children() is [menu, ..] else { return None }
    for item in menu.limit().menu_children() {
      if @QuartzCore.ca_current_media_time() >= deadline {
        return None
      }
      if item.limit().plain_paste() {
        return Some(fn() {
          guard attribute("AXPress") is Some(press) else { return false }
          let result = @ApplicationServices.axui_element_perform_action(
            item.0.raw(),
            press,
          ) catch {
            _ => return true
          }
          // A timeout can mean the action already ran. Never press twice.
          result == @ApplicationServices.AXError::success() ||
          result == @ApplicationServices.AXError::cannot_complete()
        })
      }
    }
    break
  }
  None
}
