///|
/// Accessibility calls on one element. Each is a message to another process, so
/// each gets a short timeout instead of the system's six seconds.

///|
let ax_timeout : Double = 0.1

///|
priv struct Element(@Objc2Runtime.CFRetained[@ApplicationServices.AXUIElement])

///|
fn attribute(name : String) -> @CoreFoundation.CFString? {
  @Objc2Runtime.cfstring_from_string(name).map(s => {
    @CoreFoundation.CFString::from_cftype(s.raw())
  })
}

///|
fn Element::limit(self : Element) -> Element {
  ignore(
    @ApplicationServices.axui_element_set_messaging_timeout(
      self.0.raw(),
      ax_timeout,
    ) catch {
      _ => @ApplicationServices.AXError::failure()
    },
  )
  self
}

///|
fn Element::app(pid : Int32) -> Element? {
  let app = @ApplicationServices.axui_element_create_application(pid) catch {
    _ => None
  }
  app.map(el => Element(el).limit())
}

///|
fn Element::copy(
  self : Element,
  name : String,
) -> @Objc2Runtime.CFRetained[@Objc2Runtime.CFType]? {
  guard attribute(name) is Some(name) else { return None }
  @ApplicationServices.axui_element_copy_attribute_value(self.0.raw(), name) catch {
    _ => None
  }
}

///|
fn Element::focused(self : Element) -> Element? {
  guard self.copy("AXFocusedUIElement") is Some(found) &&
    @ApplicationServices.AXUIElement::try_from_cftype(found.raw()) is Some(el) else {
    return None
  }
  @Objc2Runtime.CFRetained::retain(el).map(el => Element(el).limit())
}

///|
fn to_text(value : @Objc2Runtime.CFRetained[@Objc2Runtime.CFType]) -> String? {
  let raw = value.raw()
  if @CoreFoundation.cf_get_type_id(raw) ==
    @CoreFoundation.cf_string_get_type_id() {
    Some(@Objc2Runtime.cfstring_to_string(raw))
  } else {
    None
  }
}

///|
fn Element::string(self : Element, name : String) -> String? {
  self.copy(name).bind(to_text)
}

///|
fn Element::settable(self : Element, name : String) -> Bool {
  guard attribute(name) is Some(name) else { return false }
  let (error, settable) = @ApplicationServices.axui_element_is_attribute_settable(
    self.0.raw(),
    name,
  ) catch {
    _ => return false
  }
  error == @ApplicationServices.AXError::success() && settable
}

///|
fn int_at(bytes : Bytes, offset : Int32) -> Int64 {
  let mut n = 0UL
  for i = 7; i >= 0; i = i - 1 {
    n = (n << 8) | bytes[offset + i].to_uint64()
  }
  n.reinterpret_as_int64()
}

///|
/// Read a `CFRange` attribute as start and length.
fn Element::range(self : Element, name : String) -> (Int32, Int32)? {
  guard self.copy(name) is Some(value) &&
    @ApplicationServices.AXValue::try_from_cftype(value.raw()) is Some(range) else {
    return None
  }
  let bytes = Bytes::make(16, b'\x00')
  let ok = @ApplicationServices.ax_value_get_value(
    range,
    @ApplicationServices.AXValueType::cf_range(),
    bytes,
  ) catch {
    _ => false
  }
  let (start, length) = (int_at(bytes, 0), int_at(bytes, 8))
  if ok && in_int(start) && in_int(length) {
    Some((start.to_int(), length.to_int()))
  } else {
    None
  }
}

///|
/// `NSNotFound` and other answers that can't be an index are not one.
fn in_int(n : Int64) -> Bool {
  n >= 0L && n <= 0x7fffffffL
}

///|
fn make_range(
  start : Int32,
  length : Int32,
) -> @Objc2Runtime.CFRetained[@ApplicationServices.AXValue]? {
  guard @CoreFoundation.cf_data_create_mutable(16L) is Some(data) else {
    return None
  }
  let raw = data.raw()
  @CoreFoundation.cf_data_set_length(raw, 16L)
  let at = @CoreFoundation.cf_data_get_mutable_byte_ptr(raw)
  at.write_i64(start.to_int64(), offset=0L)
  at.write_i64(length.to_int64(), offset=8L)
  @ApplicationServices.ax_value_create(
    @ApplicationServices.AXValueType::cf_range(),
    at,
  ) catch {
    _ => None
  }
}

///|
impl @TextInput.FieldText for Element with fn caret(self) {
  guard self.range("AXSelectedTextRange") is Some((start, length)) &&
    self.copy("AXNumberOfCharacters") is Some(count) &&
    @CoreFoundation.CFNumber::try_from_cftype(count.raw()) is Some(count) else {
    return None
  }
  let total = @CoreFoundation.cf_number_get_i64(count)
  guard in_int(total) else { return None }
  Some({ start, length, total: total.to_int(), })
}

///|
impl @TextInput.FieldText for Element with fn read(self, start~, length~) {
  guard attribute("AXStringForRange") is Some(name) &&
    make_range(start, length) is Some(range) else {
    return None
  }
  let text = @ApplicationServices.axui_element_copy_parameterized_attribute_value(
    self.0.raw(),
    name,
    range.raw(),
  ) catch {
    _ => None
  }
  text.bind(to_text)
}

///|
/// Whether this is an AppKit text view: no other toolkit has the attribute.
fn Element::is_text_view(self : Element) -> Bool {
  self.string("AXRole") == Some("AXTextArea") &&
  self.range("AXSharedCharacterRange") is Some(_)
}

///|
/// Only AppKit's text view is known to insert like typing does: its undo takes
/// the text back out. Elsewhere the attribute may skip undo, or be ignored.
impl @TextInput.FieldText for Element with fn insert(self, text) {
  guard self.is_text_view() &&
    self.settable("AXSelectedText") &&
    attribute("AXSelectedText") is Some(name) &&
    attribute(text) is Some(value) else {
    return Refused
  }
  let error = @ApplicationServices.axui_element_set_attribute_value(
    self.0.raw(),
    name,
    value,
  ) catch {
    _ => return Refused
  }
  // These say the request was turned down. Any other error, above all a
  // timeout, leaves open whether it was carried out.
  if error == @ApplicationServices.AXError::attribute_unsupported() ||
    error == @ApplicationServices.AXError::illegal_argument() ||
    error == @ApplicationServices.AXError::invalid_ui_element() ||
    error == @ApplicationServices.AXError::not_implemented() ||
    error == @ApplicationServices.AXError::api_disabled() {
    Refused
  } else {
    Sent
  }
}
