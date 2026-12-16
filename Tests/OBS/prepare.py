"""Make a clean one-source profile for the real OBS app. Never open the user's scene files."""

from pathlib import Path
import argparse
import json, shutil, uuid

parser = argparse.ArgumentParser()
parser.add_argument("display")
mode = parser.add_mutually_exclusive_group()
mode.add_argument("--multi-window", action="store_true")
mode.add_argument("--picker", action="store_true")
parser.add_argument("--local-build", action="store_true")
args = parser.parse_args()

root = Path(__file__).resolve().parents[2]
run = root / "build" / ("picker-obs" if args.picker else "multi-obs" if args.multi_window else "center-obs")
home = run / "home"
support = home / "Library/Application Support"
obs = support / "obs-studio"
profile = obs / "basic/profiles/CenterTest"
scenes = obs / "basic/scenes"
plugin = Path.home() / "Library/Application Support/obs-studio/plugins/pinned-desktop.plugin"
if args.local_build:
    plugin = root / "build" / "pinned-desktop.plugin"
display = str(uuid.UUID(args.display)).upper()
run.mkdir(parents=True, exist_ok=True)
if home.exists() or any((run / flag).exists() for flag in ("state", "pin", "stop", "finish")):
    raise SystemExit(f"Close the previous test instance and move {run} aside before a new run.")
if args.picker:
    (run / "picker").write_text("1")
(run / "display").write_text(display + "\n")
for folder in [profile, scenes, run / "recordings", obs / "plugins", obs / "plugin_config/obs-websocket"]:
    folder.mkdir(parents=True, exist_ok=True)
if not (obs / "plugins" / plugin.name).exists():
    shutil.copytree(plugin, obs / "plugins" / plugin.name)
shutil.copyfile(Path(__file__).with_name("record.lua"), run / "record.lua")
(obs / "global.ini").write_text(f"""[General]
MaxLogs=10
Pre33.0Migrated=true
LastVersion=553648131
EnableAutoUpdates=false
MacOSPermissionsDialogLastShown=1

[Video]
Renderer=Metal

[Locations]
Configuration={support}
SceneCollections={support}
Profiles={support}
PluginManagerSettings={support}
""")
(obs / "user.ini").write_text("""[General]
FirstRun=true
ConfirmOnExit=false
WarnedAboutClosingDocks=true

[BasicWindow]
WarnBeforeStartingRecord=false
WarnBeforeStoppingRecord=false
RecordWhenStreaming=false
PreviewEnabled=true

[Basic]
Profile=CenterTest
ProfileDir=CenterTest
SceneCollection=CenterTest
SceneCollectionFile=CenterTest.json
ConfigOnNewProfile=false
""")
(obs / "plugin_config/obs-websocket/config.json").write_text('{"server_enabled":false,"first_load":false}')
(profile / "basic.ini").write_text(f"""[General]
Name=CenterTest

[Output]
Mode=Simple
FilenameFormatting=Center-OBS-%CCYY%MM%DD-%hh%mm%ss

[SimpleOutput]
FilePath={run/'recordings'}
RecFormat2=mkv
RecQuality=Small
RecEncoder=x264
StreamEncoder=x264
RecTracks=1
RecRB=false

[Video]
BaseCX=1920
BaseCY=1080
OutputCX=1920
OutputCY=1080
FPSType=0
FPSCommon=30
ColorFormat=NV12
ColorSpace=709
ColorRange=Partial

[Audio]
ChannelSetup=Stereo
SampleRate=48000
""")
source_id = str(uuid.uuid4())
pin = dict(
    name="Center pin",
    uuid=source_id,
    id="macos_pinned_desktop",
    versioned_id="macos_pinned_desktop",
    settings=dict(display=display, delay=0, full_size=not args.multi_window, panels=False, fps=30),
    enabled=True,
    muted=True,
    mixers=0,
)
item = dict(
    name=pin["name"],
    source_uuid=source_id,
    visible=True,
    locked=True,
    align=5,
    rot=0.0,
    id=1,
    pos=dict(x=0.0, y=0.0),
    pos_rel=dict(x=-16 / 9, y=-1.0),
    scale=dict(x=1.0, y=1.0),
    scale_rel=dict(x=1.0, y=1.0),
    scale_ref=dict(x=1920.0, y=1080.0),
    bounds_type=0,
    bounds_align=0,
)
scene = dict(
    name="Center verification",
    id="scene",
    versioned_id="scene",
    uuid=str(uuid.uuid4()),
    canvas_uuid="6c69626f-6273-4c00-9d88-c5136d61696e",
    settings=dict(items=[item], id_counter=1),
    enabled=True,
)
collection = dict(
    name="CenterTest",
    version=2,
    current_scene=scene["name"],
    current_program_scene=scene["name"],
    scene_order=[dict(name=scene["name"])],
    sources=[pin, scene],
    groups=[],
    canvases=[],
    current_transition="Cut",
    resolution=dict(x=1920, y=1080),
    modules={"scripts-tool": [dict(path=str(run / "record.lua"), settings={})]},
)
(scenes / "CenterTest.json").write_text(json.dumps(collection, indent=2))
print(run)
