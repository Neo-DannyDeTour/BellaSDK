
# Asset Manager

An asset-library browser for the Godot editor, written in GDScript.

## Installation

Copy `addons/assets_manager` into your project's `addons` directory. This is
an editor plugin; no C++ build or native library is required. Enable it under
**Project > Project Settings > Plugins**.

## Asset Manager

Enable the plugin under **Project > Project Settings > Plugins** and select
**Asset Manager** alongside 2D and 3D. Choose a directory with the green book,
the path dropdown or the right-click menu; Godot remembers the choice per
project. The dropdown shows the current path and recent libraries, with the
**Grid** toggle beside it. Hover over the path to see it in full.
The right-click menu also works in empty library space.
The library is checked for changes in the background while Asset Manager is
visible; use **Refresh library** or F5 for an immediate rescan. Select a
category in the collapsible tree to show its files in the adjacent list.
Expand a category and select a discovered extension to show only that type.
**All** shows every file type; categories include images, 2D and 3D, audio,
video, fonts, scenes, materials, particles, animations, tiles, physics,
navigation, environments, scripts, shaders, resources, archives and other files.
Godot text resources and scenes are also classified by their declared types,
so an asset may appear in several categories as well as Scenes or Resources.
Files are scanned recursively. **Folders** lists immediate subfolders of the
library root; open a folder to browse its files recursively in a contents list
below the file list. Its type filter and search apply to the open folder.
Selecting another folder updates the contents list; changing categories closes it.
Ctrl+Alt+Shift+I focuses categories, Ctrl+Alt+I focuses files, Ctrl+Alt+J focuses
open folder or ZIP contents, and Ctrl+Alt+K switches between the file lists.
Hidden entries and symbolic links are skipped. Folders can be inspected but
cannot currently be copied or dragged. Search uses a case-insensitive
subsequence. Lists show filenames only; hover over an item for its relative
path. Drag the dividers to resize the panes. **Grid** shows cached image and
glTF/GLB thumbnails; other types use SVG icons rendered at the editor's scale.
The sort menu offers path, filename,
extension and modification date. ZIP entries use name order for modification date.

The star menu stores the current library or selected item as a favorite and
lists recent libraries. Select a favorite to return to its library and item.
Right-click selected files and choose **Blacklist selected files** to hide
them. **Show hidden** only reveals blacklisted files (marked in the list); it
does not remove them from the blacklist. Select one or more revealed files,
then right-click **Remove from blacklist** or press **Ctrl+Alt+Shift+B** to
remove all selected files from the blacklist. The
blacklist is saved per library in `res://.asset_manager/data/blacklist.json`;
ZIP entries are tracked separately for each archive. Folders are not blacklisted.
Blacklisting only hides files; it does not delete them.

The **Blacklisted** category lists existing blacklisted library files regardless
of the **Show hidden** setting. It also lists ZIP archives containing blacklisted
entries: open an archive to see and restore those entries. An archive listed
only because it contains blacklisted entries is not itself blacklisted.
Remove selected entries with the same right-click action or shortcut.
When either file viewer gains focus, missing files and ZIP entries are removed
from the current library's blacklist. Unavailable libraries, unreadable
directories and ZIP archives are reported and their entries are preserved.

Right-click and choose **Create tag...**, enter a name in the centered field,
and press Enter. The new tag is assigned to any selected files; creating it
without a file selection makes an empty tag. Use **Tag selected files** in
the right-click menu to change existing assignments, or drag
them onto a tag under **Tags** in the category tree. Checked menu entries
remove that tag from all selected files; unchecked entries add it. Select a
tag to browse its files, or **Tags** to see all tagged files. Tagged ZIP
entries are grouped under their archive. Tags are saved per library in
`res://.asset_manager/data/tags.json` without changing the source files.

The **Archives** category lists ZIP, RAR, 7z, TAR and other common archives.
Only ZIP contents can be browsed; other archives can be copied or renamed.
Double-click a ZIP, press Enter, or use **View folder / ZIP files**
(Ctrl+Alt+O) to browse its contents in the lower viewer with a type filter,
search, preview and selection shortcuts.
Previews read entries in memory, without extracting files to disk. Select the
entries you want, then use a copy action to import them into the project.
glTF/GLB and OBJ/MTL dependencies are included automatically. ZIP entries cannot be dragged or copied using **Copy all
shown**: select them explicitly first. Unsafe and duplicate archive paths are
rejected. Empty or unreadable ZIP entries cannot be imported because Godot's
ZIP reader does not distinguish an empty file from a read failure.

