#import <AppKit/AppKit.h>
#import "Pin.h"
#include <obs-module.h>
#include <util/platform.h>

OBS_DECLARE_MODULE()

MODULE_EXPORT const char *obs_module_description(void)
{
    return "Capture the windows of a macOS desktop in their pinned positions.";
}

@interface PDSource : NSObject
@property(strong) PDPin *pin;
@property obs_weak_source_t *source;
@property obs_hotkey_id pinKey;
@property obs_hotkey_id clearKey;
@end

@implementation PDSource
- (void)dealloc
{
    obs_weak_source_release(_source);
}

- (void)send:(CVPixelBufferRef)buffer
{
    obs_source_t *source = obs_weak_source_get_source(_source);
    if (!source)
        return;
    if (!buffer) {
        obs_source_output_video(source, NULL);
    } else if (CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly) == kCVReturnSuccess) {
        struct obs_source_frame frame = {0};
        frame.format = VIDEO_FORMAT_BGRA;
        frame.full_range = true;
        frame.width = (uint32_t)CVPixelBufferGetWidth(buffer);
        frame.height = (uint32_t)CVPixelBufferGetHeight(buffer);
        frame.data[0] = CVPixelBufferGetBaseAddress(buffer);
        frame.linesize[0] = (uint32_t)CVPixelBufferGetBytesPerRow(buffer);
        frame.timestamp = os_gettime_ns();
        // libobs copies this frame synchronously. The compositor can reuse its buffer.
        obs_source_output_video(source, &frame);
        CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    }
    obs_source_release(source);
}

- (void)refresh
{
    obs_source_t *source = obs_weak_source_get_source(_source);
    if (!source)
        return;
    obs_source_update_properties(source);
    obs_source_release(source);
}

- (void)pinNow:(BOOL)immediate browserAction:(NSString *)action
{
    obs_source_t *source = obs_weak_source_get_source(_source);
    if (!source)
        return;
    obs_data_t *settings = obs_source_get_settings(source);
    NSString *key = @(obs_data_get_string(settings, "display"));
    NSInteger delay = immediate ? 0 : obs_data_get_int(settings, "delay");
    NSInteger fps = obs_data_get_int(settings, "fps");
    BOOL panels = obs_data_get_bool(settings, "panels");
    BOOL fullSize = obs_data_get_bool(settings, "full_size");
    obs_data_release(settings);
    obs_source_release(source);
    if (action)
        [_pin browseDisplay:key selecting:[action isEqual:@"browse"] ? nil : action fps:fps];
    else
        [_pin armDisplay:key delay:delay fps:fps panels:panels fullSize:fullSize];
}
@end

static void hotkey(void *data, obs_hotkey_id key, obs_hotkey_t *unused, bool pressed)
{
    if (!pressed)
        return;
    PDSource *plugin = (__bridge PDSource *)data;
    if (key == plugin.clearKey)
        [plugin.pin clear];
    else
        [plugin pinNow:YES browserAction:nil];
}

static void *create(obs_data_t *settings, obs_source_t *source)
{
    @autoreleasepool {
        PDSource *plugin = [PDSource new];
        plugin.source = obs_source_get_weak_source(source);
        obs_source_set_async_unbuffered(source, true);
        struct obs_video_info video = {0};
        CGSize canvas =
            obs_get_video_info(&video) ? CGSizeMake(video.base_width, video.base_height) : CGSizeMake(1920, 1080);
        __weak PDSource *weak = plugin;
        plugin.pin = [[PDPin alloc] initWithCanvas:canvas
            output:^(CVPixelBufferRef buffer) {
                [weak send:buffer];
            }
            refresh:^{
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weak refresh];
                });
            }];
        plugin.pinKey = obs_hotkey_register_source(source, "pd.pin", "Pin visible windows now", hotkey,
                                                   (__bridge void *)plugin);
        plugin.clearKey = obs_hotkey_register_source(source, "pd.clear", "Clear pinned windows", hotkey,
                                                     (__bridge void *)plugin);
        return (__bridge_retained void *)plugin;
    }
}

static void destroy(void *data)
{
    @autoreleasepool {
        PDSource *plugin = (__bridge_transfer PDSource *)data;
        obs_hotkey_unregister(plugin.pinKey);
        obs_hotkey_unregister(plugin.clearKey);
        [plugin.pin clear];
    }
}

