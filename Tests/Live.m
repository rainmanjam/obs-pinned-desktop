// A pair of standalone animated windows for a manual OBS test. In automatic mode
// the test captures ONLY these two window IDs, never the desktop or other apps.
#import <AppKit/AppKit.h>
#import "Pin.h"

@interface PDPin (LiveTest)
- (void)testLayers:(NSArray<PDLayer *> *)layers display:(CGRect)display windows:(NSArray<SCWindow *> *)windows;
@end

@interface PDClock : NSView
@property BOOL second;
@end

@implementation PDClock
- (void)drawRect:(NSRect)dirty
{
    double t = NSProcessInfo.processInfo.systemUptime;
    double phase = fmod(t / (self.second ? 1.9 : 2.7), 1.0);
    CGFloat k = 0.55 + 0.4 * sin(phase * 2 * M_PI);
    NSColor *accent = self.second ? [NSColor colorWithSRGBRed:1 green:0.57 blue:0.29 alpha:1]
                                  : [NSColor colorWithSRGBRed:0.12 green:0.92 blue:0.82 alpha:1];
    [[NSColor colorWithSRGBRed:0.045 green:0.065 blue:0.11 alpha:1] setFill];
    NSRectFill(self.bounds);
    // Solid changing swatch for deterministic pixel sampling.
    [[accent colorWithAlphaComponent:k] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, 70, self.bounds.size.height), NSCompositingOperationSourceOver);
    NSString *name = self.second ? @"B    /    AMBER" : @"A    /    TEAL";
    [name drawAtPoint:NSMakePoint(96, 126)
        withAttributes:@{
            NSFontAttributeName : [NSFont systemFontOfSize:14 weight:NSFontWeightBold],
            NSForegroundColorAttributeName : accent
        }];
    NSString *digits = [NSString stringWithFormat:@"%05.1f", fmod(t, 1000)];
    [digits drawAtPoint:NSMakePoint(94, 46)
         withAttributes:@{
             NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:52 weight:NSFontWeightMedium],
             NSForegroundColorAttributeName : NSColor.whiteColor
         }];
    [accent setFill];
    NSRectFill(NSMakeRect(95, 28, 192 * phase, 4));
}
@end

@interface PDLive : NSObject <NSApplicationDelegate>
@property(strong) NSMutableArray<NSWindow *> *windows;
@property(strong) NSWindow *cover;
@property(strong) PDPin *pin;
@property(strong) NSTimer *timer;
@property BOOL space;
@property BOOL fullscreen;
@property BOOL automatic;
@property int tick;
@end

@implementation PDLive {
    int _before[2], _after[2], _previous[2];
    BOOL _observing, _inBackground, _countingBefore;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    self.windows = [NSMutableArray array];
    if (self.automatic)
        [NSApp activate];
    NSRect screen = NSScreen.screens.firstObject.visibleFrame;
    for (int i = 0; i < (self.fullscreen ? 1 : 2); ++i) {
        NSRect content = NSMakeRect(NSMidX(screen) - 338 + i * 348, NSMidY(screen) - 90, 328, 180);
        NSWindow *window = [[NSWindow alloc]
            initWithContentRect:content
                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                        backing:NSBackingStoreBuffered
                          defer:NO];
        window.releasedWhenClosed = NO;
        window.collectionBehavior =
            NSWindowCollectionBehaviorMoveToActiveSpace | NSWindowCollectionBehaviorFullScreenPrimary;
        window.title = i ? @"Pin test B" : @"Pin test A";
        PDClock *clock = [[PDClock alloc] initWithFrame:(CGRect){CGPointZero, content.size}];
        clock.second = i == 1;
        window.contentView = clock;
        [window orderFrontRegardless];
        if (self.automatic && i == 0)
            [window makeKeyAndOrderFront:nil];
        [self.windows addObject:window];
    }
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.05
                                                  target:self
                                                selector:@selector(advance:)
                                                userInfo:nil
                                                 repeats:YES];
    if (self.automatic) {
        _countingBefore = YES;
        if (self.fullscreen) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                [self.windows.firstObject toggleFullScreen:nil];
            });
        }
        NSInteger delay = self.fullscreen ? 2500 : 1500;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            for (NSWindow *window in self.windows)
                window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
            [self capture];
        });
    }
}