ZIP previews support in-memory image formats, WAV/OGG/MP3, dynamic fonts,
shaders, and glTF/GLB. glTF sidecars in the same archive are read in memory for preview.
glTF/GLB and OBJ/MTL sidecars are included when importing the model; other
selected entries use their basenames.
Bitmap fonts and formats requiring Godot's importer need to be imported before
previewing, as do image formats without buffer decoders in your Godot version.

Use the help-file icon or **F1** for the scrollable shortcut list, which shows
file-type-specific shortcuts for the current preview; **Escape**
closes help. **Ctrl+Alt+G** opens and focuses Asset Manager from elsewhere in
the editor. In Library, Up/Down selects and previews items, Shift+Up/Down
extends or shrinks the selection, and Left/Right cycles categories outside text
fields and the category tree. Ctrl+Alt+Shift+Left/Right resizes the panes. The eye icon or Ctrl+Alt+V
shows or hides the full-width information panel. It lists every selected name,
the selection count, file details, destination, library path, and status.
Errors reveal the panel if hidden. On macOS, use Command instead of Ctrl.
The settings dialog also has a **Donate** button that opens the Stripe donation
page in your browser.

WAV, OGG, and MP3 files appear under **Audio**, including music. The preview
shows a waveform and transport bar with play/pause, stop, zoom, position and
duration. Click or drag the waveform to scrub; scrolling over it or using the
zoom buttons changes the visible time range. Use the scrollbar to navigate a
zoomed waveform; playback follows the playhead when it leaves the visible range.
Ctrl+Alt+Plus/Minus zooms, Ctrl+Alt+0 resets zoom, and
Ctrl+Alt+Comma/Period seeks backward or forward five seconds.
Ctrl+Alt+Shift+J/K pans the waveform and Ctrl+Alt+Shift+P plays or pauses.
Ctrl+Alt+P and the right-click menu play or stop audio. Waveforms are generated in the
background for WAV, OGG and MP3 streams; other audio resources can be played
but may not have a waveform. The cog-button settings include a sound preview
volume control, remembered per project. It does not change the project's audio
buses or extracted files. New projects start at 46% preview volume.

Right-drag the waveform to select an audio region. Middle-drag moves an existing
selection without changing its duration, clamped to the clip. With no region selected,
the whole file is extracted. Use **Extract** or Ctrl+Alt+Shift+E to save a WAV
in the library root's `extracted` folder, or right-click and choose **Extract
to project** to save it in the current FileSystem dock folder. Right-click
without dragging opens the actions menu and keeps the selection. Extraction
creates a new 16-bit stereo WAV at Godot's audio mix rate without changing the
source or overwriting files. At the end of a clip, up to 2 ms of silence may
be added when Godot's decoder does not return the final frames.

When previewing a font, edit the text field under the preview to change the
sample. The text is retained while browsing other assets; Ctrl+Alt+T focuses
the field. Scroll over the font preview, or use Ctrl+Alt+Plus/Minus, to resize
the sample text. The default preview size is 64 pixels.

Use Ctrl/Cmd-click or Shift-click to select multiple files, or right-click and
choose **Select all shown** to select the filtered list. The most recently
selected item is previewed, and the library header shows selection counts.
Press **F2** while a file list is focused or choose **Rename selected** from
the right-click menu to rename library files and ZIP archives. Enter a name
pattern using `{name}` for the original name and `{n}` for a sequence starting
at 1. Extensions and directories are retained. Conflicting or invalid names
are rejected before renaming, and a preview shows the resulting names; hover
over a truncated error to see it in full.
Errors during renaming are reported. This
changes the library originals, not copies, and does not update project resource
references. Folders and entries inside ZIP archives cannot be renamed.
**Ctrl+Alt+R** copies the selection to the project root;
**Ctrl+Alt+F** copies it to the current FileSystem dock folder.

Use **Set category destination folder** in the right-click menu to choose a project
folder for the current category. The choice is remembered per project and category;
All has its own destination. In the contents viewer, the active filter chooses
the destination. Music files use the Audio destination; a previously saved
Music destination is not used. Archive files shown in a folder or ZIP contents
list use the Other destination. Newly added categories use the previous Other
destination until a destination is set for them. Use the menu to copy the selection there, or
**Copy all shown** to copy the filtered list, even without selecting items.
The settings dialog offers **Skip** (default), **Rename copies**, or **Replace**
for import conflicts. Replace requires confirmation. Conflicts and copy errors
are reported in the information panel. You can drag multiple selected files
onto a folder in the FileSystem dock; files with matching names cannot be
dragged together. Dragging stages copies under `.godot/asset_manager_drag` so
Godot's normal move operation cannot move the library original; cancelled
drags may leave cached copies there. Godot's usual conflict dialog applies.

