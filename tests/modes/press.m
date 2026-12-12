/* Loaded into the test program: presses the window's green button, then Control-Command-F, as a player would. */
#import <Cocoa/Cocoa.h>
static NSWindow *win(void) { for (NSWindow *w in NSApp.windows) if (w.visible && w.frame.size.width > 300) return w; return nil; }
static void say(const char *what) { NSWindow *w = win(); fprintf(stderr, "press: %s -> %s, %.0fx%.0f, menus %d\n", what, w.styleMask ? "window" : "FULL SCREEN", w.frame.size.width, w.frame.size.height, (int)NSApp.mainMenu.numberOfItems); }
static void key(void) { NSEventModifierFlags m = NSEventModifierFlagControl | NSEventModifierFlagCommand; for (int up = 0; up < 2; up++) [NSApp postEvent:[NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint modifierFlags:m timestamp:0 windowNumber:win().windowNumber context:nil characters:@"\x06" charactersIgnoringModifiers:@"f" isARepeat:NO keyCode:3] atStart:NO]; }
#define AT(s, ...) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((s) * 1e9)), dispatch_get_main_queue(), ^{ __VA_ARGS__; })
__attribute__((constructor)) static void start(void) {
    AT(2.0, say("start"); [[win() standardWindowButton:NSWindowZoomButton] performClick:nil]); AT(3.2, say("green button"); key()); AT(4.4, say("Control-Command-F"); key()); AT(5.6, say("Control-Command-F"); key()); AT(6.8, say("Control-Command-F"));
}