- (void)advance:(NSTimer *)timer
{
    for (NSWindow *window in self.windows)
        [window.contentView display];
    if (!self.automatic)
        return;
    self.tick++;
    if (self.tick == (self.fullscreen ? 96 : 68) && self.pin) {
        @synchronized(self) {
            _countingBefore = NO;
        }
        NSRect rect =
            NSInsetRect(NSUnionRect(self.windows.firstObject.frame, self.windows.lastObject.frame), -8, -8);
        if (self.fullscreen)
            rect = NSMakeRect(NSMidX(rect) - 310, NSMidY(rect) - 120, 620, 240);
        self.cover = [[NSWindow alloc] initWithContentRect:rect
                                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
        self.cover.title = @"Pinned Desktop • Checking background frames";
        self.cover.backgroundColor = [NSColor colorWithSRGBRed:0.05 green:0.07 blue:0.12 alpha:1.0];
        self.cover.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        NSTextField *label = [NSTextField labelWithString:@"Checking for background updates…"];
        label.textColor = NSColor.whiteColor;
        label.font = [NSFont systemFontOfSize:21 weight:NSFontWeightMedium];
        [label sizeToFit];
        label.autoresizingMask = NSViewMinXMargin | NSViewMaxXMargin | NSViewMaxYMargin | NSViewMinYMargin;
        [label setFrameOrigin:NSMakePoint((rect.size.width - label.frame.size.width) / 2,
                                          (rect.size.height - label.frame.size.height) / 2)];
        [self.cover.contentView addSubview:label];
        [self.cover orderFrontRegardless];
        if (self.space) {
            [self.cover makeKeyAndOrderFront:nil];
            [NSApp activate];
            [self.cover toggleFullScreen:nil];
        }
    }
    if (self.tick == (self.fullscreen ? 136 : 104)) {
        _inBackground = !self.windows.firstObject.onActiveSpace && !self.windows.lastObject.onActiveSpace;
        @synchronized(self) {
            _observing = YES;
        }
    }
    if (self.tick == (self.fullscreen ? 202 : 171)) {
        @synchronized(self) {
            _observing = NO;
        }
        _inBackground &= !self.windows.firstObject.onActiveSpace && !self.windows.lastObject.onActiveSpace;
        if (self.fullscreen)
            _inBackground &= (self.windows.firstObject.styleMask & NSWindowStyleMaskFullScreen) != 0;
        if (self.cover.styleMask & NSWindowStyleMaskFullScreen)
            [self.cover toggleFullScreen:nil];
        [self.pin checkFrames];
    }
    if (self.fullscreen && self.tick == 230) {
        [self.cover orderOut:nil];
        if (self.windows.firstObject.styleMask & NSWindowStyleMaskFullScreen)
            [self.windows.firstObject toggleFullScreen:nil];
    }
    if (self.tick >= (self.fullscreen ? 258 : 200)) {
        [self.timer invalidate];
        BOOL passed;
        @synchronized(self) {
            printf("Separate Space confirmed %s\n", _inBackground ? "yes" : "no");
            passed = !self.space || _inBackground;
            for (NSUInteger i = 0; i < self.windows.count; ++i) {
                printf("Window %lu pixel changes before %d, during %d\n", (unsigned long)i + 1, _before[i],
                       _after[i]);
                passed &= _before[i] > 2 && _after[i] > 2;
            }
        }
        printf("%s\n", self.pin.report.UTF8String ?: "No session");
        [self.pin clear];
        for (NSWindow *w in self.windows)
            [w orderOut:nil];
        [self.cover orderOut:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            puts(passed ? "PASS: independently changing windows" : "FAIL: could not verify both windows");
            exit(passed ? 0 : 1);
        });
    }
}

