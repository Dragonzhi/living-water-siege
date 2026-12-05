# 素材与文化考据台账

**作品**：《活水围城 · 望田退敌》
**作者**：Dragonzhi
**更新日期**：2026-12-02

本台账记录仓库内外部依赖、字体许可、开源音频素材、程序化资产与文化元素的转译边界。与 `AI_AND_ASSETS_DECLARATION.md` 配合阅读。

---

## 1. 外部依赖

| 依赖 | 版本 / 文件 | 用途 | 许可 | 是否随发行包分发 |
|---|---|---|---|---|
| Godot Engine | 4.7.2 stable | 游戏引擎、渲染、导出 | MIT | 引擎运行时随导出模板分发；仓库不含引擎二进制 |
| Noto Sans SC | `assets/fonts/NotoSansSC-subset.ttf` | 无衬线界面/说明文字 | SIL OFL 1.1 | 是（子集） |
| Source Han Serif CN | `assets/fonts/LivingWaterSerif-subset.otf` | 宋体标题/卷轴文字 | SIL OFL 1.1 | 是（子集，已重命名） |
| 开源音频素材（OGG Vorbis） | `assets/audio/*.ogg`（共 26 个，约 2.04 MB） | BGM、护城河环境音与交互/战斗音效 | CC0 1.0 / CC-BY 4.0 / MIT（SoundFont） | 是（经多轨编曲、混音、响度归一化后压制为 44.1kHz OGG） |
| fontTools | `tools/subset_fonts.py` 使用 | 字体子集化（开发期） | MIT | 否（仅开发工具） |
| FluidSynth / FFmpeg / Python | `fluidsynth` v2.6.3 + `MuseScore_General.sf3`（MIT）+ `ffmpeg` + `numpy`/`scipy`/`librosa`/`soundfile` | 离线多轨 MIDI 渲染、实录裁剪混音、混响与 EBU R128 响度归一化 | LGPL-2.1 / MIT / BSD（仅构建期） | 否（`sf3` 仅用于构建期离线渲染，不随发行包分发） |

- 无第三方 Godot 插件、UI 框架、图集或 3D 模型。
- 项目代码许可见 `LICENSE`。字体许可与来源见 `LICENSES/OFL.txt` 和 `LICENSES/NOTICE.txt`（`assets/fonts/` 下保留同名副本）。Godot 引擎沿用其上游 MIT 许可。

---

## 1.1 开源音频素材明细（`assets/audio/`）

全部运行期音频统一为 **44.1 kHz 立体声 OGG Vorbis**，共 26 个文件，总计 **2.04 MB**（远低于 Web 端 5 MB 上限），来源均为明确标注 **CC0 1.0**、**CC-BY 4.0** 或 **MIT** 的开源音频与音色库：

