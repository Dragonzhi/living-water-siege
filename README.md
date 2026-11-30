# 活水围城 · 望田退敌

> 温州永昌堡「上桥下闸、望田退敌」× 龙湾汤和信俗「中元夜守」的水网守望策略游戏。

**Godot 4.7.2** · **Windows 10/11** · **HTML5 / WebGL2** · **2026 OSGJ 开源游戏开发大赛**

---

## 一句话

你不是在城头砍杀，而是在水枢前守城：闭闸蓄压，开闸放浪，引水润田；当敌酋登高窥望，看见堡内稻浪连片，便不战自退。

---

## 核心玩法

- **活水蓄压 · 三级浪**：闭闸截停敌舟并蓄压，`30%` 涌流、`55%` 急流破甲、`80%` 狂澜碎重船。开闸时机与水量决定能否冲沉来船。
- **暗渠跨门调压**：任一水门压力超过 `72%`，水会沿城墙暗渠自动驰援危急水门；单次输送 `14` 压，捐水门保留至少 `58%`。第四章起出现单向暗渠，只能顺流相济。
- **窥望慑敌**：敌酋会登望楼扫视城内水田。稻田处于绿色安全水位、没有明火与涝淹，敌人士气就会被削；连续守成可令其士气崩溃。
- **东海潮汐**：涨潮蓄压快、引水猛，却容易涝田；落潮蓄压慢、田易干。看潮调闸，比一味开闸更重要。
- **海雾提灯**：第六章海雾与晴空每约 `22` 秒轮转。雾中火矢难燃、敌船隐没；移动鼠标或拖动触屏提灯，才能照出伏船。
- **中元河灯**：第五章「中元夜守」以河灯照亮水道、迟滞敌船；田头香火依稻田康健为书院水车积攒愿力。
- **稻田水位**：安全区间 `25%–78%`。低于下限干裂，高于上限涝淹，都会掉熟度；熟度满即守成。
- **十三进士书院**：满能释放「活水守望令」，四门补压、门体微修，并短时锁定稻田安全水位。

六个剧情关卡 + 无尽模式，全部由 `data/levels/*.json` 驱动。

---

## 操作

| 操作 | 键位 / 输入 | 说明 |
|---|---|---|
| 北门「镇山」 | `W` | 开/关北水门 |
| 西门「迎川」 | `A` | 开/关西水门 |
| 南门「通市」 | `S` | 开/关南水门 |
| 东门「环海」 | `D` | 开/关东水门 |
| 西 / 东引水阀 | `Q` / `E` | 开阀引活水润田、灭火；闭阀防涨潮涝淹 |
| 北 / 南引水阀 | `R` / `F` | 四田关卡扩展键位 |
| 十三进士书院 · 活水守望令 | `Space` | 满能释放 |
| 重开当前关卡 | `Backspace` | — |
| 暂停 / 继续 | `P` 或 `Esc` | 局内暂停菜单 |
| 鼠标 | 左键点击 / 移动 | 点击水门、引水阀、书院；夜间与海雾中移动鼠标提灯 |
| 触屏 | 点按 / 拖动 | 点按水门、阀门、书院；拖动提灯；自动适配竖屏 |

主界面可用方向键与 `Enter` 操作菜单、弹窗；`Esc` 关闭当前弹窗。桌面端主界面左下角提供「退出游戏」，Web 端自动隐藏，关闭浏览器标签页即可退出。

---

## 运行方式

### Windows 10/11 发行版

1. 解压赛事提交包或 Releases 中的 Windows 压缩包。
2. 运行 `LivingWaterSiege.exe`，无需安装。
3. 若 SmartScreen 提示未知发布者，选择「更多信息 → 仍要运行」。构建未做代码签名。
4. 主界面左下角「退出游戏」可正常退出；`Alt+F4` 亦可。

发行版为 x86_64 Windows 构建，PCK 已内嵌到 `LivingWaterSiege.exe`；若分发时另行附带 `.pck`，请保持与可执行文件同目录。

### HTML5 / 网页端

Web 构建需要浏览器支持 **WebGL2**，推荐最新版 Chrome / Edge / Firefox。

本地运行（不能直接双击 `index.html`，`file://` 会阻止 WASM/PCK 加载）：

