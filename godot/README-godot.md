# Yukikaze Godot Port

Three.js 网页游戏《自制游戏》(yukikaze) 的 Godot 4 移植工程。本目录为 scripts-first 骨架：场景与脚本分阶段加入。

## Engine pin

- Godot **4.8-stable** (`config/features=PackedStringArray("4.8")`)
- Portable editor exe: `C:/pinoeer/tools/godot/godot.exe`
  (source: https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_windows_arm64.exe.zip,
  sha256 `3fa3b3305fc8b419947a8e08a9cba71dd373ad1787434cc4999577090b633af5`)

## Headless checks (CI-style)

```bat
:: version
C:\pinoeer\tools\godot\godot.exe --version

:: load project, compile scripts, print errors (exit 0 = clean)
C:\pinoeer\tools\godot\godot.exe --headless --quit --path "C:\pinoeer\自制游戏-wt\godot"

:: single-script syntax check
C:\pinoeer\tools\godot\godot.exe --headless --check-only --script <file.gd>
```

## Phased plan

| Phase | Scope |
|---|---|
| P1 | input + flight (输入与飞行) |
| P2 | HUD + weapons |
| P3 | AI + modes |
| P4 | audio + facilities |

## Layout

- `scripts/` — GDScript sources
- `scenes/` — `.tscn` scenes
- `.godot/` — engine cache, git-ignored