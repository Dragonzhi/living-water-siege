<a href="https://2026gamejam.osgame.org/"><img src="https://atompie.osgame.org/api/v1/promotions/9/revisions/14/image?file_id=2963" alt="2026 开源游戏开发大赛" width="100%" /></a>

# 活水围城 · 望田退敌

![Dora SSR 1.10.2](https://img.shields.io/badge/Dora%20SSR-1.10.2-526D82?style=for-the-badge) ![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478CBF?style=for-the-badge)
[![代码许可 AGPL-3.0-only](https://img.shields.io/badge/License-AGPL--3.0--only-527A35?style=for-the-badge)](LICENSE)
[![原创资产 CC BY 4.0](https://img.shields.io/badge/Assets-CC%20BY%204.0-647B36?style=for-the-badge)](LICENSES/CC-BY-4.0.txt)

## 游戏介绍

《活水围城 · 望田退敌》是一款以温州永昌堡「上桥下闸、望田退敌」与龙湾汤和信俗「中元夜守」为文化骨架的水网守望策略游戏。玩家不在城头砍杀，而在水枢前守城：水门自蓄压、开闸放浪、引水润田，让城内的稻浪替你把敌军望退。

- **活水蓄压 · 单次放浪**：水门平时始终闭闸蓄压，按 `W/A/S/D` 或点击只放一次浪；水压不足 `30%` 时只轻颤闷响，不空放。蓄压到 `30%`、`55%`、`80%` 分别释放涌流、急流与狂澜；狂澜可冲碎重船。浪头沿河道铺开，溅起的白沫会留在水面上，随后慢慢散去。
- **开局引水**：全部关卡引水阀开局关闭，稻田水位约 `36%`；先开对应引水阀，才能把活水引入田里。
- **暗渠跨门调压**：任一水门压力超过 `72%`，水会沿城墙暗渠自动驰援告急水门；单次输送 `14` 压，捐水门保留至少 `58%`。
- **窥望慑敌**：敌酋登望楼扫视城内水田。稻田处于 `25%–78%` 安全水位、没有明火与涝淹时，敌人士气持续下降，直至不战自退。
- **潮汐与夜守**：东海涨潮蓄压快、引水猛，落潮则慢而田易干；第五章「中元夜守」以河灯、香火与提灯守城，第六章海雾与晴空轮转。
- **十三进士书院**：书院满能可释放「活水守望令」，四门各补 `35%` 水压、门体微修 `12%`，并使稻田短时免于失调。
- **写意地形底图**：以永昌堡为画布中心，参照「西山迎川、东望东海」的地理格局，按游戏护城河 `728×628` 扩大堡外留白，赛期内手调/工具导出西北/西南双山、迎川鞍部、东北望楼高丘与东南海线；望楼独立于东北高丘 `(1160,48)`。输出 `2200×1500` 单色 SVG（24 条路径，内建分层透明度）；局内与主界面共用一张 `2046×1395` 静态纹理（≤2048），昼夜由 `modulate` 切换，不增加逐帧绘制。
- **集中调参**：`data/game_config.json` 统一管理构图、地形对齐、水网/稻田/船速/天气数值；局内按 `Backspace` 重开关卡时自动热重载，单关 JSON 显式字段可覆盖全局。

六个剧情关卡（引水入城 / 撞角惊涛 / 潮信两至 / 火矢焚田 / 中元夜守 / 四门终局）加「潮涌东海」无尽模式，全部由 `data/levels/*.json` 数据驱动。

## 操作说明

建议第一次从「引水入城」开始。第一章会常显键位，遇到放浪、引水、涝淹、敌船撞门、望楼窥望和守望令等机制时，会短暂停战，在相关物件旁给出提示。可继续，也可跳过提示。后续剧情中，新船型首次进入视野时会提示，同一存档内跨关或重玩时会记住已介绍的船型。

1. **启动方式（Windows 10 / 11）**：在 AtomGit 仓库的「发行版（Releases）」下载 `LivingWaterSiege-Windows-x64.zip`，**完整解压**到任意目录，双击 `LivingWaterSiege.exe` 运行，无需安装。若 SmartScreen 提示未知发布者，选择「更多信息 → 仍要运行」；构建未做代码签名。
2. **退出方式**：主界面左下角「退出游戏」保存进度后正常退出；局内先按 `P` / `Esc` 打开暂停菜单，选择「返回营地」回到主界面，再点「退出游戏」，或直接 `Alt+F4`。Web 端不显示该按钮，关闭浏览器标签页即可。

| 动作 | 按键、按钮或手势 |
| --- | --- |
| 北门「镇山」开闸放浪 | `W` |
| 西门「迎川」开闸放浪 | `A` |
| 南门「通市」开闸放浪 | `S` |
| 东门「环海」开闸放浪 | `D` |
| 西 / 东引水阀 | `Q` / `E` |
| 北 / 南引水阀（四田关卡） | `R` / `F` |
| 十三进士书院「活水守望令」 | `Space` |
| 重开当前关卡 | `Backspace` |
| 暂停 / 继续 | `P` 或 `Esc` |
| 鼠标 | 左键点击水门、引水阀、书院；夜间与海雾中移动鼠标提灯拨雾 |
| 触屏 | 点按水门、阀门、书院，或使用竖屏底部操控盘。夜间与海雾中可拖动提灯 |

主界面可用方向键与 `Enter` 操作菜单和弹窗，`Esc` 关闭当前弹窗。

源码运行：使用 **Godot 4.7.2 stable**（标准版，非 .NET）打开 `project.godot`，主场景为 `res://scenes/MainMenu.tscn`，首次导入资源后按 `F5` 运行。同一工程可导出为单线程 HTML5 / WebGL2 构建，需通过静态服务器访问，不能直接双击 `index.html`。

### 在 Dora SSR 中运行

使用 [Dora SSR 1.10.2](https://github.com/IppClub/Dora-SSR/releases/tag/v1.10.2) 的 **Windows x64 OpenGL** 版。在 Dora Web IDE 工作区放入本项目，确认 `game.pck` 与根目录的 [`init.lua`](init.lua) 同级，选中项目后点击「运行」。游戏支持鼠标和上述键位。点击游戏主界面的「退出游戏」可结束本次运行并返回内置编辑器，也可在 Web IDE 中点击「停止」。

若当前检出的源码没有 `game.pck`，用 Godot 4.7.2 打开这个版本的工程并完成资源导入，然后在「项目 → 导出」中选择 **Windows Desktop**，点「导出 PCK/ZIP」并保存为 `game.pck`。命令行操作见[发布流程](docs/RELEASING.md#dora-评审包)。

## 开源协议

原创代码与资产版权 © 2026 Dragonzhi。以下许可适用于 `v1.0.2` 起的项目版本。此前发布版本的授权以其对应标签中的许可为准。

| 范围 | 适用许可 | 署名 |
| --- | --- | --- |
| 项目原创代码（GDScript、GDShader、Python 工具、Dora Lua 入口及其他原创程序代码） | [AGPL-3.0-only](LICENSE) | Dragonzhi |
| 团队原创非代码资产（程序化生成的画面、自制图标与底图、关卡数据、原创编曲、文案、文档与实机封面） | [CC BY 4.0 正文](LICENSES/CC-BY-4.0.txt) · [许可页面](https://creativecommons.org/licenses/by/4.0/) | Dragonzhi |

混合音频中的项目原创部分适用 CC BY 4.0。第三方字体、音频采样、音乐分轨及组件保留原许可和署名，来源及修改见下方与 [素材台账](ASSETS_LEDGER.md)。再发布原创资产时请保留署名和许可链接，并标明修改。

## 第三方素材与组件

- **第三方素材说明**：可运行资产包含两套 SIL OFL 1.1 中文字体子集，以及 26 个基于开源音频（**CC0 1.0 / CC-BY 4.0**）与 MIT SoundFont（*MuseScore_General.sf3*）在本地多轨编曲、剪辑混音与响度归一化压制的 `.ogg` 音频（总计 2.04 MB）；画面、地形与图标均为程序化生成或手绘，无第三方图片、视频、3D 模型或插件。

| 素材或组件 | 作者与来源链接 | 许可证或授权依据 | 使用位置及修改 |
| --- | --- | --- | --- |
| Godot Engine 4.7.2 | [Godot Engine](https://godotengine.org/) | MIT | 游戏引擎、渲染与导出模板；仓库不包含引擎二进制 |
| Noto Sans SC（子集） | [Google Noto CJK](https://github.com/notofonts/noto-cjk) | [SIL OFL 1.1](LICENSES/OFL.txt) | 界面正文与说明文字；按项目用字子集化（wght=400），来源与重命名说明见 [NOTICE](LICENSES/NOTICE.txt) |
| Source Han Serif CN SemiBold（子集） | [Adobe Source Han Serif](https://github.com/adobe-fonts/source-han-serif) | [SIL OFL 1.1](LICENSES/OFL.txt) | 标题与卷轴宋体；按项目用字子集化（wght=600）并重命名为 “Living Water Serif”，避免使用 OFL 保留名 “Source” |
| *MuseScore_General.sf3*（`bgm_calm.ogg`、`bgm_tense.ogg`、`sfx_horn.ogg`） | Frank Wen / Michael Cowgill / S. Christian Collins 等 · [MuseScore SoundFont](https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/) | MIT | 仅构建期用 FluidSynth 离线渲染中国五声民乐/弦乐/鼓点音轨，叠合实录北箫与抗倭对峙分轨 |
| *Samurai Nights* 分轨（`bgm_tense.ogg`） | Majadroid · [OpenGameArt](https://opengameart.org/content/samurai-nights) | CC-BY 4.0 | 夜守/海雾/无尽关卡 BGM 中用于敌军压境对峙段落（Qin/ErHu/DiZi/Beat 降半音对齐 D 调），与中式守城主题交织对冲 |
| 护城河流水与战斗/UI Foley（`amb_river.ogg` 及 23 个 `sfx_*.ogg`） | RandomMind、pattingthestar、Kenney、rubberduck、rockseller、transitking、qubodup、Independent.nu、AntumDeluge、bart、William Hector、Luckius、artisticdude、Spring Spring、cynicmusic、Ogrebane · 详单见 [ASSETS_LEDGER.md](ASSETS_LEDGER.md#11-开源音频素材明细assetsaudio) | CC0 1.0 | 实录水声、北箫、门闸木石、火矢、蒸汽、更鼓竹梆、战鼓、宣纸与编钟采样分层混音与响度对齐 |

## AIGC 声明

| 工具或模型 | 生成或辅助的内容 | 人工修改与核对 |
| --- | --- | --- |
| 大语言模型对话工具（LLM） | 玩法方向推演、机制文案与文档草稿、GDScript / GDShader 片段建议与边界条件检查 | 全部内容经作者阅读、改写并在 Godot 4.7.2 实机验证；核心玩法、数值平衡、视觉定调与最终取舍由作者决定 |
| 本地编程 Agent（ZCode 工作流 / 终端代码 Agent） | 界面布局与焦点链原型、重构建议、截图与焦点审计脚本、素材与合规文档整理 | 同上；所有合入代码与文档均由作者逐项核对，未直接采用未经运行的生成结果 |

未使用文生图、文生视频或文生音频服务直接生成最终美术与音频文件；游戏内画面由代码程序化绘制或手写 SVG，音频基于 CC0 1.0 / CC-BY 4.0 开源实录与多轨分轨在本地裁剪混音压制为 44.1 kHz OGG Vorbis。更完整的 AI 使用说明与赛前代码申报见 [AI_AND_ASSETS_DECLARATION.md](AI_AND_ASSETS_DECLARATION.md)，字体与素材考据见 [ASSETS_LEDGER.md](ASSETS_LEDGER.md)，赛程、评分与提交清单见 [docs/00 赛事与设计上下文.md](docs/00%20赛事与设计上下文.md)，开发日志见 [docs/devlog/](docs/devlog/)，版本更新见 [CHANGELOG.md](CHANGELOG.md)，发布流程见 [docs/RELEASING.md](docs/RELEASING.md)。