- (void)capture
{
    NSArray *order = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    NSMutableArray *ourRows = [NSMutableArray array];
    for (NSDictionary *row in order) {
        if ([row[(id)kCGWindowOwnerPID] intValue] != getpid())
            continue;
        for (NSWindow *window in self.windows)
            if (window.windowNumber == [row[(id)kCGWindowNumber] integerValue])
                [ourRows addObject:row];
    }
    NSScreen *screen = self.windows.firstObject.screen;
    CGRect display = CGDisplayBounds([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue]);
    NSArray<PDLayer *> *layers = PDLayout(ourRows, display, -1, NO);
    if (self.fullscreen)
        layers = PDFullSizeWindow(layers, display);
    CGRect fullFrame = layers.firstObject.bounds;
    if (layers.count != self.windows.count ||
        (self.fullscreen && (!(self.windows.firstObject.styleMask & NSWindowStyleMaskFullScreen) ||
                             fullFrame.size.width < 0.95 * display.size.width ||
                             fullFrame.size.height < 0.95 * display.size.height))) {
        NSLog(@"Test window setup failed. Found %lu, Quartz rows %lu, display %@, own rows %@",
              (unsigned long)layers.count, (unsigned long)order.count, NSStringFromRect(display), ourRows);
        for (NSWindow *w in self.windows)
            NSLog(@"Test window %ld visible=%d active=%d frame=%@", (long)w.windowNumber, w.visible,
                  w.onActiveSpace, NSStringFromRect(w.frame));
        exit(1);
    }
    if (self.fullscreen)
        NSLog(@"Testing a full-screen window with frame %@ on display %@",
              NSStringFromRect(layers.firstObject.bounds), NSStringFromRect(display));
    // Same geometry as the production capture, limited to a 1x output for this test.
    __weak PDLive *weak = self;
    self.pin = [[PDPin alloc] initWithCanvas:display.size
                                      output:^(CVPixelBufferRef buffer) {
                                          PDLive *test = weak;
                                          if (!buffer || !test)
                                              return;
                                          if (CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly))
                                              return;
                                          @synchronized(test) {
                                              for (NSUInteger i = 0; i < layers.count; i++) {
                                                  CGRect box = layers[i].bounds;
                                                  int x = CGRectGetMinX(box) - display.origin.x + 35;
                                                  int y = CGRectGetMidY(box) - display.origin.y;
                                                  if (x < 0 || y < 0 || x >= (int)CVPixelBufferGetWidth(buffer) ||
                                                      y >= (int)CVPixelBufferGetHeight(buffer))
                                                      continue;
                                                  uint8_t *p = (uint8_t *)CVPixelBufferGetBaseAddress(buffer) +
                                                               y * CVPixelBufferGetBytesPerRow(buffer) + x * 4;
                                                  int value = p[0] + p[1] + p[2];
                                                  if (abs(value - test->_previous[i]) > 5) {
                                                      if (test->_observing)
                                                          test->_after[i]++;
                                                      else if (test->_countingBefore)
                                                          test->_before[i]++;
                                                  }
                                                  test->_previous[i] = value;
                                              }
                                          }
                                          CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
                                      }
                                     refresh:^{
                                     }];
    [SCShareableContent
        getCurrentProcessShareableContentWithCompletionHandler:^(SCShareableContent *content, NSError *error) {
            if (error) {
                NSLog(@"Unable to read test windows: %@", error);
                exit(1);
            }
            [self.pin testLayers:layers display:display windows:content.windows];
        }];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app
{
    return YES;
}
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        PDLive *demo = [PDLive new];
        demo.fullscreen = argc == 2 && !strcmp(argv[1], "--fullscreen");
        demo.space = demo.fullscreen || (argc == 2 && !strcmp(argv[1], "--space"));
        demo.automatic = demo.space || (argc == 2 && !strcmp(argv[1], "--cover"));
        app.delegate = demo;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
}