| 游戏内音频文件 | 用途 | 原始素材 / 曲目 | 原作者 | 来源链接 | 许可证 | 本地加工说明 |
|---|---|---|---|---|---|---|
| `bgm_calm.ogg` | 主界面与昼间关卡 BGM | 原创 D 宫/G 徵五声编曲（FluidSynth + *MuseScore_General.sf3*）+ *Raw Běixiāo Audio* | Frank Wen / S. Christian Collins 等（SF3）· pattingthestar（北箫） | https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/ ; https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio | MIT + CC0 1.0 | 75 BPM 24 小节纯正中国五声音阶（古筝/古琴/扬琴/轻弦/木鱼 + 校准后实录北箫）、76.8s、2.0s 交叉淡化无缝循环、-18.5 LUFS |
| `bgm_tense.ogg` | 中元夜守 / 海雾 / 无尽高压 BGM | 原创 D 羽/商守城主调（FluidSynth + *MuseScore_General.sf3*）+ *Raw Běixiāo Audio* + *Samurai Nights*（`SingleLoops`：Qin / ErHu / DiZi / Beat 分轨） | Frank Wen / S. Christian Collins 等（SF3）· pattingthestar · Majadroid | https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/ ; https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio ; https://opengameart.org/content/samurai-nights | MIT + CC0 1.0 + CC-BY 4.0 | 140 BPM 48 小节（82.29s），以中式古筝/北箫/大鼓/木鱼守城主题对冲二胡/笛/战鼓压境分轨（降半音对齐 D 调）、无缝循环、-18.0 LUFS |
| `amb_river.ogg` | 护城河流水环境底噪 | *Sea and river wave sounds* (`VistulaShort_0.mp3`) + *40 CC0 water / splash / slime SFX* (`loop_water_02.ogg`) | RandomMind / rubberduck | https://opengameart.org/content/sea-and-river-wave-sounds ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 1.0 | 截取 32s 叠入柔和水声、95Hz~3.2kHz 温润带通塑形、4.0s 交叉淡化得 28.0s 无缝循环、-22.0 LUFS |
| `sfx_gate_surge_1.ogg` / `_2.ogg` / `_3.ogg` | 一/二/三级开闸放浪 | *Door Open, Door Close Set* + *40 CC0 water / splash / slime SFX* + *Water Waves* + *100 CC0 SFX* | qubodup / rockseller / transitking / rubberduck | https://opengameart.org/content/door-open-door-close-set ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx ; https://opengameart.org/content/water-waves ; https://opengameart.org/content/100-cc0-sfx | CC0 1.0 | 木闸抬栓声 + 逐级加厚的水浪拍岸与混响分层混音 |
| `sfx_gate_thud.ogg` | 蓄压不足闷响 / 弱浪碰重船 | *100 CC0 SFX* (`wooden_01`) + *80 CC0 RPG SFX* (`stones_04`) | rubberduck | https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/80-cc0-rpg-sfx | CC0 1.0 | 木石闷响低通塑形混音 |
| `sfx_valve_open.ogg` / `sfx_valve_close.ogg` | 水门 / 引水阀启闭 | *100 CC0 SFX* (`wooden_02`, `door_close_03`) + *80 CC0 RPG SFX* (`lock_01`, `lock_03`) + *40 CC0 water SFX* (`bubble_02`) | rubberduck / rockseller | https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/80-cc0-rpg-sfx ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 1.0 | 卡扣木石拨动与微弱水泡层叠 |
| `sfx_culvert.ogg` | 暗渠跨门汇水 | *RPG Sound Pack* (`bubble3`) + *40 CC0 water SFX* (`bubble_01`) | artisticdude / rockseller | https://opengameart.org/content/rpg-sound-pack ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 1.0 | 低通滤波 + 石渠微混响 |
| `sfx_ship_sink.ogg` | 敌船击沉 | *35 wooden cracks/hits/destructions* (`crack02`, `impactwood14`) + *40 CC0 water SFX* (`splash_04`) + *100 CC0 SFX* (`plop_02`) | Independent.nu / rockseller / rubberduck | https://opengameart.org/content/35-wooden-crackshitsdestructions ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx ; https://opengameart.org/content/100-cc0-sfx | CC0 1.0 | 船体木裂 + 降调重物落水溅花混音 |
| `sfx_gate_ram.ogg` | 敌船撞门 | *100 CC0 SFX* (`slam_03`) + *35 wooden cracks/hits/destructions* (`impactwood09`) | rubberduck / Independent.nu | https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/35-wooden-crackshitsdestructions | CC0 1.0 | 重木撞击低频强化与门洞混响 |
| `sfx_fire_arrow.ogg` | 火矢破空 | *Battle Sound Effects* (`Bow.wav`) + *Swishes Sound Pack* (`swish-7`) + *80 CC0 RPG SFX* (`spell_fire_07`) | Ogrebane / artisticdude / rubberduck | https://opengameart.org/content/battle-sound-effects ; https://opengameart.org/content/swishes-sound-pack ; https://opengameart.org/content/80-cc0-rpg-sfx | CC0 1.0 | 弓弦、破空呼啸与微弱火焰尾迹叠加 |
| `sfx_fire_burn.ogg` | 稻田起火 | *Fire Crackling* (`fire-1.wav`) + *80 CC0 RPG SFX* (`spell_fire_06`) | AntumDeluge / rubberduck | https://opengameart.org/content/fire-crackling ; https://opengameart.org/content/80-cc0-rpg-sfx | CC0 1.0 | 点燃瞬态 + 真实木柴噼啪声 |
| `sfx_water_extinguish.ogg` | 活水灭火蒸汽 | *Steam release sounds* (`Marker #1`) + *40 CC0 water SFX* (`splash_09`) | bart / rockseller | https://opengameart.org/content/steam-release-sounds ; https://opengameart.org/content/40-cc0-water-splash-slime-sfx | CC0 1.0 | 水花泼洒 + 柔化高频蒸汽嘶鸣 |
| `sfx_horn.ogg` | 望楼预警鼓号 / 潮汛提示 | *MuseScore_General.sf3*（Taiko / Bassoon）+ *100 CC0 SFX*（`wooden_03`）+ *Raw Běixiāo Audio*（`G3`） | Frank Wen 等（SF3）· rubberduck · pattingthestar | https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/ ; https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio | MIT + CC0 1.0 | 1.15kHz 以下温润低通塑形：远景更鼓双击 + 低沉竹木/箫息号鸣，温和克制不刺耳 |
| `sfx_oar_warning.ogg` | 夜间木桨划水预警 | *40 CC0 water SFX* (`splash_05`) + *Swishes Sound Pack* (`swish-2`) + *Door Open, Door Close Set* (`DoorOpen01`) | rockseller / artisticdude / qubodup | https://opengameart.org/content/40-cc0-water-splash-slime-sfx ; https://opengameart.org/content/swishes-sound-pack ; https://opengameart.org/content/door-open-door-close-set | CC0 1.0 | 慢速低通化桨声、水波与微弱木轴吱呀混音 |
| `sfx_morale_drop.ogg` | 望田受挫敌士气反馈（己方利好） | *Pleasing Bell Sound Effect* + *Interface Sounds* (`pluck_001`) + *100 CC0 SFX* (`bell_02`) | Spring Spring / Kenney / rubberduck | https://opengameart.org/content/pleasing-bell-sound-effect ; https://opengameart.org/content/interface-sounds ; https://opengameart.org/content/100-cc0-sfx | CC0 1.0 | 拨弦泛音与清亮短钟叠层 |
| `sfx_morale_rise.ogg` | 敌士气回升预警（敌方气焰） | *Horde War Drums loop* + *Interface Sounds* (`bong_001`) + *100 CC0 SFX* (`wooden_03`) | William Hector / Kenney / rubberduck | https://opengameart.org/content/horde-war-drums-loop ; https://opengameart.org/content/interface-sounds ; https://opengameart.org/content/100-cc0-sfx | CC0 1.0 | 战鼓单击 + 降调木梆闷响 |
| `sfx_field_warn.ogg` | 水田旱涝预警 | *100 CC0 SFX* (`wooden_02`) | rubberduck | https://opengameart.org/content/100-cc0-sfx | CC0 1.0 | 裁剪为 0.22s 克制竹木敲击声 |
| `sfx_fog_shift.ogg` | 海雾聚散过场 | *Battle Sound Effects* (`swish_3.wav`) + *Raw Běixiāo Audio* (`D4`) | Ogrebane / pattingthestar | https://opengameart.org/content/battle-sound-effects ; https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio | CC0 1.0 | 0.45× 降速低通雾风 + 远景箫息混响 |
| `sfx_skill.ogg` | 十三进士书院「活水守望令」 | *Raw Běixiāo Audio* (`D4/G4/A4/D5`) + *100 CC0 SFX* (`gong_01`) + *Bell Arpeggio 24* | pattingthestar / rubberduck / cynicmusic | https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio ; https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/bell-arpeggio-24 | CC0 1.0 | 实录北箫音高校准后编为五声上行短句，叠铜锣与编钟尾韵 |
| `sfx_victory.ogg` | 望田退敌凯旋 | *Raw Běixiāo Audio* (`G4/A4/B4/D5/E5`) + *100 CC0 SFX* (`gong_02`, `bell_03`) + *Bell Arpeggio 24* | pattingthestar / rubberduck / cynicmusic | https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio ; https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/bell-arpeggio-24 | CC0 1.0 | 校准后北箫凯旋乐句 + 铜锣编钟空间混响 |
| `sfx_defeat.ogg` | 水门失守 | *Raw Běixiāo Audio* (`A4/G4/E4/D4`) + *100 CC0 SFX* (`gong_01`) + *Horde War Drums loop* | pattingthestar / rubberduck / William Hector | https://opengameart.org/content/raw-b%C4%9Bixi%C4%81o-audio ; https://opengameart.org/content/100-cc0-sfx ; https://opengameart.org/content/horde-war-drums-loop | CC0 1.0 | 沉重战鼓铜锣 + 下行北箫尾韵 |
| `sfx_ui_click.ogg` | 界面木质轻点 | *Interface Sounds* (`click_001`) + *80 CC0 RPG SFX* (`item_wood_02`) | Kenney / rubberduck | https://opengameart.org/content/interface-sounds ; https://opengameart.org/content/80-cc0-rpg-sfx | CC0 1.0 | 3.2kHz 柔化温润木点 |
| `sfx_ui_paper.ogg` | 宣纸卷轴翻页 | *Various Paper Sound Effects* (`Paper Sound - 1.wav`) | Luckius | https://opengameart.org/content/various-paper-sound-effects | CC0 1.0 | 220Hz~6.5kHz 裁剪与柔和起止包络 |

