# 版本与发布流程

本文记录《活水围城 · 望田退敌》的版本号、Git tag、Windows、Web、Dora 评审包与 Release 流程。
赛程与提交硬规范以 `docs/00 赛事与设计上下文.md` 为准，本文只负责可复现的发布操作。

## 1. 单一版本源

- 游戏版本只写在 `project.godot`：

```ini
[application]
config/version="1.0.2"
```

- 主界面左下角从该字段动态读取并显示：`1.0.0-rc.1` → `v1.0.0 RC-1`，正式版 `1.0.2` → `v1.0.2`。
- Windows 导出预设的 `application/file_version` / `application/product_version` 由
  `tools/release.py` 同步，不要再手改第二份版本号。
- 修改版本后运行：

```bash
python tools/release.py set-version 1.0.2
python tools/release.py check
```

## 2. 版本与 Tag

| 类型 | `project.godot` | Tag | Release |
|---|---|---|---|
| 候选版 | `1.0.0-rc.1` | `v1.0.0-rc.1` | 勾选「设置为预发版本」 |
| 正式版 | `1.0.2` | `v1.0.2` | 不勾选「设置为预发版本」 |

- Tag 使用附注标签，与 Release 一一对应：

```bash
git tag -a v1.0.0-rc.1 -m "v1.0.0-rc.1 打包测试版"
```

- Tag 在导出、压包与冒烟全部通过后再打；不要移动已发布的 tag。
- RC-1 之后若还需改代码，递增为 `1.0.0-rc.2`，不要覆盖 RC-1。
- 已锁定 / 已提交的 tag 禁止 `git push -f`、删除或覆盖。

## 3. Windows 版本资源

`tools/release.py` 按 SemVer 映射为 Windows 四段版本：

| SemVer | FileVersion | ProductVersion |
|---|---|---|
| `1.0.0-rc.1` | `1.0.0.1` | `1.0.0.0` |
| `1.0.0-rc.2` | `1.0.0.2` | `1.0.0.0` |
| `1.0.2` | `1.0.2.0` | `1.0.2.0` |

导出预设中同时保留：

```ini
application/modify_resources=true
application/company_name="Dragonzhi"
application/product_name="活水围城"
application/file_description="活水围城 · 望田退敌"
```

Godot 4.7.2 导出时会调用编辑器设置里的 rcedit；若导出报资源修改失败，先确认 rcedit 路径有效。

## 4. 导出

使用 **Godot 4.7.2 stable**（标准版，非 .NET）及其 4.7.2 导出模板。当前工程目标为 4.7.2，旧版 4.5 模板导出的产物不得作为 RC / 正式包。

```bash
# 以实际 Godot 4.7.2 可执行文件替换 <Godot 4.7.2 可执行文件>
<Godot 4.7.2 可执行文件> --headless --path . \
  --export-release "Windows Desktop" build/windows/LivingWaterSiege.exe

<Godot 4.7.2 可执行文件> --headless --path . \
  --export-release "Web" build/index.html
```

导出后必须确认：

- `build/windows/LivingWaterSiege.exe` 内嵌 `Godot Engine v4.7.2.stable`；
- `build/index.wasm` 同样来自 4.7.2；
- Windows 文件属性的 FileVersion / ProductVersion / CompanyName 与上表一致。

### Dora 评审包

Windows、Web 和 Dora 的运行包都从同一份准备参评的游戏源码快照导出。生成 PCK 前，使用 Godot 4.7.2 完成资源导入：

```bash
mkdir -p build
godot --headless --path . --import --quit
godot --headless --path . --export-pack "Windows Desktop" build/game.pck
```

将本次导出的 `build/game.pck` 复制到 Dora 评审提交的仓库根目录，与 `init.lua`、`.dora/` 和完整 Godot 源码一同交付。开发期间根目录的 PCK 由 Git 忽略。制作正式评审提交时显式暂存这一个已验证的 PCK（`git add -f -- game.pck`）。提交后如游戏代码或资源有改动，须从新快照重新导出并更新 PCK。

用 Dora SSR 1.10.2 Windows x64 OpenGL 版从新副本启动，检查主菜单版本号、首关键鼠操作、放浪后的尾迹和音频。在主菜单点击「退出游戏」，确认回到内置编辑器并能再次运行。确认 README 的 Dora 运行方式可复现后再锁定评审提交。

## 5. 压包与校验

```bash
python tools/release.py package
```

该命令会：

- 校验 `project.godot` 与 `export_presets.cfg` 版本一致；
- 校验工作区没有未提交的受跟踪文件；
- 确认 exe 确由 Godot 4.7.2 导出；
- 只把 `build/windows/LivingWaterSiege.exe` 放到 zip 根目录；
- 生成 `build/LivingWaterSiege-Windows-x64.zip` 与 `build/SHA256SUMS.txt`。

发行包文件名固定为 `LivingWaterSiege-Windows-x64.zip`，不要把 `build/` 根目录的截图、探针、旧 Web 产物或源码打进包内。

## 6. 冒烟

1. 在**全新的空目录**解压 zip，确认根目录有 `LivingWaterSiege.exe`。
2. 双击启动，进入关卡，按 `P` / `Esc` 暂停，返回营地，再点「退出游戏」。
3. 检查主界面左下角版本号与本次 tag 一致。
4. Web：`python -m http.server 8000 --directory build`，从 `http://127.0.0.1:8000/` 进入；确认控制台零脚本 / Shader 错误，首次点击后音频正常初始化。

## 7. Release

1. 推送提交与 tag（经作者核对后再推；不要自动 push）：

```bash
git push origin main
git push origin v1.0.2
```

2. 在 AtomGit 公开仓库「发行版（Releases）→ 新建发行版」选择对应 tag。
3. 上传 `LivingWaterSiege-Windows-x64.zip`，确认运行包在下载列表首位、匿名可下载。
4. RC 勾选「设置为预发版本」；正式版不勾选。
5. 记录提交哈希、tag、Release 链接与 zip 的 SHA256。
6. Release 更新后回官网「01 仓库提交」重新读取并重新提交。

## 8. 发布检查清单

- [ ] `python tools/release.py check` 通过。
- [ ] Windows / Web 均由 Godot 4.7.2 导出。
- [ ] `build/LivingWaterSiege-Windows-x64.zip` 根目录含 `LivingWaterSiege.exe`。
- [ ] SHA256 已记录。
- [ ] 空目录解压后可启动、暂停、返回、退出。
- [ ] 主界面版本号与 tag 一致。
- [ ] Web 控制台零错误，首次点击音频正常。
- [ ] 六个剧情关卡与无尽模式均可加载，未出现脚本错误。
- [ ] AtomGit 评审提交包含与 Windows / Web 同一源码版本导出的 `game.pck`，从新检出的副本能在 Dora SSR 中运行。
- [ ] 工作区无未提交受跟踪文件；tag 指向已验收提交。
