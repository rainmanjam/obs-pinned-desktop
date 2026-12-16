#import <Foundation/Foundation.h>
#include <obs.h>
#include <assert.h>

// Load only our bundle into a fresh libobs process. No scene collection is opened.
int main(int argc, char **argv)
{
    @autoreleasepool {
        assert(obs_startup("en-US", NULL, NULL));
        if (argc == 2) {
            obs_module_t *module = NULL;
            assert(obs_open_module(&module, argv[1], ".") == MODULE_SUCCESS);
            assert(obs_init_module(module));
        } else {
            // Exercise the same bundle lookup that OBS uses in the per-user plugin directory.
            struct obs_runtime_module_info info = {
                .path_info = {"build/%module%.plugin/Contents/MacOS", "build/%module%.plugin/Contents/Resources"},
                .type = OBS_MODULE_TYPE_PLUGIN};
            struct obs_module_failure_info failures = {0};
            obs_load_plugins(&info, &failures);
            assert(failures.count == 0);
            obs_module_failure_info_free(&failures);
        }
        const char *id = "macos_pinned_desktop";
        assert(obs_source_get_module(id));
        assert(!strcmp(obs_source_get_display_name(id), "Pinned Desktop (macOS)"));
        obs_source_t *source = obs_source_create(id, "Pin smoke test", NULL, NULL);
        assert(source && obs_source_get_output_flags(source) == OBS_SOURCE_ASYNC_VIDEO);
        obs_data_t *settings = obs_source_get_settings(source);
        assert(obs_data_get_int(settings, "delay") == 7 && obs_data_get_int(settings, "fps") == 30);
        obs_data_release(settings);
        obs_properties_t *props = obs_source_properties(source);
        assert(props && obs_properties_get(props, "display") && obs_properties_get(props, "check"));
        assert(obs_properties_get(props, "full_size"));
        assert(obs_properties_get(props, "browse"));
        assert(strstr(obs_property_description(obs_properties_get(props, "status")), "No windows"));
        // Start and immediately cancel. The test never reaches a screen capture request.
        obs_property_button_clicked(obs_properties_get(props, "pin"), source);
        obs_property_button_clicked(obs_properties_get(props, "clear"), source);
        obs_properties_destroy(props);
        BOOL cleared = NO;
        for (int i = 0; i < 30 && !cleared; i++) {
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
            props = obs_source_properties(source);
            cleared = strstr(obs_property_description(obs_properties_get(props, "status")), "Cleared") != NULL;
            obs_properties_destroy(props);
        }
        assert(cleared);
        obs_source_release(source);
        obs_shutdown();
        puts("PASS: libobs plugin loading, source creation, settings, cancel and teardown");
    }
}
