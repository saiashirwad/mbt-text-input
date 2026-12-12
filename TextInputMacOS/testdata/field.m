// An app with one text field, for field_wbtest.mbt. Its window is parked
// offscreen and can't become key, and it never activates. SIGUSR1 undoes the
// last change and prints the text.
//
//   clang -fobjc-arc -framework Cocoa field.m -o field && ./field view
//
// Kinds: view, readonly, secure, textfield.
#import <Cocoa/Cocoa.h>

static NSView *field;

@interface ParkedWindow : NSWindow
@end
@implementation ParkedWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
- (NSRect)constrainFrameRect:(NSRect)r toScreen:(NSScreen *)s { return r; }
@end

@interface FieldApp : NSApplication
@end
@implementation FieldApp
- (id)accessibilityFocusedUIElement {
  return [field isKindOfClass:NSTextField.class] ? [(NSTextField *)field cell]
                                                 : field;
}
@end

int main(int argc, const char **argv) {
  @autoreleasepool {
    NSString *kind = argc > 1 ? @(argv[1]) : @"view";
    [FieldApp sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    NSWindow *window = [[ParkedWindow alloc]
        initWithContentRect:NSMakeRect(-30000, -30000, 300, 100)
                  styleMask:NSWindowStyleMaskBorderless
                    backing:NSBackingStoreBuffered
                      defer:NO];
    NSText *editor = nil;
    if ([kind isEqual:@"secure"] || [kind isEqual:@"textfield"]) {
      Class c = [kind isEqual:@"secure"] ? NSSecureTextField.class
                                         : NSTextField.class;
      NSTextField *f = [[c alloc] initWithFrame:NSMakeRect(0, 0, 300, 24)];
      f.stringValue = @"hello world";
      [window.contentView addSubview:f];
      [window makeFirstResponder:f];
      field = f;
      editor = f.currentEditor;
    } else {
      NSTextView *t =
          [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
      t.allowsUndo = YES;
      t.string = @"hello world";
      t.editable = ![kind isEqual:@"readonly"];
      [window.contentView addSubview:t];
      [window makeFirstResponder:t];
      field = t;
      editor = t;
    }
    editor.selectedRange = NSMakeRange(6, 5);
    [window orderFrontRegardless];
    signal(SIGUSR1, SIG_IGN);
    dispatch_source_t undo = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(undo, ^{
      printf("before undo: %s\n", editor.string.UTF8String);
      [[(NSTextView *)editor undoManager] undo];
      printf("after undo: %s\n", editor.string.UTF8String);
      fflush(stdout);
    });
    dispatch_resume(undo);
    printf("%d\n", getpid());
    fflush(stdout);
    [NSApp run];
  }
}
