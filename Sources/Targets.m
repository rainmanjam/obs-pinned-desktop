#import "Pin.h"
#import <dlfcn.h>
#import <unistd.h>

@implementation PDTarget
@end

CGDirectDisplayID PDResolveDisplay(NSString *key)
{
    CGDirectDisplayID display = CGMainDisplayID();
    if (key.length) {
        CFUUIDRef uuid = CFUUIDCreateFromString(NULL, (__bridge CFStringRef)key);
        display = uuid ? CGDisplayGetDisplayIDFromUUID(uuid) : kCGNullDirectDisplay;
        if (uuid)
            CFRelease(uuid);
        if (display && ![key isEqual:PDDisplayKey(display)])
            return kCGNullDirectDisplay;
    }
    return display && CGDisplayIsActive(display) ? display : kCGNullDirectDisplay;
}

// Optional, read-only Mission Control metadata. SCWindow has no full-screen flag.
// Keep capture entirely in ScreenCaptureKit and fall back to a size-based label
// if this OS does not expose the metadata. Never move or activate any Space.
typedef CFArrayRef (*WindowSpaces)(int, int, CFArrayRef);
static NSSet *FullScreenSpaces(NSString *key, int *connection, WindowSpaces *lookup)
{
    int (*mainConnection)(void) = dlsym(RTLD_DEFAULT, "CGSMainConnectionID");
    CFArrayRef (*displaySpaces)(int) = dlsym(RTLD_DEFAULT, "CGSCopyManagedDisplaySpaces");
    *lookup = dlsym(RTLD_DEFAULT, "CGSCopySpacesForWindows");
    if (!mainConnection || !displaySpaces || !*lookup)
        return nil;
    *connection = mainConnection();
    NSArray *monitors = CFBridgingRelease(displaySpaces(*connection));
    for (NSDictionary *monitor in monitors) {
        if (![monitor[@"Display Identifier"] isEqual:key])
            continue;
        NSArray *spaces = monitor[@"Spaces"];
        if (![spaces isKindOfClass:NSArray.class] || !spaces.count)
            return nil;
        NSMutableSet *ids = [NSMutableSet set];
        for (NSDictionary *space in spaces) {
            NSNumber *type = space[@"type"], *sid = space[@"ManagedSpaceID"];
            if (![type isKindOfClass:NSNumber.class] || ![sid isKindOfClass:NSNumber.class])
                return nil;
            if (type.intValue == 4)
                [ids addObject:sid];
        }
        return ids;
    }
    return nil;
}

NSArray<PDTarget *> *PDFullScreenTargets(NSArray<SCWindow *> *windows, CGDirectDisplayID display)
{
    NSString *key = PDDisplayKey(display);
    CGRect bounds = CGDisplayBounds(display);
    if (!key || CGRectIsEmpty(bounds))
        return @[];
    int connection = 0;
    WindowSpaces lookup = NULL;
    NSSet *spaces = FullScreenSpaces(key, &connection, &lookup);
    NSMutableArray *results = [NSMutableArray array];
    for (SCWindow *window in windows) {
        SCRunningApplication *app = window.owningApplication;
        if (window.windowLayer != 0 || !window.windowID || app.processID <= 0 || app.processID == getpid() ||
            [app.bundleIdentifier isEqual:@"com.obsproject.obs-studio"])
            continue;
        CGRect clip = CGRectIntersection(bounds, window.frame);
        if (CGRectIsEmpty(clip) || clip.size.width < .95 * bounds.size.width ||
            clip.size.height < .95 * bounds.size.height)
            continue;
        NSNumber *space = nil;
        if (spaces) {
            NSArray *locations =
                CFBridgingRelease(lookup(connection, 7, (__bridge CFArrayRef) @[ @(window.windowID) ]));
            if (locations) {
                // Skip maximized, minimized and all-desktop windows if we know their membership.
                if (locations.count != 1 || ![spaces containsObject:locations.firstObject])
                    continue;
                space = locations.firstObject;
            }
        }
        PDLayer *layer = [PDLayer new];
        layer.windowID = window.windowID;
        layer.pid = app.processID;
        layer.appName = app.applicationName.length ? app.applicationName : (app.bundleIdentifier ?: @"Window");
        layer.bounds = window.frame;
        PDTarget *target = [PDTarget new];
        target.layer = layer;
        target.action =
            [NSString stringWithFormat:@"choose_%@_%@_%d_%u", key, space ?: @0, layer.pid, layer.windowID];
        target.label = [NSString stringWithFormat:@"Pin %@  ·  %@  ·  #%u", layer.appName,
                                                  space ? @"Full screen" : @"Display-sized", layer.windowID];
        [results addObject:target];
    }
    return [results sortedArrayUsingComparator:^NSComparisonResult(PDTarget *a, PDTarget *b) {
        return [a.label localizedStandardCompare:b.label];
    }];
}