---

## 2. 字体明细

| 文件 | 上游字体 | 上游版权/来源 | 许可 | 本地修改 |
|---|---|---|---|---|
| `assets/fonts/NotoSansSC-subset.ttf` | Noto Sans SC Variable，实例化 wght=400 | Google Noto Sans SC（Noto CJK 项目） | SIL OFL 1.1 | 按项目文本子集化；保留常用符号与自定义关卡回退字 |
| `assets/fonts/LivingWaterSerif-subset.otf` | Source Han Serif CN SemiBold，wght=600 | Adobe Source Han Serif（Noto CJK 同源） | SIL OFL 1.1 | 子集化；重命名为 “Living Water Serif”，避免使用 OFL 保留名 “Source” |

说明：

- 两个字体文件均为**子集**，只包含项目实际用字与少量回退字符，不单独售卖。
- 全量源字体位于 `tools/font_sources/`，已被 `.gitignore` 与 Godot `.gdignore` 排除，不进入仓库或发行包。
- 字体许可见 `LICENSES/OFL.txt`；来源与重命名说明见 `LICENSES/NOTICE.txt`。

---

## 3. 程序化 / 自制资产

以下素材由作者在赛期内编写、绘制或生成。自 `v1.0.2` 起，程序代码按 AGPL-3.0-only 授权，团队原创非代码资产按 CC BY 4.0 授权。

