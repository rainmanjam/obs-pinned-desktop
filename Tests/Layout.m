#import "Pin.h"
#include <assert.h>

static NSDictionary *row(int wid, int pid, int layer, CGRect rect)
{
    return @{
        (id)kCGWindowNumber : @(wid),
        (id)kCGWindowOwnerPID : @(pid),
        (id)kCGWindowAlpha : @1,
        (id)kCGWindowLayer : @(layer),
        (id)kCGWindowBounds : CFBridgingRelease(CGRectCreateDictionaryRepresentation(rect))
    };
}

static CIImage *solid(CIColor *color, int w, int h)
{
    return [[CIImage imageWithColor:color] imageByCroppingToRect:CGRectMake(0, 0, w, h)];
}

static void check(CIContext *context, CIImage *image, int x, int y, int r, int g, int b)
{
    uint8_t pixel[4] = {};
    [context render:image
           toBitmap:pixel
           rowBytes:4
             bounds:CGRectMake(x, y, 1, 1)
             format:kCIFormatRGBA8
         colorSpace:NULL];
    if (pixel[0] != r || pixel[1] != g || pixel[2] != b || pixel[3] != 255) {
        fprintf(stderr, "At (%d,%d) expected %d,%d,%d got %d,%d,%d,%d\n", x, y, r, g, b, pixel[0], pixel[1],
                pixel[2], pixel[3]);
        abort();
    }
}

int main(void)
{
    @autoreleasepool {
        CGRect display = CGRectMake(-100, -20, 100, 80);
        NSArray *rows = @[
            row(1, 17, 0, CGRectMake(-75, -10, 50, 20)),  // front, top
            row(2, 18, 0, CGRectMake(-125, -20, 75, 60)), // back, crosses left edge
            row(3, 99, 0, display),                       // OBS
            row(4, 20, 0, CGRectMake(0, 0, 100, 100)),    // other display
            row(5, 21, kCGFloatingWindowLevel, display), row(6, 22, kCGMainMenuWindowLevel, display),
            row(7, 23, 0, CGRectZero)
        ];
        NSArray<PDLayer *> *layers = PDLayout(rows, display, 99, NO);
        assert(layers.count == 2 && layers[0].windowID == 2 && layers[1].windowID == 1);
        assert(PDLayout(rows, display, 99, YES).count == 3);
        assert(!PDFullSizeWindow(layers, display).count);
        NSArray *full =
            PDLayout(@[ row(8, 17, 0, CGRectMake(-100, -19, 100, 78)), row(9, 18, 0, display) ], display, 99, NO);
        assert(PDFullSizeWindow(full, display).firstObject.windowID == 8);
        assert(!PDLayout(@[], display, 99, YES).count);
        layers[0].image = solid(CIColor.redColor, 150, 120);
        layers[1].image = solid(CIColor.greenColor, 50, 20);
        CIContext *context = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer : @YES}];
        if (!context) {
            fprintf(stderr, "No Core Image renderer. Run this test from a logged-in macOS graphics session.\n");
            return 1;
        }
        // 2x with horizontal pillarboxing. Check z order, origin inversion and clipping.
        CGSize canvas = CGSizeMake(240, 160);
        CIImage *frame = PDCompose(layers, display, canvas);
        assert(CGRectEqualToRect(frame.extent, CGRectMake(0, 0, 240, 160)));
        check(context, frame, 10, 100, 0, 0, 0);
        check(context, frame, 22, 150, 255, 0, 0);
        check(context, frame, 90, 120, 0, 255, 0);
        check(context, frame, 150, 120, 0, 255, 0);
        check(context, frame, 90, 60, 255, 0, 0);
        check(context, frame, 90, 10, 0, 0, 0);
        // A fresh image with different pixel dimensions must stay in its frozen box.
        layers[1].image = solid(CIColor.blueColor, 200, 80);
        frame = PDCompose(layers, display, canvas);
        check(context, frame, 90, 120, 0, 0, 255);
        check(context, frame, 90, 60, 255, 0, 0);
        check(context, frame, 175, 120, 0, 0, 0);
        layers[1].image = nil;
        frame = PDCompose(layers, display, canvas);
        check(context, frame, 90, 120, 255, 0, 0);
        check(context, frame, 150, 120, 0, 0, 0);
        puts("PASS: selection, stacking, overlapping displays, Retina scaling, clipping, frame replacement and "
             "removal");
    }
}
