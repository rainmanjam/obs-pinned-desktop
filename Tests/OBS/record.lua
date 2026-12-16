-- Loaded only by the test instance of OBS. No WebSocket server is needed.
local obs = obslua
local dir = script_path()
local state = "starting"
local started = 0
local function read(file)
    local f = io.open(dir .. file, "r")
    if not f then return nil end
    local value = f:read("*l")
    f:close()
    return value
end
local function report(label, info)
    local f = assert(io.open(dir .. "events.txt", "a"))
    f:write(os.date("%H:%M:%S"), " ", label, " ", info or "", "\n")
    f:close()
    local t = assert(io.open(dir .. "state.new","w"))
    t:write(label,"\n")
    t:close()
    os.rename(dir.."state.new", dir.."state")
    state = label
    started = os.time()
end
local function action(button)
    local s = assert(obs.obs_get_source_by_name("Center pin"))
    local props = assert(obs.obs_source_properties(s))
    if button then obs.obs_property_button_clicked(assert(obs.obs_properties_get(props,button)),s) end
    local status = obs.obs_property_description(assert(obs.obs_properties_get(props,"status")))
    local w = obs.obs_source_get_width(s)
    obs.obs_properties_destroy(props)
    obs.obs_source_release(s)
    return status,w
end
local function verify_scene()
    local s = obs.obs_frontend_get_current_scene()
    if not s then return false end
    local scene = obs.obs_scene_from_source(s)
    local items = obs.obs_scene_enum_items(scene)
    local valid = obs.obs_source_get_name(s) == "Center verification" and items and #items == 1
    if valid then
        local src = obs.obs_sceneitem_get_source(items[1])
        valid = obs.obs_source_get_id(src) == "macos_pinned_desktop" and obs.obs_source_get_name(src) == "Center pin"
    end
    if items then obs.sceneitem_list_release(items) end
    obs.obs_source_release(s)
    if not valid then return false end
    for i=1,6 do
        local audio = obs.obs_get_output_source(i)
        if audio then obs.obs_source_release(audio) return false end
    end
    return not obs.obs_frontend_streaming_active()
end
local expected
local function choose_clock()
    local s = assert(obs.obs_get_source_by_name("Center pin"))
    local props = assert(obs.obs_source_properties(s))
    local key = assert(read("target"))
    local selected = obs.obs_properties_get(props,key)
    local choices = {}
    if selected then
        for id in read("candidates"):gmatch("[^,]+") do
            local p = obs.obs_properties_get(props,id)
            if p then table.insert(choices,obs.obs_property_description(p)) end
        end
        local f = assert(io.open(dir .. "choices.txt", "w"))
        f:write(table.concat(choices,"\n"),"\n")
        f:close()
        local label = obs.obs_property_description(selected)
        assert(label:find("#"..expected.."$",1) and label:find("Full screen",1,true))
        obs.obs_property_button_clicked(selected,s)
    end
    obs.obs_properties_destroy(props)
    obs.obs_source_release(s)
    return selected ~= nil
end
-- Allow only the exact set of test windows. Never record other desktop content.
local function matches(status)
    local count = 0
    local seen = {}
    for id in expected:gmatch("%d+") do
        if seen[id] or not status:find("#"..id.." ",1,true) then return false end
        seen[id] = true
        count = count + 1
    end
    return count>0 and status:find("^"..count.." of "..count.." windows have an image%.") ~= nil
end
local function step()
    local elapsed = os.time()-started
    if (state=="failed" or state=="done") and read("reset") and not read("pin")
       and not obs.obs_frontend_recording_active() and verify_scene() then
        report("ready","Waiting for a fresh clock window")
        return
    end
    if state == "starting" then
        if verify_scene() and not obs.obs_frontend_recording_active() then report("ready",action(nil))
        elseif elapsed>12 then report("failed","No isolated video-only test scene") end
    elseif state == "ready" then
        expected = read("pin")
        if expected and expected:match("^%d[%d,]*$") and verify_scene() then
            if read("picker") then
                action("browse")
                report("browsing",expected)
            else
                action("pin")
                report("pinning",expected)
            end
        end
    elseif state == "browsing" then
        if choose_clock() then report("pinning",expected)
        elseif elapsed>6 then report("failed","The inactive clock was not offered.") end
    elseif state == "pinning" then
        local status,width = action("check")
        if matches(status) and width>0
           and verify_scene() and not obs.obs_frontend_recording_active() then
            report("armed",status)
            obs.obs_frontend_recording_start()
        elseif elapsed>8 then
            report("failed",status.." width="..tostring(width))
            action("clear")
        end
    elseif state == "armed" then
        if obs.obs_frontend_recording_active() then report("recording",action(nil))
        elseif elapsed>8 then report("failed","Recording did not start") action("clear") end
    elseif state == "recording" then
        if read("stop") or elapsed>32 then
            obs.obs_frontend_recording_stop()
            report("stopping",action(nil))
        elseif not obs.obs_frontend_recording_active() then report("failed","Unexpected recording stop")
        end
    elseif state == "stopping" and not obs.obs_frontend_recording_active() then
        action("clear")
        report("done","OBS recording stopped")
    end
end
local function poll()
    local ok, msg=pcall(step)
    if not ok then
        if state=="recording" then obs.obs_frontend_recording_stop() end
        report("failed",tostring(msg))
    end
end
function script_load(settings)
    if os.getenv("PD_OBS_TEST") ~= dir then return end
    report("starting",obs.obs_get_version_string())
    obs.timer_add(poll,200)
end