| 资产类别 | 位置 / 实现 | 生成方式 | 备注 |
|---|---|---|---|
| 2.5D 城体、水门、敌台、书院、水车、阀门、望楼 | `scripts/core/DrawKit.gd`、`scripts/entities/*`、`LevelLoader` 静态烘焙 | GDScript 几何绘制 + 调色板 | 无外部贴图；静态部分烘焙为 `SubViewport` 贴图 |
| 宋画水纹 / 护城河 / 外河 / 干渠 | `shaders/water_flow.gdshader`、`LevelLoader` | 单 Pass CanvasItem Shader + 区域局部坐标 | 方向自适应、断续行波、贴岸微沫、河口同相位延长 |
| 宣纸后处理 | `shaders/xuan_paper_post.gdshader` | 全屏 CanvasItem Shader | 纸色、纤维、墨晕、暗角、昼夜色温 |
| 写意测绘底图 | `assets/terrain/yongchang_contours.svg`、`LevelLoader.gd` | 赛期内参照「西山迎川、东望东海」格局手调/工具导出的单色 SVG → Godot 导入为 2046×1395（≤2048）单张纹理 | 2200×1500 逻辑画布，24 条路径（8 条细等高线 + 10 条主等高线 + 6 条海线），内建 0.45/0.92/1.0 分层透明度；原点锚定永昌堡；按游戏护城河 728×628 将 keep-out 扩大为 367×317 半宽 + 20px 零高程 / 105px 过渡，西山整体西移、望楼高丘位于 SVG (520,-324) 对应世界 (1160,48)；层级压在宣纸之上、河道/城体之下；`modulate` 切换昼夜 |
| 夜雾 / 海雾 / 河灯 / 香火 / 提灯 | `WeatherFX`、`LanternNight`、`LightBloom`、`sea_fog.gdshader` | 程序化绘制 + 预烘焙噪声纹理 + 加色辉光 | 海雾为三层 SDF 纸雕、单 Pass、WebGL2 友好；光标 / 泄洪浪 / 河灯拨雾 |
| 三级浪花 | `WaterSurge`、`BattleFX`、水体 Shader | 程序化几何/粒子/Shader | 涌流、急流、狂澜三档 |
| 音频系统引擎 | `scripts/autoload/AudioManager.gd` | 预加载 26 个 44.1kHz OGG Vorbis 资源；三轨总线（BGM / Ambience / SFX）、双播放器平滑交叉淡化与低通滤波 | BGM 双播放器 1.2s Crossfade、28s 护城河环境音无缝循环、16 路 SFX 池（60ms 防重入 + 微随机音高/音量）；零运行时正弦/白噪占位合成 |
| SVG 图标（主界面） | `assets/icons/volume_on.svg`、`volume_off.svg`、`theme_day.svg`、`theme_night.svg` | 手写 24×24 路径，1.9px 圆帽描边 | 导入倍率 4×；颜色由 Godot 主题调制 |
| SVG 图标（局内 HUD） | `assets/icons/hud_morale.svg`、`hud_paddy.svg`、`hud_tide_rise.svg`、`hud_tide_flat.svg`、`hud_tide_ebb.svg`、`hud_pause.svg`、`hud_restart.svg`、`hud_help.svg` | 手写 24×24 路径，1.9px 圆帽描边 | 与主界面同规格；导入倍率 4×；由 HUD 昼夜色动态调制；不含第三方图标库 |
| 应用图标 | `assets/icons/app_icon.svg`、`app_icon.png`、`app_icon.ico` | 项目自绘宣纸城徽 SVG（512×512）：暖宣纸底、细墨框、青碧护城河方环、四门桥道与中央朱砂活水印；导出 512×512 PNG 与 16/32/48/64/128/256 多尺寸 32 位 ICO | 用于 Godot 项目图标、Windows 可执行文件 / 控制台包装图标与窗口原生图标；`app_icon.svg` 保留为可编辑源，PNG/ICO 为派生文件；不含第三方图标库 |
| 关卡数据 | `data/levels/*.json` | 手工设计 + JSON 数据驱动 | 6 剧情关 + 无尽模式 |
| 开发日志截图 | `docs/devlog/*.png` | 实机截图 | 仅文档使用，非运行资产 |

