#import "Pin.h"
#import <unistd.h>

// Stream callbacks, the snapshot and the compositor all share one serial queue.
// Keep one image per window so a quiet background window remains in the picture.
@interface PDTrack : NSObject
@property(strong) PDLayer *layer;
@property NSUInteger frames;
@property CFTimeInterval lastFrame;
@property(copy) NSString *state;
@end
@implementation PDTrack
@end

@interface PDPin () <SCStreamOutput, SCStreamDelegate>
@property(atomic, copy, readwrite) NSString *report;
@property(atomic, copy, readwrite) NSString *browserStatus;
@property(atomic, copy, readwrite) NSArray<PDTarget *> *targets;
@end

@implementation PDPin {
    dispatch_queue_t _queue;
    dispatch_source_t _clock;
    NSUInteger _generation, _scan;
    CGSize _canvas;
    CGRect _display;
    NSArray<PDLayer *> *_layers;
    NSMapTable<SCStream *, PDTrack *> *_tracks;
    CIContext *_context;
    CVPixelBufferRef _buffer;
    CGColorSpaceRef _rgb;
    BOOL _dirty;
    BOOL _fullSize;
    PDOutput _output;
    dispatch_block_t _refresh;
}

- (instancetype)initWithCanvas:(CGSize)canvas output:(PDOutput)output refresh:(dispatch_block_t)refresh
{
    if ((self = [super init])) {
        _queue = dispatch_queue_create("local.obs-screens.capture", DISPATCH_QUEUE_SERIAL);
        _canvas = canvas;
        _output = [output copy];
        _refresh = [refresh copy];
        _report = @"No windows pinned. Choose a display and start the countdown.";
        _rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    }
    return self;
}

- (void)dealloc
{
    if (_buffer)
        CVPixelBufferRelease(_buffer);
    if (_rgb)
        CGColorSpaceRelease(_rgb);
}

- (void)announce:(NSString *)message
{
    self.report = message;
    _refresh();
}

- (void)reset
{
    _generation++;
    if (_clock)
        dispatch_source_cancel(_clock);
    _clock = nil;
    for (SCStream *stream in _tracks) {
        [stream removeStreamOutput:self type:SCStreamOutputTypeScreen error:NULL];
        [stream stopCaptureWithCompletionHandler:nil];
    }
    _tracks = nil;
    _layers = nil;
    _dirty = NO;
    _output(NULL);
    if (_buffer) {
        CVPixelBufferRelease(_buffer);
        _buffer = NULL;
    }
    _context = nil;
}

- (void)clear
{
    dispatch_async(_queue, ^{
        [self reset];
        [self announce:@"Cleared. No windows are being captured."];
    });
}

- (void)armDisplay:(NSString *)key
             delay:(NSInteger)delay
               fps:(NSInteger)fps
            panels:(BOOL)panels
          fullSize:(BOOL)fullSize
{
    dispatch_async(_queue, ^{
        [self reset];
        self->_fullSize = fullSize;
        CGDirectDisplayID display = PDResolveDisplay(key);
        if (!display || !CGDisplayIsActive(display)) {
            [self announce:@"The selected display is unavailable. Select a connected display and pin again."];
            return;
        }
        [self countdown:MAX(0, MIN(delay, 30))
                display:display
                    fps:MAX(1, MIN(fps, 60))
                 panels:panels
             generation:self->_generation];
    });
}

