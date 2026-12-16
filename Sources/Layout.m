#import "Pin.h"

@implementation PDLayer
@end

NSString *PDDisplayKey(CGDirectDisplayID display)
{
    CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
    if (!uuid)
        return nil;
    NSString *key = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));
    CFRelease(uuid);
    return key;
}

NSArray<PDLayer *> *PDLayout(NSArray<NSDictionary *> *rows, CGRect display, pid_t excludePID, BOOL panels)
{
    NSMutableArray *layers = [NSMutableArray array];
    // CGWindowList returns frontmost first. Do not sort by window ID or app.
    for (NSDictionary *row in rows.reverseObjectEnumerator) {
        NSNumber *level = row[(id)kCGWindowLayer];
        if (!level || (level.intValue != 0 && !(panels && level.intValue == kCGFloatingWindowLevel)))
            continue;
        pid_t pid = [row[(id)kCGWindowOwnerPID] intValue];
        CGWindowID wid = [row[(id)kCGWindowNumber] unsignedIntValue];
        if (!wid || pid <= 0 || pid == excludePID || [row[(id)kCGWindowAlpha] doubleValue] <= 0)
            continue;
        CGRect bounds;
        NSDictionary *rect = row[(id)kCGWindowBounds];
        if (!rect || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)rect, &bounds))
            continue;
        if (CGRectIsEmpty(bounds) || !CGRectIntersectsRect(bounds, display))
            continue;
        PDLayer *layer = [PDLayer new];
        layer.bounds = bounds;
        layer.windowID = wid;
        layer.pid = pid;
        layer.appName = row[(id)kCGWindowOwnerName] ?: @"Window";
        [layers addObject:layer];
    }
    return layers;
}

NSArray<PDLayer *> *PDFullSizeWindow(NSArray<PDLayer *> *layers, CGRect display)
{
    // Window geometry is public. It cannot prove that a Space is in full-screen mode.
    for (PDLayer *layer in layers.reverseObjectEnumerator) {
        CGRect visible = CGRectIntersection(layer.bounds, display);
        if (!CGRectIsEmpty(visible) && visible.size.width >= display.size.width * 0.95 &&
            visible.size.height >= display.size.height * 0.95)
            return @[ layer ];
    }
    return @[];
}

CIImage *PDCompose(NSArray<PDLayer *> *layers, CGRect display, CGSize canvas)
{
    CGRect output = (CGRect){CGPointZero, canvas};
    CIImage *frame = [[CIImage imageWithColor:CIColor.blackColor] imageByCroppingToRect:output];
    CGFloat scale = MIN(canvas.width / display.size.width, canvas.height / display.size.height);
    CGFloat dx = (canvas.width - display.size.width * scale) / 2;
    CGFloat dy = (canvas.height - display.size.height * scale) / 2;
    CGRect viewport = CGRectInset(output, dx, dy);
    for (PDLayer *layer in layers) {
        CIImage *image = layer.image;
        if (!image || CGRectIsEmpty(image.extent))
            continue;
        CGRect box = layer.bounds;
        // Quartz starts at the top left. Core Image starts at the bottom left.
        CGFloat x = dx + (CGRectGetMinX(box) - CGRectGetMinX(display)) * scale;
        CGFloat y = dy + (CGRectGetMaxY(display) - CGRectGetMaxY(box)) * scale;
        CGFloat sx = box.size.width * scale / image.extent.size.width;
        CGFloat sy = box.size.height * scale / image.extent.size.height;
        CGAffineTransform transform =
            CGAffineTransformMake(sx, 0, 0, sy, x - image.extent.origin.x * sx, y - image.extent.origin.y * sy);
        CIImage *placed = [image imageByApplyingTransform:transform];
        CGRect visible = CGRectIntersection(placed.extent, viewport);
        if (!CGRectIsEmpty(visible)) {
            frame = [[placed imageByCroppingToRect:visible] imageByCompositingOverImage:frame];
        }
    }
    return frame;
}