static bool clicked(obs_properties_t *props, obs_property_t *property, void *data)
{
    PDSource *plugin = (__bridge PDSource *)data;
    const char *action = obs_property_name(property);
    if (!strcmp(action, "pin"))
        [plugin pinNow:NO browserAction:nil];
    else if (!strcmp(action, "browse") || !strncmp(action, "choose_", 7))
        [plugin pinNow:YES browserAction:@(action)];
    else if (!strcmp(action, "check"))
        [plugin.pin checkFrames];
    else if (!strcmp(action, "clear"))
        [plugin.pin clear];
    return false;
}

static void defaults(obs_data_t *settings)
{
    obs_data_set_default_string(settings, "display", "");
    obs_data_set_default_int(settings, "delay", 7);
    obs_data_set_default_int(settings, "fps", 30);
    obs_data_set_default_bool(settings, "panels", false);
    obs_data_set_default_bool(settings, "full_size", false);
}

static obs_properties_t *properties(void *data)
{
    @autoreleasepool {
        PDSource *plugin = (__bridge PDSource *)data;
        obs_properties_t *props = obs_properties_create();
        obs_properties_add_text(
            props, "guide",
            "Choose a display. Pin after delay captures the windows present at the end of the countdown, "
            "including covered windows. To pin one full-screen app from another Space, refresh the list below.",
            OBS_TEXT_INFO);
        obs_property_t *display =
            obs_properties_add_list(props, "display", "Display", OBS_COMBO_TYPE_LIST, OBS_COMBO_FORMAT_STRING);
        obs_property_list_add_string(display, "Main display", "");
        CGDirectDisplayID displays[32];
        uint32_t count = 0;
        CGGetActiveDisplayList(32, displays, &count);
        for (uint32_t i = 0; i < count; ++i) {
            NSString *key = PDDisplayKey(displays[i]);
            if (!key)
                continue;
            CGSize size = CGDisplayBounds(displays[i]).size;
            NSString *name = [NSString stringWithFormat:@"Display %u", i + 1];
            if (NSThread.isMainThread) {
                for (NSScreen *screen in NSScreen.screens) {
                    if ([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == displays[i])
                        name = screen.localizedName;
                }
            }
            NSString *label = [NSString
                stringWithFormat:@"%@ · %.0f × %.0f · ID %u", name, size.width, size.height, displays[i]];
            obs_property_list_add_string(display, label.UTF8String, key.UTF8String);
        }
        obs_properties_add_int(props, "delay", "Delay (seconds)", 0, 30, 1);
        obs_properties_add_int(props, "fps", "Frame rate limit", 1, 60, 1);
        obs_properties_add_bool(props, "panels", "Include floating panels");
        obs_property_t *single = obs_properties_add_bool(props, "full_size", "Only pin one display-sized window");
        obs_property_set_long_description(
            single, "For full-screen apps. Pins the frontmost regular window covering at least 95% of both "
                    "display dimensions. Ignores floating panels. A maximized window can also qualify.");
        obs_properties_add_button2(props, "pin", "Pin after delay", clicked, data);
        obs_properties_add_button2(props, "clear", "Cancel / clear pin", clicked, data);
        obs_properties_add_button2(props, "check", "Check window frames", clicked, data);
        NSString *report = plugin.pin.report ?: @"Create a source to begin.";
        obs_properties_add_text(props, "status", report.UTF8String, OBS_TEXT_INFO);
        obs_properties_add_button2(props, "browse", "Refresh full-screen apps", clicked, data);
        NSString *status = plugin.pin.browserStatus;
        if (status.length)
            obs_properties_add_text(props, "browser_status", status.UTF8String, OBS_TEXT_INFO);
        for (PDTarget *target in plugin.pin.targets)
            obs_properties_add_button2(props, target.action.UTF8String, target.label.UTF8String, clicked, data);
        return props;
    }
}

static const char *name(void *unused) { return "Pinned Desktop (macOS)"; }

static struct obs_source_info pinned_desktop = {
    .id = "macos_pinned_desktop",
    .type = OBS_SOURCE_TYPE_INPUT,
    .output_flags = OBS_SOURCE_ASYNC_VIDEO,
    .get_name = name,
    .create = create,
    .destroy = destroy,
    .get_defaults = defaults,
    .get_properties = properties,
    .icon_type = OBS_ICON_TYPE_DESKTOP_CAPTURE,
};

bool obs_module_load(void)
{
    obs_register_source(&pinned_desktop);
    return true;
}
