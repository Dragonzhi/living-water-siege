# Full-weight font sources

`subset_fonts.py` reads the full OFL fonts from this folder but Godot must not
import them (`.gdignore`), and they are not committed (see the repository
`.gitignore`) so the Web/PCK build stays small.

Default serif source:
- `SourceHanSerifCN-SemiBold.otf` — Adobe Source Han Serif CN SemiBold,
  licensed under SIL OFL 1.1. Download:
  https://github.com/adobe-fonts/source-han-serif/releases

Default sans source (Windows):
- `C:/Windows/Fonts/NotoSansSC-VF.ttf` — Google Noto Sans SC Variable,
  licensed under SIL OFL 1.1.

The generated, renamed and subsetted files under `assets/fonts/` are committed
and are what the game actually ships.