// Refreshing the list leaves an existing recording alone. Clicking a target
// replaces the pin only after rechecking the display, the Space and the window.
- (void)browseDisplay:(NSString *)key selecting:(NSString *)action fps:(NSInteger)fps
{
    dispatch_async(_queue, ^{
        NSUInteger request = ++self->_scan;
        NSUInteger generation = self->_generation;
        CGDirectDisplayID display = PDResolveDisplay(key);
        if (!display || !CGPreflightScreenCaptureAccess()) {
            self.targets = @[];
            self.browserStatus =
                display ? @"Allow screen recording for OBS, then restart it." : @"Choose a connected display.";
            self->_refresh();
            return;
        }
        self.browserStatus = action ? @"Checking the selected window…" : @"Looking for full-screen windows…";
        self->_refresh();
        [SCShareableContent
            getShareableContentExcludingDesktopWindows:YES
                                   onScreenWindowsOnly:NO
                                     completionHandler:^(SCShareableContent *content, NSError *error) {
                                         dispatch_async(self->_queue, ^{
                                             if (request != self->_scan)
                                                 return;
                                             if (!content || error || display != PDResolveDisplay(key)) {
                                                 self.targets = @[];
                                                 self.browserStatus =
                                                     error.localizedDescription
                                                         ?: @"Display unavailable. Refresh the list.";
                                                 self->_refresh();
                                                 return;
                                             }
                                             NSArray<PDTarget *> *targets =
                                                 PDFullScreenTargets(content.windows, display);
                                             self.targets = targets;
                                             self.browserStatus = [NSString
                                                 stringWithFormat:
                                                     @"Display %u  ·  %@", display,
                                                     targets.count
                                                         ? @"Choose a window to pin immediately. OBS is excluded."
                                                         : @"No shareable full-screen apps found."];
                                             if (action && generation == self->_generation) {
                                                 for (PDTarget *target in targets) {
                                                     if (![target.action isEqual:action])
                                                         continue;
                                                     [self reset];
                                                     self->_display = CGDisplayBounds(display);
                                                     self->_layers = @[ target.layer ];
                                                     [self startWindows:content.windows fps:MAX(1, MIN(fps, 60))];
                                                     return;
                                                 }
                                                 self.browserStatus =
                                                     @"The selected window or display changed. The previous pin "
                                                     @"is unchanged. Refresh the list.";
                                             }
                                             self->_refresh();
                                         });
                                     }];
    });
}

- (void)countdown:(NSInteger)seconds
          display:(CGDirectDisplayID)display
              fps:(NSInteger)fps
           panels:(BOOL)panels
       generation:(NSUInteger)generation
{
    if (generation != _generation)
        return;
    if (seconds) {
        [self announce:[NSString stringWithFormat:@"Switch to the target desktop now. Pinning in %ld s…",
                                                  (long)seconds]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), _queue, ^{
            [self countdown:seconds - 1 display:display fps:fps panels:panels generation:generation];
        });
        return;
    }
    if (!CGDisplayIsActive(display) || CGRectIsEmpty(CGDisplayBounds(display))) {
        [self announce:@"Display disconnected. Pin canceled."];
        return;
    }
    if (!CGPreflightScreenCaptureAccess()) {
        [self announce:@"Allow OBS in System Settings → Privacy & Security → Screen & System Audio Recording, "
                       @"then reopen OBS."];
        return;
    }
    _display = CGDisplayBounds(display);
    // Freeze the identities and geometry NOW. A switch during the asynchronous
    // ScreenCaptureKit query must never swap in windows from the new Space.
    NSArray *rows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    _layers = PDLayout(rows, _display, getpid(), panels && !_fullSize);
    if (_fullSize)
        _layers = PDFullSizeWindow(_layers, _display);
    if (!_layers.count) {
        [self announce:
                  _fullSize
                      ? @"No display-sized window found. Enter full screen on the selected display and pin again."
                      : @"No eligible windows found on the selected display. Check your desktop and pin again."];
        return;
    }
    [self announce:@"Layout saved. Starting window streams…"];
    [SCShareableContent
        getShareableContentExcludingDesktopWindows:YES
                               onScreenWindowsOnly:NO
                                 completionHandler:^(SCShareableContent *content, NSError *error) {
                                     dispatch_async(self->_queue, ^{
                                         if (generation != self->_generation)
                                             return;
                                         if (error || !content) {
                                             [self
                                                 announce:[NSString
                                                              stringWithFormat:@"Window list unavailable. %@",
                                                                               error.localizedDescription
                                                                                   ?: @"Check OBS permissions."]];
                                             return;
                                         }
                                         [self startWindows:content.windows fps:fps];
                                     });
                                 }];
}

