// Local integration test only. These declarations are never linked into the OBS plugin.
// Resolve ordinary desktops on the center display, and place only the test apps' own windows.
#import <AppKit/AppKit.h>
#import <unistd.h>

extern int CGSMainConnectionID(void);
extern CFArrayRef CGSCopyManagedDisplaySpaces(int);
extern CFArrayRef CGSCopySpacesForWindows(int, int, CFArrayRef);
extern void CGSMoveWindowsToManagedSpace(int, CFArrayRef, uint64_t);

static int connection;
static NSString *centerKey;
static CGDirectDisplayID centerID;
static NSNumber *source, *destination;
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
static NSString *readFlag(NSString *path)
{
    return [[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
static void flag(NSString *path, NSString *value)
{
    [value writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static CGDirectDisplayID displayID(NSScreen *screen)
{
    return [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
}
static NSDictionary *centerSpaces(void)
{
    NSArray *list = CFBridgingRelease(CGSCopyManagedDisplaySpaces(connection));
    for (NSDictionary *m in list)
        if ([m[@"Display Identifier"] isEqual:centerKey])
            return m;
    return nil;
}
static NSArray *ordinary(NSDictionary *m)
{
    NSMutableArray *ids = [NSMutableArray array];
    for (NSDictionary *s in m[@"Spaces"])
        if ([s[@"type"] intValue] == 0)
            [ids addObject:s[@"ManagedSpaceID"]];
    return ids;
}
static NSArray *places(NSWindow *w)
{
    NSArray *ids = @[ @(w.windowNumber) ];
    return CFBridgingRelease(CGSCopySpacesForWindows(connection, 7, (__bridge CFArrayRef)ids));
}
static void activateCompanion(pid_t pid)
{
    NSRunningApplication *other = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (![other.bundleIdentifier hasPrefix:@"local.obs-screens.Multi"])
        return;
    [NSApp yieldActivationToApplication:other];
    [other activateFromApplication:NSRunningApplication.currentApplication
                           options:NSApplicationActivateAllWindows];
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = YES;
    config.createsNewApplicationInstance = NO;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:other.bundleURL
                                        configuration:config
                                    completionHandler:^(NSRunningApplication *app, NSError *err) {
                                        if (err)
                                            NSLog(@"%@", err);
                                    }];
}

static NSColor *rgb(int h)
{
    return [NSColor colorWithSRGBRed:((h >> 16) & 255) / 255.0
                               green:((h >> 8) & 255) / 255.0
                                blue:(h & 255) / 255.0
                               alpha:1];
}
static void box(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r, int color)
{
    [rgb(color) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, w, h) xRadius:r yRadius:r] fill];
}
static void label(NSString *s, CGFloat x, CGFloat y, CGFloat size, NSFontWeight weight, int color)
{
    [s drawAtPoint:NSMakePoint(x, y)
        withAttributes:@{
            NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:size weight:weight],
            NSForegroundColorAttributeName : rgb(color)
        }];
}

// All three are separate borderless, normal-level windows. Coordinates here are 1080p output pixels.
static const CGRect positions[] = {{{72, 84}, {840, 900}}, {{936, 84}, {912, 426}}, {{936, 558}, {912, 426}}};
static const int colors[] = {0x49E5C0, 0xFFAF61, 0xAE9AFF};
static const int offsets[] = {0, 900, 1800};
@interface Chart : NSView
@property int index;
@property int tick;
@property BOOL active;
@end
@implementation Chart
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
    int i = self.index, k = self.tick, c = colors[i];
    CGFloat w = positions[i].size.width, h = positions[i].size.height;
    NSAffineTransform *transform = NSAffineTransform.transform;
    [transform scaleXBy:self.bounds.size.width / w yBy:self.bounds.size.height / h];
    [transform concat];
    box(0, 0, w, h, 0, c);
    box(8, 8, w - 16, h - 16, 0, 0x0D1725);
    label((@[ @"A    /    ORBIT", @"B    /    SIGNAL", @"C    /    LEVELS" ])[i], 46, 40, 27, NSFontWeightBold, c);
    int badge = self.active ? 0x4FE3C2 : 0xFFAE62;
    box(w - 264, 31, 220, 52, 26, badge);
    label(self.active ? @"Desktop 3 active" : @"Desktop 5 active", w - 238, 43, 22, NSFontWeightSemibold,
          0x0C1524);
    double t = (k - offsets[i]) / 20.0;
    NSString *clock = [NSString stringWithFormat:@"%02d:%02d.%02d", k / 1200, (k / 20) % 60, (k % 20) * 5];
    if (i == 0) {
        for (int j = 0; j < 100; j++) {
            double a = j * M_PI / 50, size = j % 5 ? 5 : 11;
            box(420 + 256 * sin(a) - size / 2, 418 - 256 * cos(a) - size / 2, size, size, size / 2,
                j % 5 ? 0x32455A : 0x668095);
        }
        for (int j = 0; j < 34; j++) {
            double a = 2 * M_PI * t / 4 - j * .055, size = 32 - j * .85;
            box(420 + 222 * sin(a) - size / 2, 418 - 222 * cos(a) - size / 2, size, size, size / 2, c);
        }
        label(clock, 245, 370, 81, NSFontWeightMedium, 0xF8FBFF);
    } else {
        label(clock, 44, 155, 86, NSFontWeightMedium, 0xF8FBFF);
        for (int j = 0; j < 33; j++) {
            double u = j / 32.0, v = i == 1 ? sin(u * 10 - t * 4) : sin(u * 4 + t * 3) * cos(u * 9 - t * 2);
            double y = i == 1 ? 189 + 65 * v : 265 - (98 + 79 * v);
            box(490 + 11.5 * j, y, 7.5, i == 1 ? 24 : 265 - y, 3.75, c);
        }
    }
    for (int j = 0; j < 16; j++)
        box(48 + j * 24, h - 69, 19, 25, 3, k & (1 << (15 - j)) ? 0xF5F9FF : 0x2B3B52);
    label([NSString stringWithFormat:@"TICK    %05d", k], w - 217, h - 74, 23, NSFontWeightSemibold, 0xA7B8CC);
}
@end

@interface SpacesTest : NSObject <NSApplicationDelegate>
@property BOOL destinationApp;
@property(strong) NSScreen *center;
@property(strong) NSMutableArray<NSWindow *> *windows;
@property int phase;
@property double start, changed;
@property int lastTick;
@property FILE *log;
@end
@implementation SpacesTest
- (void)finish:(NSString *)result
{
    if (self.phase == 99)
        return;
    self.phase = 99;
    NSLog(@"%@", result);
    if (!self.destinationApp) {
        flag(@"stop", @"stop");
        flag(@"finish", result);
    }
    if (self.log) {
        fclose(self.log);
        self.log = NULL;
    }
    for (NSWindow *w in self.windows)
        [w orderOut:nil];
    [NSApp terminate:nil];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    connection = CGSMainConnectionID();
    NSArray *screens = [NSScreen.screens sortedArrayUsingComparator:^NSComparisonResult(NSScreen *a, NSScreen *b) {
        return [@(NSMidX(a.frame)) compare:@(NSMidX(b.frame))];
    }];
    if (screens.count != 3)
        exit(2);
    self.center = screens[1];
    centerID = displayID(self.center);
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(centerID);
    centerKey = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
    CFRelease(uuid);
    if (![readFlag(@"display") isEqual:centerKey] ||
        !CGSizeEqualToSize(self.center.frame.size, CGSizeMake(2560, 1440)))
        exit(2);
    NSArray *desks = ordinary(centerSpaces());
    if (desks.count < 5)
        exit(2);
    if (self.destinationApp) {
        flag(@"desks", [desks componentsJoinedByString:@","]);
    }
    NSArray *initial = [readFlag(@"desks") componentsSeparatedByString:@","];
    source = @([initial[2] longLongValue]);
    destination = @([initial[4] longLongValue]);
    if (![desks containsObject:source] || ![desks containsObject:destination] || [source isEqual:destination])
        exit(2);
    NSLog(@"Display %u • center %@ • initial ordinary desktops %@ • 3 = %@, 5 = %@", centerID,
          self.center.localizedName, readFlag(@"desks"), source, destination);
    self.windows = [NSMutableArray array];
    self.start = now();
    for (int i = 0; i < (self.destinationApp ? 1 : 3); i++) {
        CGRect r = self.destinationApp ? CGRectMake(645, 450, 630, 180) : positions[i];
        NSRect frame = NSMakeRect(NSMinX(self.center.frame) + r.origin.x * 4 / 3,
                                  NSMaxY(self.center.frame) - CGRectGetMaxY(r) * 4 / 3, r.size.width * 4 / 3,
                                  r.size.height * 4 / 3);
        NSWindow *w = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        w.releasedWhenClosed = NO;
        w.hasShadow = NO;
        w.collectionBehavior = NSWindowCollectionBehaviorManaged;
        [w setFrame:frame display:NO];
        if (self.destinationApp) {
            w.title = @"OBS test • other desktop";
            w.backgroundColor = rgb(0x13233B);
            NSTextField *title = [NSTextField labelWithString:@"Desktop 5   /   OBS is recording Desktop 3"];
            title.font = [NSFont systemFontOfSize:31 weight:NSFontWeightMedium];
            title.textColor = rgb(0xFFAE62);
            [title sizeToFit];
            [title setFrameOrigin:NSMakePoint((frame.size.width - title.frame.size.width) / 2, 104)];
            [w.contentView addSubview:title];
        } else {
            w.title = [NSString stringWithFormat:@"Test window %c", 'A' + i];
            Chart *view = [Chart new];
            view.index = i;
            w.contentView = view;
        }
        [self.windows addObject:w];
        [w orderFrontRegardless];
    }
    NSArray *ids = [self.windows valueForKey:@"windowNumber"];
    NSNumber *target = self.destinationApp ? destination : source;
    CGSMoveWindowsToManagedSpace(connection, (__bridge CFArrayRef)ids, target.unsignedLongLongValue);
    NSLog(@"Requested placement of test windows %@ on %@", [ids componentsJoinedByString:@","], target);
    if (!self.destinationApp) {
        self.log = fopen("activity.csv", "w");
        if (!self.log)
            exit(2);
        fprintf(self.log, "tick,uptime,current,active_mask,pinned_mask,center_mask,desktop3,desktop5\n");
    }
    [NSTimer scheduledTimerWithTimeInterval:0.05 target:self selector:@selector(step:) userInfo:nil repeats:YES];
}
- (BOOL)checkLayout
{
    CGRect screen = CGDisplayBounds(centerID);
    NSArray *rows = CFBridgingRelease(
        CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, 0));
    NSArray *ids = [self.windows valueForKey:@"windowNumber"];
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    pid_t obsPID = readFlag(@"obs-test.pid").intValue;
    for (NSDictionary *row in rows) {
        if ([row[(id)kCGWindowLayer] intValue] != 0 || [row[(id)kCGWindowAlpha] doubleValue] <= 0)
            continue;
        CGRect r;
        if (!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)row[(id)kCGWindowBounds], &r) ||
            !CGRectIntersectsRect(r, screen))
            continue;
        NSNumber *number = row[(id)kCGWindowNumber];
        if ([row[(id)kCGWindowOwnerPID] intValue] == obsPID)
            continue;
        NSUInteger index = [ids indexOfObject:number];
        if (index == NSNotFound || [row[(id)kCGWindowOwnerPID] intValue] != getpid())
            return NO;
        r.origin.x -= screen.origin.x;
        r.origin.y -= screen.origin.y;
        if (!CGRectEqualToRect(CGRectApplyAffineTransform(r, CGAffineTransformMakeScale(.75, .75)),
                               positions[index]))
            return NO;
        frames[number.stringValue] = @[ @(r.origin.x), @(r.origin.y), @(r.size.width), @(r.size.height) ];
    }
    if (frames.count != 3)
        return NO;
    NSDictionary *metadata = @{
        @"original_desktops" : [readFlag(@"desks") componentsSeparatedByString:@","],
        @"source" : source,
        @"destination" : destination,
        @"display" : @(centerID),
        @"size" : @[ @2560, @1440 ],
        @"ids" : ids,
        @"bounds" : frames
    };
    [[NSJSONSerialization dataWithJSONObject:metadata options:NSJSONWritingPrettyPrinted
                                       error:nil] writeToFile:@"layout.json" atomically:YES];
    return YES;
}
- (void)step:(NSTimer *)timer
{
    double t = now(), elapsed = t - self.start;
    NSDictionary *mon = centerSpaces();
    NSNumber *current = mon[@"Current Space"][@"ManagedSpaceID"];
    NSArray *desks = ordinary(mon);
    NSWindow *first = self.windows.firstObject;
    if (self.destinationApp) {
        if (readFlag(@"finish") || elapsed > 75) {
            [self finish:@"Closed destination"];
            return;
        }
        BOOL placed = [places(first) isEqual:@[ destination ]] && displayID(first.screen) == centerID;
        if (self.phase == 0 && elapsed > .5 && placed) {
            flag(@"desktop.pid", @(getpid()).stringValue);
            self.phase = 1;
        } else if (self.phase == 1 && readFlag(@"begin")) {
            activateCompanion(readFlag(@"begin").intValue);
            self.phase = 2;
        } else if (self.phase == 2 && readFlag(@"switch") && first.onActiveSpace && placed &&
                   [current isEqual:destination]) {
            NSLog(@"Regular Desktop 5 active on center monitor, ID %@", current);
            flag(@"desktop.active", current.stringValue);
            self.phase = 3;
        } else if (self.phase == 3 && readFlag(@"return")) {
            activateCompanion(readFlag(@"begin").intValue);
            self.phase = 4;
        }
        return;
    }
    int tick = (int)floor(elapsed * 20);
    if (tick <= self.lastTick)
        return;
    self.lastTick = tick;
    int active = 0, pinned = 0, center = 0;
    for (int i = 0; i < 3; i++) {
        NSWindow *w = self.windows[i];
        BOOL visible = w.onActiveSpace;
        if (visible)
            active |= 1 << i;
        if ([places(w) isEqual:@[ source ]])
            pinned |= 1 << i;
        if (displayID(w.screen) == centerID)
            center |= 1 << i;
        Chart *v = (Chart *)w.contentView;
        v.active = visible;
        v.tick = tick + offsets[i];
        [v display];
    }
    fprintf(self.log, "%d,%.4f,%lld,%d,%d,%d,%lld,%lld\n", tick, t, current.longLongValue, active, pinned, center,
            (long long)([desks indexOfObject:source] + 1), (long long)([desks indexOfObject:destination] + 1));
    fflush(self.log);
    NSString *obs = readFlag(@"state");
    if ([obs isEqual:@"failed"] || elapsed > 55) {
        [self finish:@"OBS failed or timeout"];
        return;
    }
    BOOL here = active == 7 && center == 7 && pinned == 7 && [current isEqual:source];
    BOOL away = active == 0 && center == 7 && pinned == 7 && [current isEqual:destination];
    if (self.phase == 0 && elapsed > .5 && pinned == 7) {
        flag(@"begin", @(getpid()).stringValue);
        self.phase = 1;
    } else if (self.phase == 1 && here && elapsed > 2 && [obs isEqual:@"ready"] && [self checkLayout]) {
        NSLog(@"Clean Desktop 3 verified at %@", current);
        flag(@"pin", [[self.windows valueForKey:@"windowNumber"] componentsJoinedByString:@","]);
        self.phase = 2;
    } else if (self.phase <= 1 && elapsed > 7) {
        NSLog(@"Placement failure. Current %@, active %d, pinned %d, center %d", current, active, pinned, center);
        [self finish:@"Could not confirm three test windows alone on Desktop 3"];
    } else if (self.phase == 2 && [obs isEqual:@"recording"] && here) {
        self.changed = t;
        self.phase = 3;
    } else if (self.phase == 3 && t - self.changed > 3.5 && here) {
        flag(@"switch", @"yes");
        activateCompanion(readFlag(@"desktop.pid").intValue);
        self.changed = t;
        self.phase = 4;
    } else if (self.phase == 4 && away && [readFlag(@"desktop.active") isEqual:destination.stringValue]) {
        NSLog(@"All three off screen. Center monitor on Desktop 5, ID %@", current);
        self.changed = t;
        self.phase = 5;
    } else if (self.phase == 5) {
        if (!away) {
            [self finish:@"Unexpected desktop or window movement during test"];
            return;
        }
        if (t - self.changed >= 11) {
            flag(@"return", @"yes");
            self.changed = t;
            self.phase = 6;
        }
    } else if (self.phase == 6 && here) {
        NSLog(@"Returned to Desktop 3, ID %@", current);
        self.changed = t;
        self.phase = 7;
    } else if ((self.phase == 4 || self.phase == 6) && t - self.changed > 6) {
        NSLog(@"Current %@, active %d, pinned %d, center %d", current, active, pinned, center);
        [self finish:@"Space switch not confirmed"];
    } else if (self.phase == 7 && t - self.changed > 3) {
        flag(@"stop", @"stop");
        self.phase = 8;
    } else if (self.phase == 8 && [obs isEqual:@"done"])
        [self finish:@"Finished"];
}
@end
int main(int argc, char **argv)
{
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        SpacesTest *delegate = [SpacesTest new];
        delegate.destinationApp = argc == 2 && !strcmp(argv[1], "--destination");
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
}
