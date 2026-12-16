#import <CoreImage/CoreImage.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

// A single snapshot uses Quartz coordinates in display points, front to back.
// The compositor consumes the selected layers back to front.
@interface PDLayer : NSObject
@property CGWindowID windowID;
@property pid_t pid;
@property CGRect bounds;
@property(copy) NSString *appName;
@property(strong) CIImage *image;
@end

NSArray<PDLayer *> *PDLayout(NSArray<NSDictionary *> *rows, CGRect display, pid_t excludePID, BOOL panels);
NSArray<PDLayer *> *PDFullSizeWindow(NSArray<PDLayer *> *layers, CGRect display);
CIImage *PDCompose(NSArray<PDLayer *> *layers, CGRect display, CGSize canvas);
NSString *PDDisplayKey(CGDirectDisplayID display);
CGDirectDisplayID PDResolveDisplay(NSString *key);

// These choices exist only while the source is open, never in a saved scene.
@interface PDTarget : NSObject
@property(copy) NSString *action;
@property(copy) NSString *label;
@property(strong) PDLayer *layer;
@end
NSArray<PDTarget *> *PDFullScreenTargets(NSArray<SCWindow *> *windows, CGDirectDisplayID display);

// The output pixel buffer is borrowed until the callback returns. NULL blanks the source.
typedef void (^PDOutput)(CVPixelBufferRef buffer);
@interface PDPin : NSObject
@property(atomic, copy, readonly) NSString *report;
@property(atomic, copy, readonly) NSString *browserStatus;
@property(atomic, copy, readonly) NSArray<PDTarget *> *targets;
- (instancetype)initWithCanvas:(CGSize)canvas output:(PDOutput)output refresh:(dispatch_block_t)refresh;
- (void)armDisplay:(NSString *)key
             delay:(NSInteger)delay
               fps:(NSInteger)fps
            panels:(BOOL)panels
          fullSize:(BOOL)fullSize;
- (void)browseDisplay:(NSString *)key selecting:(NSString *)action fps:(NSInteger)fps;
- (void)checkFrames;
- (void)clear;
@end
