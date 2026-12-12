///|
test "plain paste stages ordinary text for one tick then restores after 180 ms" {
  let d = desk(field(direct=Sent))
  d.on_lend = () => abort("must use plain clipboard text")
  let results = []
  d.injector().paste("hello", o => results.push(o))
  assert_eq(d.plain(), Some("hello"))
  assert_eq(d.pastes, 0)
  let observed = []
  d.at(0.015, () => observed.push((d.pastes, d.plain())))
  d.at(0.185, () => observed.push((d.pastes, d.plain())))
  d.run()
  assert_eq(observed, [(1, Some("hello")), (1, Some("hello"))])
  assert_eq(d.field.direct_calls, 0)
  assert_eq(d.field.text, "hello")
  assert_eq(d.board, mixed)
  assert_eq(d.now, 0.19)
  assert_eq(results, [Unverified(Paste, restored())])
}

///|
test "a copy made during the restore delay wins" {
  let d = desk(field())
  let results = []
  d.injector().paste("hello", o => results.push(o))
  d.at(0.08, () => d.put("new"))
  d.run()
  assert_eq(d.plain(), Some("new"))
  assert_eq(results, [Unverified(Paste, Newer)])
}

///|
test "a different app cannot receive a pending paste" {
  let d = desk(field())
  let results = []
  d.injector().paste("hello", o => results.push(o))
  d.pid += 1
  d.run()
  assert_eq(d.pastes, 0)
  assert_eq(d.board, mixed)
  assert_eq(results, [NotSent(FocusChanged, restored())])
}

///|
test "paste waits for Option release and stops if the clipboard changes" {
  let d = desk(field())
  d.held = true
  let results = []
  d.injector().paste("hello", o => results.push(o))
  d.at(0.05, () => d.put("new"))
  d.at(0.1, () => d.held = false)
  d.run()
  assert_eq(d.pastes, 0)
  assert_eq(d.plain(), Some("new"))
  assert_eq(results, [NotSent(ClipboardBusy, Newer)])
}

///|
test "plain paste refuses secure targets before staging any text" {
  let d = desk(field(secure=true))
  let results = []
  d.injector().paste("hello", o => results.push(o))
  d.run()
  assert_eq(d.saves, 0)
  assert_eq(d.pastes, 0)
  assert_eq(results, [NotSent(SecureField, Untouched)])
}
