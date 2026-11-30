<!-- markdownlint-disable MD033 MD041 -->
<img src="assets/FarLoneSails.ico" alt="FAR: Lone Sails" width="68" align="left" />

# LiveSplit-FarLoneSails

LiveSplit auto splitter, layout, and split template for **FAR: Lone Sails** (Steam, PC, Unity IL2CPP x64).

## Contents

- `scripts/FarLoneSails.asl` — LiveSplit Scriptable Auto Splitter (`FarLoneSails.exe` / `GameAssembly.dll`) for automatic run start and split progression.
- `config/FarLoneSails.lsl` — LiveSplit layout configured with the Scriptable Auto Splitter component.
- `config/FAR Lone Sails - Any% [Post Speed Patch].lss` — Split template for `Any% [Post Speed Patch]` (31 segments).
- `assets/FarLoneSails.ico` — Game icon file for LiveSplit / shortcuts.

## Setup

1. Clone or download this repository.
2. **Edit `config/FAR Lone Sails - Any% [Post Speed Patch].lss` before opening it in LiveSplit**:
   - Replace the placeholder `<LayoutPath>` (`C:\your\path\to\the\lsl\file\FarLoneSails.lsl`) with your local path to `config/FarLoneSails.lsl` (or clear it), as LiveSplit errors if a `.lss` file points to a nonexistent `.lsl` file.
3. **Update the script path for `config/FarLoneSails.lsl`** (either in the file or inside LiveSplit):
   - Replace `<ScriptPath>` (`C:\your\path\to\the\asl\file\FarLoneSails.asl`) in `config/FarLoneSails.lsl` with your local path to `scripts/FarLoneSails.asl`, **or** open the layout in LiveSplit and set **Script Path** under **Edit Layout → Scriptable Auto Splitter**, then save.
4. Open **LiveSplit**, load your splits (**Open Splits**) and layout (**Open Layout** if needed), check **Start**, **Split**, and **Reset** in **Edit Splits → Settings**, and run **FAR: Lone Sails** via Steam.

## Notes

- Tested with LiveSplit `1.8.37` and the Steam post-speed-patch release of **FAR: Lone Sails**.
- See `CHANGELOG.md` for version history.

## License

Licensed under the [GNU General Public License v3.0](LICENSE).