To add project files to the library, select one or more files in Godot's
FileSystem dock, right-click and choose **Add to Asset Manager library**.
Choose a library first. Copies go into type folders at the library root, such as
`Images`, `Audio`, `Materials` or `Scenes`; unknown types go into `Other`.
Existing files are never overwritten, and the result dialog reports copies
and failures. A text scene is exported under `Scenes/<scene name>/`: the root
scene and its dependencies are in that folder, and every recursively referenced
child scene has one sibling folder containing its own scene and dependencies.
Shared dependencies are copied into each scene folder. Scene and resource
references are made relative; import a scene with a copy action to bring in the
bundle and remap script paths. Dragging bundled scenes is disabled.

Name collisions, missing files, binary Godot resources and unsupported model
formats are reported rather than producing an incomplete bundle. Dynamic or
constructed script paths cannot be discovered reliably and are reported for
manual review. For other file types only selected files are copied. Project
originals are not moved or changed.

Direct external previews cover Godot-decodable images, WAV/OGG/MP3 audio,
fonts, glTF/GLB models, and standalone Godot resources and scenes without
external dependencies. Imported project resources use Godot's preview
generators where available. StandardMaterial3D and ORMMaterial3D resources
have a live sphere preview. Canvas materials and canvas shaders are shown on a
checkerboard; particle process materials use a sample 3D particle mesh.

Canvas-item and spatial shaders and ShaderMaterials have live uniform controls
over the preview, using Godot's editors for colors, ranges and other
uniform types. Use **Uniforms** to show or hide the scrollable controls on the
left. **Uniform controls visibility** in settings adjusts their opacity, including
the toggle, from 0% to 100% (the default), and is remembered per project. Spatial shaders
are shown on a sphere. Each sampler2D uniform uses the texture chooser for 20
built-in patterns, library images, or Texture2D resources. **Project texture...**
also selects a Texture2D from the current project. Other texture types retain
Godot's native editors. **Original value**
restores its original texture. Both texture pickers show a thumbnail grid and a
large preview of the selected texture beside the grid. **Library only** hides
built-in patterns, project selections and the original or checkerboard option,
leaving library and open-ZIP textures.
**Reset** restores all original parameters;
**Save material** creates a separate `.tres` in the project without overwriting
an existing file, embedding selected built-in textures. Preview edits never
change the source shader or material. Double-sided spatial shaders that write
alpha use a preview-only depth prepass unless they specify a depth mode or a
non-mix blend mode; partly transparent surfaces can still show sorting
artifacts. For canvas shaders, **2D sample** uses the same patterns and library
images for the preview sprite. Both pickers
include images in the currently open ZIP. Search the list or choose
**Checkerboard** to restore the default sprite. The sample is retained while
browsing previews, but is not saved into the material. Raw shader includes are
resolved within the library, project, or ZIP root; missing or unsafe includes are reported.
ShaderMaterials containing includes and shader types other than canvas-item and
spatial cannot be previewed with these controls.

Scenes containing Polygon2D or 2D/3D CPU/GPU particles preview those explicit
nodes without attaching scene scripts. Other nodes, nested scene instances and
mixed 2D/3D effects may not be represented in that preview. Particle bounds are
an approximation. Compressed binary assets and binary scene contents cannot
always be classified by their internal types. ZIP-contained Godot resources,
external resources with dependencies, and formats requiring Godot's importer
(such as FBX, OBJ and Blend) must be imported with their dependencies for
preview. Not every resource has a visual preview. Only load trusted Godot
resources; loading a resource or its dependencies can execute tool scripts.
The Video category lists video files but does not provide playback.
Copying glTF/GLB with external images or buffers, or OBJ with
referenced MTL materials and textures, also copies those dependencies,
preserving their paths relative to the library or ZIP root. Unsupported MTL
options are reported rather than importing an incomplete model. FBX, Blend,
DAE and unbundled Godot resource dependencies are not discovered automatically
and are reported for manual import. Dragging copies only selected files, not
dependencies; use a copy action for models with sidecars.
Embedded glTF textures are loaded in memory without extracting files into the
library.

