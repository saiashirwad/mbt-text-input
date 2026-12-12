# mbt-text-input

Put text into the focused field of another macOS app, and know what happened. For MoonBit apps that dictate, expand snippets or paste notes.

| Package | What it does |
| --- | --- |
| `saiashirwad/text-input/TextInput` | Decides when to send, checks the result and restores the clipboard. Pure MoonBit (native and JavaScript) |
| `saiashirwad/text-input/TextInputMacOS` | The real focus, clipboard, keys and main run loop, through `opraying/objc2` |

```moonbit
let injector = @TextInputMacOS.injector()

injector.insert("Hello", outcome => {
  match outcome {
    Inserted(_, _) => () // read back from the field
    Unverified(_, _) => () // sent, but the app can't confirm it
    NotSent(why, _) => keep_for_later(why) // nothing was sent
  }
})
```

Call it on the main thread of an app with a run loop and Accessibility access.

## What an insert does

1. Remembers the app and field that have focus.
2. Waits for ⌃, ⌥ and ⇧ to be let go, so ⌘V isn't read as another shortcut.
3. Looks at the focus again. If it moved, or is a password field, nothing is sent.
4. Writes into the field through Accessibility if it is an AppKit text view. Otherwise it saves the clipboard, puts the text there, checks focus and modifiers once more, and sends ⌘V.
5. Reads the text back. It restores the clipboard as soon as the text is seen, or after half a second.

| Outcome | Meaning | Safe to send again? |
| --- | --- | --- |
| `Inserted` | The field contains the text, and the caret is behind it | No |
| `Unverified` | It was sent. Terminals, web pages and others often can't be read back | No, it may have landed |
| `NotSent` | Nothing was sent, with the reason: `FocusChanged`, `SecureField`, `ModifiersHeld`, … | Yes |

Text is sent at most once. A failed check never leads to a second attempt, and a direct insert falls back to ⌘V only when the app turned it down.

Each outcome also says what the clipboard holds: `Untouched`, `Restored`, `Newer` (someone else wrote to it, and theirs was kept) or `Lost`. Every item returns in every format that could be read, and `Restored` names any that couldn't. A clipboard that can't be read at all is never replaced. The text is marked `org.nspasteboard.TransientType` while it is there and isn't shared with other devices.

### Plain clipboard paste

Use `injector.paste(text, report)` to send ordinary clipboard text with ⌘V in every editor. It waits a 10 ms tick before posting and restores the previous clipboard after 180 ms unless another copy took its place. It skips direct field insertion and readback, so successful dispatch reports `Unverified(Paste, ...)`. Ordinary text may be visible to clipboard managers and Universal Clipboard. Use `insert` for transient clipboard markers and readback.

### Why only AppKit text views are written to directly

Setting `AXSelectedText` in an `NSTextView` works like typing: undo takes it back out. The tests check this. Other toolkits may ignore the request, or apply it without undo, so they get ⌘V.

## Copy the selection

```moonbit
injector.copy_selection(copied => {
  if copied is Text(text, _) {
    quote(text)
  }
})
```

⌘C is sent before the call returns, so you can open a window right after. The clipboard is restored once the app has finished writing to it.

## Choose where the text goes

By default, the text goes to the field that has focus when you call `insert`. If it takes a while to produce, take the target first:

```moonbit
let target = focus.focus().target
// …later
injector.insert(text, into=target.any_field(), report)
```

`any_field` accepts another field in the same app. Without it, the field must be the same too.

`TextInput` takes the focus, clipboard, keys and clock as traits (`FocusContext`, `Clipboard`, `Keys`, `Clock`). Implement `FocusContext` to share an Accessibility client your app already has.

`MacFocus::new(types_anywhere=["com.apple.Terminal"])` names apps that take typed text even when Accessibility shows no text field.

## Limits

- `Unverified` is common. Most apps outside AppKit don't report enough to confirm a paste.
- An app that takes longer than half a second to handle ⌘V can paste the restored clipboard instead. Raise `Timing.confirm` for those.
- If an app answers ⌘C after the timeout, its copy stays on the clipboard, because it looks the same as one the user made.
- ⌘C and ⌘V use the ANSI key positions, so layouts that move C or V (such as Dvorak) get another shortcut.
- Formats that an app promises but doesn't deliver can't be restored.

## Develop

`opraying/objc2` isn't on mooncakes.io, so put a checkout with generated bindings in `vendor/mbt-objc2`.

```sh
export OBJC2_SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
MBT_TARGET=js moon test --target js TextInput
MBT_TARGET=macos moon test --target native TextInput TextInputMacOS
```

The tests use fakes and private pasteboards. They never touch your clipboard, keyboard or focus. Two more checks are also safe to run:

- `moon run --target native examples/look` describes the focused field without changing it.
- `TextInputMacOS/testdata/field.m` is an offscreen helper app for testing Accessibility across processes. Start it, then run the tests with `TEXT_INPUT_FIELD=view:<pid>`. The terminal needs Accessibility access.

Extracted from [Sendpoint](https://github.com/saiashirwad/sendpoint). [MIT](LICENSE).
