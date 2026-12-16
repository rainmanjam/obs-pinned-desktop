// Test artwork only. The installed OBS plugin does all screen capture and recording.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <unistd.h>

extern int CGSMainConnectionID(void);
extern CFArrayRef CGSCopySpacesForWindows(int, int, CFArrayRef);

// Build expected button identifiers independently from the OBS source.
// The Lua driver may only press the one matching the helper's own window.
static NSString *choiceKey(NSString *display, pid_t pid, NSNumber *number)
{
    NSArray *locations =
        CFBridgingRelease(CGSCopySpacesForWindows(CGSMainConnectionID(), 7, (__bridge CFArrayRef) @[ number ]));
    return [NSString stringWithFormat:@"choose_%@_%@_%d_%@", display, locations.firstObject ?: @0, pid, number];
}

static NSTimeInterval now(void) { return NSProcessInfo.processInfo.systemUptime; }
static NSString *readFlag(NSString *name)
{
    return [[NSString stringWithContentsOfFile:name encoding:NSUTF8StringEncoding error:NULL]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static void signalFile(NSString *name, NSString *value)
{
    [value writeToFile:name atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static CGDirectDisplayID displayID(NSScreen *screen)
{
    return [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
}
static NSColor *rgb(int h)
{
    return [NSColor colorWithSRGBRed:((h >> 16) & 255) / 255.0
                               green:((h >> 8) & 255) / 255.0
                                blue:(h & 255) / 255.0
                               alpha:1];
}
static void rect(NSRect r, int color, CGFloat radius)
{
    [rgb(color) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
static void text(NSString *s, CGFloat y, CGFloat size, NSFontWeight weight, int color)
{
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName : rgb(color)
    };
    [s drawAtPoint:NSMakePoint(960 - [s sizeWithAttributes:attrs].width / 2, y) withAttributes:attrs];
}

@interface CenterClock : NSView
@property double start;
@property int tick;
@property BOOL active;
@end
@implementation CenterClock
- (BOOL)isFlipped
{
    return YES;
}
- (BOOL)isOpaque
{
    return YES;
}
- (void)drawRect:(NSRect)dirty
{
    NSAffineTransform *t = NSAffineTransform.transform;
    [t scaleXBy:self.bounds.size.width / 1920.0 yBy:self.bounds.size.height / 1080.0];
    [t concat];
    int accent = self.active ? 0x4FE3C2 : 0xFFAE62;
    rect(NSMakeRect(0, 0, 1920, 1080), 0x0C1524, 0);
    text(@"PINNED DESKTOP      /      OBS STUDIO", 110, 28, NSFontWeightSemibold, 0xA0B6CD);
    rect(NSMakeRect(630, 209, 660, 96), accent, 48);
    text(self.active ? @"Clock Space active" : @"Other desktop active", 229, 41, NSFontWeightSemibold, 0x0C1524);
    int tick = self.tick;
    NSString *timer =
        [NSString stringWithFormat:@"%02d:%02d.%02d", tick / 1200, (tick / 20) % 60, (tick % 20) * 5];
    text(timer, 322, 226, NSFontWeightMedium, 0xF6FAFC);
    rect(NSMakeRect(450, 640, 1020, 14), 0x283D54, 7);
    double pos = 450 + 1020 * (0.5 - 0.5 * cos(2 * M_PI * (tick % 80) / 80.0));
    rect(NSMakeRect(pos - 20, 627, 40, 40), accent, 20);
    for (int i = 0; i < 16; i++) {
        rect(NSMakeRect(484 + 60 * i, 774, 52, 52), tick & (1 << (15 - i)) ? 0xF6FAFC : 0x253B50, 8);
    }
    text([NSString stringWithFormat:@"Center display     /     Full screen     /     Tick %05d", tick], 905, 32,
         NSFontWeightMedium, 0xA0B6CD);
}
@end

@interface CenterApp : NSObject <NSApplicationDelegate>
@property(strong) NSWindow *win;
@property(strong) NSWindow *alternate;
@property(strong) NSScreen *center;
@property(strong) CenterClock *clock;
@property(strong) NSTimer *timer;
@property(strong) NSRunningApplication *other;
@property BOOL desktop;
@property int state;
@property NSTimeInterval began;
@property NSTimeInterval transition;
@property NSTimeInterval sampleStart;
@property FILE *csv;
@end

@implementation CenterApp
- (void)showWindow
{
    [self.win makeKeyAndOrderFront:nil];
    [self.win orderFrontRegardless];
    [self.win setFrame:NSMakeRect(NSMidX(self.center.visibleFrame) - 368, NSMidY(self.center.visibleFrame) - 216,
                                  736, 432)
               display:YES];
    [NSApp activate];
}
- (void)bringOther
{
    if (!self.other || self.other.terminated)
        return;
    [NSApp yieldActivationToApplication:self.other];
    BOOL launched = [self.other activateFromApplication:NSRunningApplication.currentApplication
                                                options:NSApplicationActivateAllWindows];
    NSLog(@"Activating %@, request sent %d", self.other.localizedName, launched);
    if ([self.other.bundleURL.pathExtension isEqual:@"app"]) {
        NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
        config.activates = YES;
        config.createsNewApplicationInstance = NO;
        [NSWorkspace.sharedWorkspace openApplicationAtURL:self.other.bundleURL
                                            configuration:config
                                        completionHandler:^(NSRunningApplication *app, NSError *err) {
                                            if (err)
                                                NSLog(@"%@", err);
                                        }];
    }
}
- (void)showAlternateSpace
{
    NSLog(@"Requesting a separate temporary full-screen Space on center display");
    self.alternate = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 740, 400)
                                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO
                                                    screen:self.center];
    self.alternate.title = @"Other Space — OBS recording test";
    self.alternate.backgroundColor = rgb(0x192842);
    self.alternate.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    NSTextField *label = [NSTextField labelWithString:@"Other Space active  •  Checking the recording"];
    label.font = [NSFont systemFontOfSize:25 weight:NSFontWeightMedium];
    label.textColor = rgb(0xFFAE62);
    [label sizeToFit];
    [label setFrameOrigin:NSMakePoint(370 - label.frame.size.width / 2, 185)];
    label.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin | NSViewMinYMargin;
    [self.alternate.contentView addSubview:label];
    [self.alternate orderFrontRegardless];
    [self.alternate setFrame:NSMakeRect(NSMidX(self.center.frame) - 370, NSMidY(self.center.frame) - 200, 740, 400)
                     display:YES];
    [self.alternate makeKeyAndOrderFront:nil];
    [NSApp activate];
    [self.alternate toggleFullScreen:nil];
}
- (void)applicationDidFinishLaunching:(NSNotification *)n
{
    NSArray *screens = [NSScreen.screens sortedArrayUsingComparator:^NSComparisonResult(NSScreen *a, NSScreen *b) {
        return [@(NSMidX(a.frame)) compare:@(NSMidX(b.frame))];
    }];
    if (screens.count != 3) {
        NSLog(@"Expected three displays");
        exit(2);
    }
    self.center = screens[1];
    CGDirectDisplayID display = displayID(self.center);
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
    NSString *key = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
    CFRelease(uuid);
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--center-uuid"]) {
        puts(key.UTF8String);
        exit(0);
    }
    if (![readFlag(@"display") isEqual:key]) {
        NSLog(@"Center display mismatch");
        exit(2);
    }
    NSLog(@"Center %@, id %u, bounds %@", self.center.localizedName, display,
          NSStringFromRect(CGDisplayBounds(display)));
    self.win = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 736, 432)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable
                    backing:NSBackingStoreBuffered
                      defer:NO
                     screen:self.center];
    self.win.releasedWhenClosed = NO;
    self.win.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    self.win.title = self.desktop ? @"Other desktop — OBS test" : @"Center monitor test clock";
    if (self.desktop) {
        self.win.backgroundColor = rgb(0x13233B);
        NSTextField *label = [NSTextField labelWithString:@"Other desktop active"];
        label.font = [NSFont systemFontOfSize:32 weight:NSFontWeightMedium];
        label.textColor = rgb(0xFFAE62);
        [label sizeToFit];
        [label setFrameOrigin:NSMakePoint(368 - label.frame.size.width / 2, 200)];
        [self.win.contentView addSubview:label];
    } else {
        self.clock = [CenterClock new];
        self.win.contentView = self.clock;
        self.csv = fopen("activity.csv", "w");
        if (!self.csv)
            exit(2);
        fprintf(self.csv, "uptime,tick,active,fullscreen,display,window\n");
        self.other =
            [NSRunningApplication runningApplicationWithProcessIdentifier:readFlag(@"desktop.pid").intValue];
    }
    [self showWindow];
    self.began = now();
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.05
                                                  target:self
                                                selector:@selector(advance:)
                                                userInfo:nil
                                                 repeats:YES];
}
- (void)finish:(NSString *)reason
{
    if (self.state == 99)
        return;
    self.state = 99;
    NSLog(@"%@", reason);
    signalFile(@"stop", @"stop");
    signalFile(@"finish", reason);
    if (self.csv) {
        fclose(self.csv);
        self.csv = NULL;
    }
    [self.timer invalidate];
    if (self.win.styleMask & NSWindowStyleMaskFullScreen)
        [self.win toggleFullScreen:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self.win orderOut:nil];
        [NSApp terminate:nil];
    });
}
- (BOOL)frontWindowMatches
{
    CGRect box = CGDisplayBounds(displayID(self.center));
    NSArray *rows = CFBridgingRelease(
        CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, 0));
    for (NSDictionary *d in rows) {
        if ([d[(id)kCGWindowLayer] integerValue] != 0 || [d[(id)kCGWindowAlpha] doubleValue] <= 0)
            continue;
        CGRect b;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)d[(id)kCGWindowBounds], &b))
            continue;
        CGRect on = CGRectIntersection(b, box);
        if (on.size.width < .95 * box.size.width || on.size.height < .95 * box.size.height)
            continue;
        return [d[(id)kCGWindowOwnerPID] intValue] == getpid() &&
               [d[(id)kCGWindowNumber] integerValue] == self.win.windowNumber;
    }
    return NO;
}
- (void)advance:(NSTimer *)timer
{
    double t = now(), elapsed = t - self.began;
    BOOL active = self.win.onActiveSpace;
    BOOL full = (self.win.styleMask & NSWindowStyleMaskFullScreen) != 0;
    if (self.desktop) {
        if (elapsed > 60 || readFlag(@"finish")) {
            [NSApp terminate:nil];
            return;
        }
        if (self.state == 0 && elapsed > 0.6) {
            if (displayID(self.win.screen) != displayID(self.center))
                [self showWindow];
            else if (active) {
                signalFile(@"desktop.pid", @(getpid()).stringValue);
                self.state = 1;
            }
        }
        if (self.state == 1 && readFlag(@"switch")) {
            self.state = 2;
            [NSApp activate];
            [self.win makeKeyAndOrderFront:nil];
            NSLog(@"Activation requested, active Space %d, display %u", active, displayID(self.win.screen));
        }
        if (self.state == 2 && active && !full && displayID(self.win.screen) == displayID(self.center)) {
            signalFile(@"desktop.active", @"yes");
            self.state = 3;
        }
        if (self.state == 3 && readFlag(@"return")) {
            self.other =
                [NSRunningApplication runningApplicationWithProcessIdentifier:readFlag(@"return").intValue];
            [self bringOther];
            self.state = 4;
        }
        return;
    }
    self.clock.tick = (int)floor(elapsed * 20);
    self.clock.active = active;
    [self.clock display];
    fprintf(self.csv, "%.4f,%d,%d,%d,%u,%ld\n", t, self.clock.tick, active, full, displayID(self.win.screen),
            (long)self.win.windowNumber);
    fflush(self.csv);
    NSString *obs = readFlag(@"state");
    if (elapsed > 47 || [obs isEqual:@"failed"]) {
        [self finish:@"Test timeout or OBS error"];
        return;
    }
    if (self.state == 0 && elapsed > .7) {
        if (displayID(self.win.screen) != displayID(self.center)) {
            [self showWindow];
            return;
        }
        [self.win toggleFullScreen:nil];
        self.state = 1;
    } else if (self.state == 1 && elapsed > 2.5) {
        if (!full || !active || displayID(self.win.screen) != displayID(self.center) ||
            ![self frontWindowMatches]) {
            [self finish:@"Clock did not occupy the center monitor, no pin requested"];
            return;
        }
        if (![obs isEqual:@"ready"]) {
            [self finish:@"OBS not ready"];
            return;
        }
        if (readFlag(@"picker")) {
            [self bringOther];
            signalFile(@"switch", @"1");
            self.transition = t;
            self.state = 10;
            return;
        }
        NSLog(@"Requesting pin for window %ld, frame %@", (long)self.win.windowNumber,
              NSStringFromRect(self.win.frame));
        signalFile(@"pin", @(self.win.windowNumber).stringValue);
        self.state = 2;
    } else if (self.state == 10 && t - self.transition > 1.8 && !active && full && readFlag(@"desktop.active")) {
        NSLog(@"Clock Space inactive, regular desktop active. Requesting off-screen pin for #%ld",
              (long)self.win.windowNumber);
        NSString *key = readFlag(@"display");
        signalFile(@"target", choiceKey(key, getpid(), @(self.win.windowNumber)));
        NSMutableArray *candidates = [NSMutableArray array];
        NSArray *rows = CFBridgingRelease(
            CGWindowListCopyWindowInfo(kCGWindowListOptionAll | kCGWindowListExcludeDesktopElements, 0));
        CGRect display = CGDisplayBounds(displayID(self.center));
        for (NSDictionary *row in rows) {
            if ([row[(id)kCGWindowLayer] intValue] != 0)
                continue;
            CGRect r;
            if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)row[(id)kCGWindowBounds], &r))
                continue;
            if (!CGRectEqualToRect(r, display))
                continue;
            [candidates addObject:choiceKey(key, [row[(id)kCGWindowOwnerPID] intValue], row[(id)kCGWindowNumber])];
        }
        signalFile(@"candidates", [candidates componentsJoinedByString:@","]);
        signalFile(@"pin", @(self.win.windowNumber).stringValue);
        self.state = 11;
    } else if (self.state == 11 && [obs isEqual:@"recording"]) {
        if (active || !full) {
            [self finish:@"Clock became active before recording"];
            return;
        }
        self.sampleStart = t;
        self.state = 5;
    } else if (self.state == 2 && [obs isEqual:@"recording"]) {
        self.transition = t;
        self.state = 3;
    } else if (self.state == 3 && t - self.transition >= 3.5) {
        [self bringOther];
        signalFile(@"switch", @"1");
        self.transition = t;
        self.state = 4;
    } else if (self.state == 4) {
        BOOL alternateReady = self.alternate && self.alternate.onActiveSpace &&
                              displayID(self.alternate.screen) == displayID(self.center) &&
                              (self.alternate.styleMask & NSWindowStyleMaskFullScreen);
        if (!active && full && (alternateReady || (!self.alternate && readFlag(@"desktop.active")))) {
            NSLog(@"Clock Space inactive, %@ active",
                  alternateReady ? @"second full-screen Space" : @"regular desktop");
            self.sampleStart = t;
            self.state = 5;
        } else if (!self.alternate && t - self.transition > 2.2) {
            [self showAlternateSpace];
        } else if (t - self.transition > 7)
            [self finish:@"Could not confirm desktop switch"];
    } else if (self.state == 5) {
        if (active || !full || (self.win.screen && displayID(self.win.screen) != displayID(self.center))) {
            [self finish:@"Unexpected Space change during measurement"];
            return;
        }
        if (t - self.sampleStart >= 9) {
            if (self.alternate)
                [self.alternate toggleFullScreen:nil];
            else
                signalFile(@"return", @(getpid()).stringValue);
            self.transition = t;
            self.state = 6;
        }
    } else if (self.state == 6) {
        if (active && full) {
            NSLog(@"Returned to clock Space");
            self.transition = t;
            self.state = 7;
        } else if (t - self.transition > 4)
            [self finish:@"Return to clock Space not confirmed"];
        else if (t - self.transition > 1.4) {
            [NSApp activate];
            [self.win makeKeyAndOrderFront:nil];
        }
    } else if (self.state == 7 && t - self.transition >= 3) {
        signalFile(@"stop", @"stop");
        self.state = 8;
    } else if (self.state == 8 && [obs isEqual:@"done"])
        [self finish:@"Finished"];
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        CenterApp *delegate = [CenterApp new];
        delegate.desktop = argc == 2 && !strcmp(argv[1], "--desktop");
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
}