3D previews rotate around the preview's vertical Y axis. Click or right-click
the preview, or press Ctrl+Alt+Space, to freeze or resume automatic rotation
and animation playback. Left-drag to rotate, middle-drag to pan, and scroll to
zoom while frozen or playing. Changing animations while frozen shows their first frame. Reset restores the rotation
and camera view, keeping the chosen forward direction and pause state. Zoom
slows as the camera approaches the model, with the near clip plane adjusted
for close inspection. The cog button opens settings, where **3D zoom influence**
sets the percentage of remaining distance moved per zoom-in step. **3D rotation
speed** adjusts automatic rotation relative to its base speed; zero stops it.
**3D animation speed** changes the selected clip's playback speed relative to
its original speed; zero stops playback. These settings are remembered per
project and do not change generated characters. New projects start with 10%
zoom influence, 286% rotation speed, 100% animation speed, and 2% normal
length. Ctrl+Alt+W also opens settings. Keyboard
alternatives are Ctrl+Alt+Shift+W/A/S/D to rotate, Ctrl+Alt+Plus/Minus to zoom,
and Ctrl+Alt+0 to reset.
Use the **Scale** slider or numeric field to resize width, height and depth
together, without scaling the grid. Values are multipliers of the original
size; the slider covers 0.001x-10x and the numeric field 0.001x-1000x. Each change
reframes the camera and resets pan and zoom.
GLB scales are remembered per library in the project's
`res://.asset_manager/data/glb_scales.json`; scans register unscaled library
GLBs, and GLBs viewed inside ZIP archives are tracked separately. Existing
scale data from the previous project-root JSON is carried over.
Copy actions apply each GLB's remembered scale, including in batches; Ctrl+Alt+F
copies into the current FileSystem folder. Dragging stages the original file.
For a resized `.glb` model, **Save GLB** below the preview creates a separate `.glb` in the project
without overwriting existing files or changing the source. It is disabled
until the model is resized and is not offered for other source formats.
Godot-specific scene features and custom shaders may not be retained by the
glTF exporter. The character wizard uses the original model and its own sizing;
select the saved GLB to use the resized model there.

The indicator in the preview shows the model's positive X (red), Y (green),
and Z (blue) axes as it rotates. A crossed endpoint points away from the camera.
**Floor grid** or Ctrl+Alt+Shift+H toggles a grid aligned to the model's
original XZ plane. It rotates with the model without changing its spacing.
Metric spacing is 1 mm, 1 cm and 1 m; click **Metric** to switch to Imperial
spacing of 1/16 inch, 1 inch and 1 foot. Fine lines fade as they become too small to see. The model's
width, height and depth are shown in metres at the current preview scale, with one
Godot unit treated as one metre. Particle preview bounds are approximate.
The color swatch below the 3D preview opens Godot's color picker for the
background; the selected color is remembered per project. The default is black.
Use Ctrl+Alt+Shift+G to focus the swatch, then Space or Enter to open it.
**Wireframe** overlays triangle edges and **Normals**
shows vertex normals; Ctrl+Alt+Shift+F/N toggles them. Both overlays follow
model transforms, skinning, and blend shapes without changing the model.
Normals are shown only for front-facing triangles and are depth-tested against
opaque geometry; wireframe edges remain visible through the model. Surfaces without
vertex normals or triangle faces cannot show normal lines. The settings dialog
adjusts normal length as a percentage of the model's bounding radius and saves
it per project. Updating normals on large animated meshes can affect preview
performance.
Custom mesh implementations outside ArrayMesh, PrimitiveMesh and ImmediateMesh
are not supported by the overlays and are reported in the status.
The displayed vertex count sums stored surface vertices for visible mesh
instances in the initial pose; polygons and faces both count imported triangles,
not original authoring polygons. Non-triangle primitives do not add to the face count.
Choose the model's forward axis (+Z, -Z, +Y or -Y) under the preview, or
press Ctrl+Alt+U to cycle directions. Changing it turns that face toward
the camera and resets the rotation angle.
Use the arrows below the preview or Ctrl+Alt+B/N to cycle available
animations. Non-looping animations repeat while previewed. The preview plays
clips embedded in the model; it does not combine separate animation files with
the selected model. Framing uses the initial animated pose, so zoom out if a
later pose extends beyond the preview.

Right-click a previewable 3D model and choose **Create character**, or press
Ctrl+Alt+Q. The wizard assigns optional idle, walk, run, and attack animations,
the model's forward axis (+/-X, +/-Y, or +/-Z), scale, capsule dimensions, and
movement speeds. By default it fits the visible model's current pose to a
1.8-unit height and fits a capsule to its bounds. Choose a different target
height, keep the source scale, or enter a custom multiplier; turn off automatic
collider fitting to edit the capsule. A capsule's radius cannot exceed half its
height, so wide or flat models may need a different shape after creation.
The wizard adds an undoable CharacterBody3D to the current 3D scene or saves a
new `.tscn` in the project. Its starter controller uses arrow keys to move,
Shift to run, and Godot's `ui_accept` action to attack; adjust the script and
collider for your game. Scroll the form if it does not fit on screen. The model
must have a working preview. The controller script remains
in the plugin folder.