**运行包内资产构成**：程序化绘制场景与着色器资产 + 两套 OFL 字体子集 + 一张原创手调/工具导出写意地形 SVG + 26 个 CC0/CC-BY 4.0/MIT 衍生音频文件（2.04 MB）+ Godot 引擎；无第三方图片、视频、3D 模型或商业音频。第三方素材占比符合赛事开源合规要求。

> **MuseScore_General / FluidR3 SoundFont MIT 致谢声明**：本作构建期使用 `MuseScore_General.sf3` 离线渲染部分管弦/民乐音轨；上游著作权归 FluidR3 (Frank Wen, 2000–2002)、FluidR3Mono (Michael Cowgill, 2014–2017)、MuseScore_General 适配 (S. Christian Collins, 2018–2019)、Temple Blocks (Ethan Winer, 2002) 及 Drumline Cymbals (Michael Schorsch, 2016) 所有，依 MIT 许可使用。

**地形声明**：`assets/terrain/yongchang_contours.svg` 为 100% 赛期原创的写意测绘矢量，按温州永昌堡「西山迎川、东望东海」的地理格局手调/工具导出山形、望楼高丘与东南海线；并按游戏护城河尺度扩大堡外留白、将望楼高丘独立到东北 `(1160,48)`。非 1:1 DEM 还原，不包含任何第三方 GIS 数据。

---

## 4. 文化元素考据与机制化转译

> 原则：下列历史/民俗信息用于说明创作依据；游戏内关卡布局、数值、事件时间线与人物称谓为玩法服务，**不是历史复原纪录片**。