#if defined(PD_LIVE_TEST)
// The test binary only supplies windows belonging to its own process.
- (void)testLayers:(NSArray<PDLayer *> *)layers display:(CGRect)display windows:(NSArray<SCWindow *> *)windows
{
    dispatch_async(_queue, ^{
        self->_layers = layers;
        self->_display = display;
        [self startWindows:windows fps:30];
    });
}
#endif

- (void)startWindows:(NSArray<SCWindow *> *)windows fps:(NSInteger)fps
{
    NSDictionary *options =
        @{(id)kCVPixelBufferIOSurfacePropertiesKey : @{}, (id)kCVPixelBufferMetalCompatibilityKey : @YES};
    CVReturn result = CVPixelBufferCreate(NULL, _canvas.width, _canvas.height, kCVPixelFormatType_32BGRA,
                                          (__bridge CFDictionaryRef)options, &_buffer);
    if (result != kCVReturnSuccess) {
        [self announce:@"Unable to allocate the OBS canvas. Try reducing the base resolution."];
        return;
    }
    _context = [CIContext contextWithOptions:@{kCIContextCacheIntermediates : @NO}];
    if (!_context) {
        [self reset];
        [self announce:@"Core Image could not initialize. Check macOS graphics access."];
        return;
    }
    _tracks = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    for (SCWindow *window in windows)
        byID[@(window.windowID)] = window;
    CGFloat scale = MIN(_canvas.width / _display.size.width, _canvas.height / _display.size.height);
    for (PDLayer *layer in _layers) {
        SCWindow *window = byID[@(layer.windowID)];
        if (!window || window.owningApplication.processID != layer.pid)
            continue;
        SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:window];
        SCStreamConfiguration *config = [SCStreamConfiguration new];
        CGFloat w = layer.bounds.size.width, h = layer.bounds.size.height;
        CGFloat raster = MIN(scale, MIN(MAX(1, filter.pointPixelScale), 8192.0 / MAX(w, h)));
        config.width = MAX(2, lround(w * raster));
        config.height = MAX(2, lround(h * raster));
        config.minimumFrameInterval = CMTimeMake(1, (int32_t)fps);
        config.pixelFormat = kCVPixelFormatType_32BGRA;
        config.colorSpaceName = kCGColorSpaceSRGB;
        config.backgroundColor = CGColorGetConstantColor(kCGColorClear);
        config.scalesToFit = YES;
        config.preservesAspectRatio = YES;
        config.ignoreShadowsSingleWindow = YES;
        config.ignoreGlobalClipSingleWindow = YES;
        config.includeChildWindows = NO;
        config.queueDepth = 4;
        config.showsCursor = NO;
        config.capturesAudio = NO;
        config.captureMicrophone = NO;

        SCStream *stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:self];
        if (!stream)
            continue;
        PDTrack *track = [PDTrack new];
        track.layer = layer;
        track.state = @"Waiting for first frame";
        [_tracks setObject:track forKey:stream];
        NSError *error = nil;
        if (![stream addStreamOutput:self type:SCStreamOutputTypeScreen sampleHandlerQueue:_queue error:&error]) {
            track.state = error.localizedDescription ?: @"Cannot attach window stream";
            continue;
        }
        [stream startCaptureWithCompletionHandler:^(NSError *error) {
            dispatch_async(self->_queue, ^{
                if (![self->_tracks objectForKey:stream]) {
                    // The user cleared or re-pinned while this start was in flight.
                    if (!error)
                        [stream stopCaptureWithCompletionHandler:nil];
                } else if (error) {
                    [self failed:stream error:error];
                }
            });
        }];
    }
    if (!_tracks.count) {
        [self reset];
        [self announce:@"No matching shareable windows. Pin again after the desktop transition finishes."];
        return;
    }
    _dirty = YES;
    _clock = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_clock, DISPATCH_TIME_NOW, NSEC_PER_SEC / fps, NSEC_PER_MSEC);
    __weak PDPin *weakSelf = self;
    dispatch_source_set_event_handler(_clock, ^{
        @autoreleasepool {
            [weakSelf render];
        }
    });
    dispatch_resume(_clock);
    [self summarize];
    NSUInteger generation = _generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), _queue, ^{
        if (generation == self->_generation)
            [self summarize];
    });
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sample ofType:(SCStreamOutputType)type
{
    PDTrack *track = [_tracks objectForKey:stream];
    if (!track || type != SCStreamOutputTypeScreen || !CMSampleBufferIsValid(sample))
        return;
    CFArrayRef entries = CMSampleBufferGetSampleAttachmentsArray(sample, false);
    if (!entries || CFArrayGetCount(entries) == 0)
        return;
    NSDictionary *attachments = (__bridge NSDictionary *)CFArrayGetValueAtIndex(entries, 0);
    NSNumber *status = attachments[SCStreamFrameInfoStatus];
    if (!status)
        return;
    switch ((SCFrameStatus)status.integerValue) {
    case SCFrameStatusComplete:
    case SCFrameStatusStarted:
        break;
    case SCFrameStatusIdle:
        return; // No pixel changes. Retain the previous frame.
    case SCFrameStatusSuspended:
        track.state = @"Suspended";
        return;
    default:
        track.state = @"Blank or stopped";
        track.layer.image = nil;
        _dirty = YES;
        return;
    }
    CVImageBufferRef pixels = CMSampleBufferGetImageBuffer(sample);
    if (!pixels)
        return;
    track.layer.image = [CIImage imageWithCVPixelBuffer:pixels];
    track.frames++;
    track.lastFrame = NSProcessInfo.processInfo.systemUptime;
    track.state = nil;
    _dirty = YES;
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error
{
    dispatch_async(_queue, ^{
        [self failed:stream error:error];
    });
}

- (void)failed:(SCStream *)stream error:(NSError *)error
{
    PDTrack *track = [_tracks objectForKey:stream];
    if (!track)
        return;
    track.state = error.localizedDescription ?: @"Stopped";
    track.layer.image = nil;
    _dirty = YES;
    [self summarize];
}

- (void)render
{
    if (!_dirty)
        return;
    _dirty = NO;
    CIImage *frame = PDCompose(_layers, _display, _canvas);
    [_context render:frame toCVPixelBuffer:_buffer bounds:(CGRect){CGPointZero, _canvas} colorSpace:_rgb];
    _output(_buffer);
}

- (void)checkFrames
{
    dispatch_async(_queue, ^{
        if (self->_tracks.count)
            [self summarize];
    });
}

- (void)summarize
{
    NSUInteger ready = 0;
    NSMutableArray *lines = [NSMutableArray array];
    CFTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    for (PDLayer *layer in _layers.reverseObjectEnumerator) {
        PDTrack *track = nil;
        for (PDTrack *candidate in _tracks.objectEnumerator) {
            if (candidate.layer == layer) {
                track = candidate;
                break;
            }
        }
        if (layer.image)
            ready++;
        NSString *detail = track ? track.state : @"Not shareable";
        if (!detail)
            detail = [NSString stringWithFormat:@"%lu frames · last %.1f s ago", (unsigned long)track.frames,
                                                now - track.lastFrame];
        [lines addObject:[NSString stringWithFormat:@"%@ #%u   %@", layer.appName, layer.windowID, detail]];
    }
    [self
        announce:[NSString stringWithFormat:@"%lu of %lu windows have an image.\n%@", (unsigned long)ready,
                                            (unsigned long)_layers.count, [lines componentsJoinedByString:@"\n"]]];
}
@end