### Controls and shortcuts

Keyboard shortcuts require focus inside Asset Manager, except Ctrl+Alt+G,
which also works elsewhere in the editor. Shortcuts do not run while an Asset
Manager dialog is open; Escape closes help. On macOS, use Command instead of
Ctrl.

| Navigation and interface | Action |
| --- | --- |
| Ctrl+Alt+G | Open Asset Manager and focus Library from the editor |
| Up / Down | Select and preview an item in the focused list |
| Shift+Up / Down | Extend or shrink the list selection |
| Left / Right | Cycle categories outside text fields and the category tree |
| Ctrl+Alt+Left / Right | Cycle categories, including from search |
| Ctrl+Alt+Shift+Left / Right | Resize the library and preview panes |
| Ctrl+Alt+Shift+I | Focus the category tree |
| Ctrl+Alt+I / J | Focus Library / the open folder or ZIP file list |
| Ctrl+Alt+K | Switch between the two viewers |
| Ctrl+Alt+S | Focus search |
| Ctrl+Alt+W | Open Asset Manager settings |
| Ctrl+Alt+T | Focus the font preview text field |
| Scroll over font preview or Ctrl+Alt+Plus / Minus | Resize the font sample |
| Ctrl+Alt+O | View files in the selected folder or ZIP archive |
| F2 | Rename selected library files |
| Ctrl+Alt+V | Show or hide information |
| Ctrl+Alt+E | Show status details |
| Ctrl+Alt+M or Shift+F10 | Open the actions menu |
| F1 or Ctrl+Alt+H | Open help |
| Escape | Close help |

| Library actions | Action |
| --- | --- |
| Ctrl+Alt+L | Choose the library directory |
| F5 | Refresh the library |
| Ctrl+Alt+A | Select all shown items |
| Ctrl+Alt+Shift+B | Remove selected files from the blacklist |
| Ctrl+Alt+D | Set the current category's destination folder |
| Ctrl+Alt+C | Copy selected files to the category folder |
| Ctrl+Alt+Shift+C | Copy all shown files to the category folder |
| Ctrl+Alt+R | Copy selected files to the project root |
| Ctrl+Alt+F | Copy selected files to the current FileSystem folder |
| Ctrl+Alt+P | Play or stop the selected audio |
| Ctrl+Alt+Q | Open the character wizard for the selected 3D model |
| Ctrl+Alt+Comma / Period | Seek audio backward / forward five seconds |
| Ctrl+Alt+Plus / Minus, Ctrl+Alt+0 | Zoom the waveform in / out, or reset zoom |
| Ctrl+Alt+Shift+J / K | Pan the zoomed waveform left / right |
| Ctrl+Alt+Shift+P | Play or pause audio |
| Ctrl+Alt+Shift+E | Extract the selected audio region or whole file to the library |

| 3D preview | Action |
| --- | --- |
| Left-drag | Rotate the model horizontally and vertically |
| Middle-drag | Pan the 3D preview |
| Scroll up / down | Zoom in / out |
| Click, right-click or Ctrl+Alt+Space | Freeze / resume rotation and animation |
| Ctrl+Alt+Shift+W / A / S / D | Rotate up / left / down / right |
| Ctrl+Alt+= / + / - | Zoom in with = or +, out with -; keypad + and - also work |
| Reset button or Ctrl+Alt+0 | Reset rotation and camera view |
| Forward selector or Ctrl+Alt+U | Choose or cycle the forward direction |
| Animation arrows or Ctrl+Alt+B / N | Previous / next animation |
| Wireframe / Normals or Ctrl+Alt+Shift+F / N | Toggle debug overlays |
| Floor grid or Ctrl+Alt+Shift+H | Toggle the floor grid |
| Color swatch or Ctrl+Alt+Shift+G | Pick a background color (shortcut focuses swatch) |

Right-click in the workspace outside text fields opens the actions menu;
right-clicking the 3D preview instead pauses or resumes rotation. Ctrl/Cmd-click or
Shift-click selects multiple library items, and dragging selected items into the
FileSystem dock stages copies.

## Requirements

Godot 4.6.3 or newer. Tested with Godot 4.6.3 and 4.7.2.

## License

MIT License. See `LICENSE`.

## AI disclosure

AI tools were used in the development of this addon.