```bash
cd build
python -m http.server 8080
# 浏览器打开 http://localhost:8080/
```

也可以把 `build/` 目录整体部署到任意静态站点。构建为**单线程**版本，不需要 SharedArrayBuffer 或特殊 COOP/COEP 响应头。

- 首次点击或按键后才会解锁音频，这是浏览器的自动播放限制。
- Web 端不显示「退出游戏」按钮；关闭标签页即退出。

### 从源码启动（Godot 4.7.2）

要求：Godot **4.7.2 stable** 标准版（非 .NET）、64 位系统、对应版本的导出模板。

```bash
# 1. 首次导入资源（字体、SVG、Shaders）
godot --headless --path . --import

# 2. 编辑器启动
godot --path . --editor

# 或直接运行主场景
godot --path .
```

项目主场景为 `res://scenes/MainMenu.tscn`，无第三方插件依赖。存档写入 `user://living_water_save.json`；Web 端由 Godot 写入浏览器 IndexedDB。

#### 重新导出

```bash
mkdir -p build/windows
godot --headless --path . --export-release "Windows Desktop" build/windows/LivingWaterSiege.exe
godot --headless --path . --export-release "Web" build/index.html
```

`build/`、`builds/`、`exports/` 与常见可执行/打包产物已在 `.gitignore` 中忽略，不会进入仓库。Web 预设使用 `web/shell.html` 自定义加载页，关闭线程支持。

---

## 项目结构

```text
scenes/                 MainMenu / GamePlay 场景
scripts/autoload/       GameState、AudioManager
scripts/core/           WaterNetwork、LevelLoader、WaveController、WeatherFX、LanternNight 等
scripts/entities/       WaterGate、IntakeValve、RiceField、AcademyWheel、WatchtowerScout、EnemyBoat 等
scripts/ui/             MainMenu、TitleSandbox、HudController、LevelForge、后处理与雾层
data/levels/            index.json、level_01..06、endless.json
shaders/                宋画水纹、宣纸后处理、海雾、夜雾、田水、阀门与 UI 着色器
assets/fonts/           OFL 字体子集与许可文件
assets/icons/           自制极简 SVG 图标
tools/                  字体子集、截图/焦点审计、机制探针（不参与导出）
web/shell.html          Web 自定义加载页
docs/                   项目上下文、开发日志、素材与 AI 声明
```

---

## 文档与合规

- [AI 使用与素材声明](AI_AND_ASSETS_DECLARATION.md)
- [素材与文化考据台账](ASSETS_LEDGER.md)
- [项目上下文（赛程 / 提交清单 / 架构）](docs/project_context.md)
- [开发者日志](docs/devlog/)
- [MIT License](LICENSE)

### AI 与素材摘要

- 策划推演、交互原型、部分 GDScript/GDShader 草稿与文档整理使用了大语言模型与本地编程 Agent；核心玩法决策、视觉定调、数值平衡、实机调试、Bug 验收与最终整合均由参赛者人工主导并大幅修改。
- 场景建筑、宋画水纹、宣纸后处理、三级浪、程序化 16-bit PCM 音效与 SVG 图标均为赛期内代码生成或自制。
- 仅使用两套 SIL OFL 1.1 中文字体子集：Noto Sans SC 与 Source Han Serif CN；无第三方图片或音频素材。第三方素材占比远低于 50%。
- `shaders/sea_fog.gdshader` 参考了作者赛前个人雾着色器思路，赛期内重构为单 Pass、预烘焙噪声、WebGL2 友好与光标拨雾版本；详见 AI/素材声明。

### 文化说明

永昌堡、王氏抗倭、十三进士书院、四门水网与汤和信俗（农历七月十五中元节俗，国家级非物质文化遗产）均经机制化转译进入玩法，**不是历史复原纪录片**。具体史实与民俗表述以 `ASSETS_LEDGER.md` 的考据说明为准。

---

## License

- 项目代码与自制资产：**MIT**，见 [LICENSE](LICENSE)。
- 字体：**SIL Open Font License 1.1**，见 [assets/fonts/OFL.txt](assets/fonts/OFL.txt) 与 [assets/fonts/NOTICE.txt](assets/fonts/NOTICE.txt)。
- Godot Engine：MIT。