| 文化元素 | 事实/民俗要点 | 游戏内转译 | 表达边界 |
|---|---|---|---|
| 永昌堡 | 明嘉靖三十七年（1558）始建；王沛、王德叔侄率义军抗倭殉身后，王叔果、王叔杲兄弟捐资、族人集资约七千余两，历时约 11 个月建成；浙江现存重要的民间自建抗倭城堡；2001 年列为全国重点文物保护单位 | 四门水网、城墙、敌台、水田与书院构成主沙盘；守城目标为保住水网与稻浪 | 城体比例、门位与关卡布局为玩法压缩；不宣称逐尺复原 |
| 「上桥下闸」四门水网 | 永昌堡设四座陆门（环海、迎川、镇山、通市）与四座水门，护城河与城内水渠相连；水门可启闭调控 | 水门开/关、蓄压/泄压、三级浪潮、暗渠跨门调压 | 将古代水利经验抽象为压力/流量数值；非工程复原 |
| 「望田退敌」 | 地方叙事称倭寇登高窥视堡内，见水田丰足而退；体现以自给与持久守城破围困 | 稻田水位/熟度、敌酋望楼扫视、敌人士气与「望田退敌」胜利条件 | 采用地方叙事/史载转述作为灵感，不复原具体战役过程 |
| 十三进士书院 | 永昌堡与王氏宗族有「十三进士」耕读传家的地方文化叙事 | 中央「十三进士书院 · 活水水车」；满能释放「活水守望令」 | 不把「十三进士」具体人名/年份写死；以书院与耕读精神作机制符号 |
| 汤和信俗 | 明初信国公汤和（1326–1395）经略沿海卫所；温州龙湾一带每逢农历七月十五中元节举行「抬佛」巡境、路祭、放河灯等民俗；2008 年入选第二批国家级非物质文化遗产名录（编号 Ⅹ-85） | 第五章「中元夜守」：夜雾、河灯、香火、提灯；河灯迟滞敌船，香火为书院积攒愿力 | 节俗流程、巡境路线与祭祀细节被压缩为夜守玩法；非民俗实录 |
| 东海潮汐 | 温州沿海潮汐涨落显著，影响河道水位与农业灌溉 | 涨潮/落潮/平潮三态，影响蓄压速度、蒸发、引水与田水位 | 潮汐周期与数值为玩法调参，不采用真实潮汐表 |
| 中元河灯 | 中元节放河灯、祭祖与祈福的地方民俗 | 河灯形成暖光带、迟滞敌船；与夜雾/提灯构成夜守视觉 | 灯式、数量与光效为艺术化处理 |

### 4.1 参考与核对说明

- 永昌堡建堡时间、王氏抗倭与捐资建堡、全国重点文物保护单位信息，依据地方志与永昌堡相关公开资料交叉核对。
- 汤和信俗的农历七月十五、第二批国家级非遗（编号 Ⅹ-85）依据国家级非遗名录公开信息。
- 「十三进士」与「望田退敌」采用地方文化叙事口径；游戏内不展开具体人物生平与年份考据。
- 赛事官方参考 PDF、地方志扫描件与图片资料**不进入仓库、不随发行包分发**；仅作为作者案头考据。
- 如评委需要进一步核对，可提供作者持有的公开资料出处清单。

---

## 5. 许可汇总

| 内容 | 许可 | 文件 |
|---|---|---|
| 项目原创代码、着色器和 Dora 启动脚本 | AGPL-3.0-only | `LICENSE` |
| 团队原创非代码资产、关卡数据、文档和实机封面 | CC BY 4.0 | `LICENSES/CC-BY-4.0.txt` |
| Noto Sans SC 子集 | SIL OFL 1.1 | `LICENSES/OFL.txt` |
| Source Han Serif CN 子集 | SIL OFL 1.1 | `LICENSES/OFL.txt` |
| 开源音频素材（`assets/audio/*.ogg`） | CC0 1.0 / CC BY 4.0；构建期 SoundFont 保留 MIT | 见第 1.1 节明细 |
| Godot Engine | MIT | 引擎发行说明 |

---

## 6. 核对结论

- 仓库内无第三方图片、视频、3D 模型或官方参考 PDF；所有外部音频与 SoundFont 均源自 OpenGameArt.org（CC0 1.0 / CC-BY 4.0）及 MuseScore_General（MIT）并已逐项登记溯源。
- 第三方素材仅为两套 OFL 中文字体子集与经混音编曲的开源 OGG 音频（音频总计 2.04 MB）；整体原创代码与程序化视觉占比高，符合赛事合规要求。
- 所有文化元素均以机制化转译进入玩法，并在本台账标注表达边界。
- 如发现素材来源、许可或文化表述需要修正，将在提交截止前更新本台账与 `AI_AND_ASSETS_DECLARATION.md`。

---

**作者**：Dragonzhi
**日期**：2026-12-02
