# REF02 · 角色与动作训练场

用同一套按键，把同一个动作交给不同身体，直接在 Godot 里试手感。主工程沿用公司版庭院、中文编号和衔接规则，演员换成三套独立绑定的成人灰模。默认白龙娘保留角和小翼，隐藏尾巴、头发和眼部装饰。

**[山地训练场](山地训练场.cmd)　[山地双视角录像](docs/预览/山地动作.mp4)　[按动作查询](docs/山地动作查询.html)　[逐项实测](docs/山地实测.md)　[动作回归指南](docs/动作回归指南.md)　[公司庭院](公司庭院.cmd)　[绿顶复测](绿顶复测.cmd)　[跳接对照](docs/预览/跳接对照.mp4)　[动作搭配](动作搭配.cmd)　[动作单元](动作单元.cmd)　[试玩路线](docs/明早试玩.md)　[运动框架](docs/运动框架.md)　[五档地形实录](docs/预览/地形翻越.mp4)　[身高实测表](docs/身高实测.md)　[中文动作目录](动作目录.md)　[整合与验证](docs/REF02整合.md)**

![公司庭院实机画面](docs/预览/公司庭院.png)

## 先试一次只换空中动作

在[公司庭院](公司庭院.cmd)站定，按 **F4**，选「公司全套」，再按 **5**。在前翻装配中，只把「向前翻转」改成「剪式 R061」。按 **V** 对比单段和整套，按 **Enter** 回到场地，再按 **Q**。起跳和落地仍是原来的团身版本。按 **F1** 看当前片源。

[三栏回放](docs/预览/子动作对照.mp4) · [查两个区间能不能接](docs/子动作查询.html) · [实测范围](docs/子动作实测.md) · [接入说明](docs/标准动作单元.md)

完整地形测试可按角色和身高分批续跑。用 `.\tools\motion.ps1 test-mountain -TerrainSet cells -Rate 60 -Resume` 启动或继续，详见[分批复测](docs/动作回归指南.md#按身高分批续测)。

## 在坡面和墙角试动作

双击 **[山地训练场.cmd](山地训练场.cmd)**，或在游戏里按 **F12** 切换。按 3 横切山腰，6 贴着坡上的右墙，7 站进山地 L 形内角。按住 Shift 看其他方向的站位表。按 0 回同一个点，F5 到公司庭院。

按 **F1** 看坡度与两只脚的间隙。绿点表示承重，白点表示非承重，橙点提醒复查。按 P 定格，逗号和句号逐帧，按 K 在本机留档。先试一次 **Shift + 4，松键，D + X**，再到 **2** 号坡地试 **A + X**，比较原地侧翻与完整横移。

在山地按 **Shift + ]** 到台沿。右脚开始在台外，观察收脚、站稳和环顾，再按 W 沿边走。点开[不同身高的台沿实测](docs/山地动作查询.html#rim)对照左右脚。按 **Shift + 0** 背向内角，松开快捷键后按 N 滑出。按 **Shift + 8** 换成迎向近角，比较同一滑铲遇到两面墙的结果。

[双视角录像](docs/预览/山地动作.mp4) 包含横坡步行、蹲行、贴墙侧翻、内角跳接前翻、下坡侧翻、台沿收脚和背向内角滑铲。[地形实测表](docs/山地实测.md) 逐项区分位移缩短、原地完成、试抓、停步与受阻。双击本机的 [山地动作查询.html](docs/山地动作查询.html) 可按角色、身高、频率和 F4 搭配筛选，点一格看水平位移、起终点高差、脚底间隙和实测原因。助跑默认按住 Shift + W 半秒，复测命令末尾加 `-RunUpMs 400` 可把动作键提前 0.1 秒。

## 先跑一圈

Windows 上解压或克隆整个仓库，双击 **公司庭院.cmd**。第一次启动先导入资源。只试玩用 Godot 4.8 即可。启动器会查找 `GODOT_EXE`、`GODOT_BIN`、PATH 和 Steam 库。也可在仓库根目录手动运行。

```powershell
godot --headless --path godot --import
godot --path godot -- --office
```

| 想试什么 | 操作 |
| --- | --- |
| 走、跑、停 | 鼠标转镜头，WASD 移动，Alt + W 慢跑，Shift + W 冲刺。跑中松开 W，或直接反按 S |
| [冲刺跳接前翻](docs/预览/跳接对照.mp4) | 按 1 回直道。Shift + W 跑稳，先单按空格。复位后同速起跳，空格后紧接 Q。原身高白龙娘约从 4.00 米增至 4.80 米 |
| 左右侧翻 | A 选左、D 选右，松开再按 X 仍按上次方向翻。新开游戏默认向右。底部 X 旁显示当前选择。公司版快速响应缩短起跳准备，开阔地的空中横移与 E 相同，受限时依次试短翻和原地翻。F4 选「跑酷」时会用跑酷 144 自己的起落动作原地翻 |
| 沿墙翻 | 按数字行的 `=` 或 `-` 到蓝墙两处起点，站定按 Q。按 0 重试。F1 显示「沿墙翻转」。正对可抓的台沿时仍可抓沿，再按 F 登顶 |
| 前翻接跑 | 按 1，Shift + W 跑稳后按 Q。一直按住可续跑，空中松键可收步。再试前翻下落时按 V |
| [潜行和匍匐](docs/预览/低姿移速.mp4) | 按 1 回中央，用 W 步行。C 切潜行，Z 切匍匐，再按同一个键恢复。步行 1.65 米/秒，潜行 1.32 米/秒，匍匐 1.155 米/秒 |
| 贴墙跳 | 按 3，冲向蓝墙，快到墙面或已贴住时按空格。空中按 F 抓墙，接着按 W 向上爬。斜跳时可沿墙移动 |
| 面墙接翻和坡侧攀爬 | Shift + F7 到墙前，空格后点 Q 或 E。Shift + F9 到坡侧，试 F 或空格后按 F |
| 蓝墙速降 | Shift + F11 后按 F 抓墙，按 W 上爬。松开 W，点 F 松手，下落中再点 F 抓回。空格蹬离后要先落地 |
| 下落抓墙 | Shift + 6 到蓝墙顶，Shift + 7 到白台。用 S 后退离台，松开 S 后按住 F。轻点 F 有 0.18 秒提前量。蓝墙按 W 爬，普通台沿按 F 上台 |
| 侧翻上台 | Shift + 4 / 5 对照绿台两侧，Shift + 8 / 9 / 0 对照侧向上坡、沿坡与贴墙，A 或 D 选方向，X 起翻 |
| 绿台夹缝 | 按 `Shift + [` 或 `Shift + ]`，站定后按 E。对比紧贴矮台和站在两台中间起跳。按 0 重试 |
| 低通道 | 4 号用 C 蹲行，5 号用 Z 匍匐。用 `[` 和 `]` 到外侧，试空格起跳接 F 登顶 |
| 对比身高 | 在庭院空旷处站稳，PgUp / PgDn 切换 120、135、150、165、180 厘米，Home 恢复角色原身高，T 换角色 |
| 坡面与台阶 | 按 6 走到坡中，试 Q、E。F6 沿楼梯按住 W 或跑向坡顶，最后一级可跳。F10 按住 W，落稳后按空格逐级跳上 60 厘米台阶 |
| 白阶跳上绿顶 | Shift + F10 到末级，按住 W，空格后紧接着点 Q。0 重试。对比只按空格、跳接 E 或直接按 F。F1 看接翻时机和受阻原因 |
| 贴边起翻 | Shift + F6 到楼梯侧面按 E，Shift + F8 到绿台边角按 Q。先不按方向，观察身体如何避开侧面，按 0 重试 |
| 高台抓沿 | F7 面对 1.60 米高台，原地按 Q。双手抓稳后按 F 登顶，空格或 C 松手。背对高台试 E |
| 翻越低栏 | 按 2，靠近矮栏后按 Q 越过，保持朝向按 E 返回。也可比较跑动时按 F 或空格 |
| 切换与回看 | F1 展开运动观察，F5 切换场地，0 重试庭院站点。Tab 慢放，P 暂停，逗号和句号逐帧，K 在本机留截图和最近一次起翻记录 |

按 **H** 切换提示。**Esc** 先释放鼠标，单击回到跟随视角。**试玩.cmd** 从本地训练场开始，**公司动作.cmd** 从公司片段检视进入。编辑器导入 [godot/project.godot](godot/project.godot) 后按 F5 运行，场地和角色会在运行时装配。

## 边选边看

按 **F4**。用鼠标或数字 1 至 3 选择动作搭配页，上下选行，左右换版本。按 4 控制动作单元的用途，按 5 进入子动作库。右侧用当前灰模循环预览。V 切换情景，空格暂停，P 半速，R 重播。Enter 应用，Esc 放弃本轮修改。点 **公司全套** 可恢复默认。搭配保存在本机 `user://motion_choices_v2.json`，三套角色共用。

![动作搭配的前空翻预览](docs/预览/动作搭配.png)

- **奔跑** 可选公司冲刺、跑酷、常规。F2 也能直接轮换。**前空翻** 可选公司团身、公司剪式和本地版。
- **侧空翻** 用 V 依次查看向右、向左、助跑向右、保持朝向、助跑向左。选择公司版时沿用当前快速响应设置。
- **动作衔接** 在第 2 页。公司衔接会等支撑脚进入合适的时间段，偏好按键立即响应时选即时衔接。按片段播放可看完整收势。
- **[标准动作单元](docs/标准动作单元.md)** 在第 4 页。E 切换一个用途，G 切换整行。可以只关闭前翻起跳，保留普通跳和空中接翻。看 [有向衔接实测](docs/身高实测.md#标准单元与有向衔接) 了解哪些单元已经接通。
- **[子动作库](docs/子动作实测.md)** 在第 5 页。按 B 切换前翻、原地跳和 81 段片库。上下选阶段，左右换片。站定前翻或原地跳各有 8 种序列，整套原片也计在内。移动中、片源不匹配或换段空间不足时，沿用原动作规则。
- 想逐个比较时，按 M 进检视台，按 / 搜中文或编号。例如 `043` 对应公司团身前空翻。详见 [目录](动作目录.md) 和 [机器可读索引](动作索引.json)。

## 两个库和运动框架

| 入口 | 用途 |
| --- | --- |
| [生物库](godot/library/creatures) · [体型配置](skeleton/profiles.json) · [骨架](skeleton/rig.py) | 体型、蒙皮、骨长、扩展骨、挂点和量体。每个角色都有独立的 [骨架源工程](skeleton/blend/rigs) 和 [带身体的工程](skeleton/blend/models) |
| [动作库](godot/library/motions) · [烘焙](skeleton/bake.py) · [打包](godot/library/import_motion.gd) | 18 组 168 段，含镜像、分段、过渡和组合。每个模型有适配后的 AnimationLibrary，按动作键连接，不把三个模型重复计数 |
| [运动框架](docs/运动框架.md) · [控制器](godot/player.gd) | [感知](godot/library/movement/perception.gd) 测量支撑和净空，[动作](godot/library/ref_links.gd) 选择片段与衔接，[物理](godot/library/movement/motor.gd) 执行位移并处理碰撞 |
| [骨架与服装.cmd](骨架与服装.cmd) · [样本库](catalog/README.md) | 独立的角色和生物浏览器。狐狸等非人形保留原骨架与动作，不混入人形目录 |

三套灰模的身高档是按比例缩放的试验体。胶囊、探测距离、起跳和接触计算会随体型调整。独立臂长、衣物模拟和从立绘自动生成可玩角色仍在[制作路线](docs/角色制作路线.md)里。

## 验证与重建

已在 Windows、Steam Godot 4.8、Blender 5.3.1 环境使用。单独测试动作单元只需要 Godot。完整验证与构建使用 Blender 自带的 Python，可用 `BLENDER_EXE` 指定安装位置。试玩资源已放进仓库。`build/` 与 `feedback/` 只在本机生成。

```powershell
.\tools\motion.ps1 test-regression -Rate 60
.\tools\motion.ps1 test-mountain -Family side -Body man -Cm 165 -Rate 60
.\tools\motion.ps1 test-cells
.\tools\motion.ps1 test-contacts -Rate 60
.\tools\motion.ps1 test-mountain -Station 32 -Action idle -Rate 60
.\tools\motion.ps1 test-flights -Rate 60
.\tools\motion.ps1 test-mountain -Body woman -Cm 135 -Action right -Rate 60
.\tools\motion.ps1 test-mountain -Station 21 -Body man -Cm 180 -Action sprint_xl -Rate 60
.\tools\motion.ps1 mountain-film
.\tools\motion.ps1 jumps
.\tools\motion.ps1 gaits
.\tools\motion.ps1 test
.\tools\motion.ps1 motions
.\tools\motion.ps1 actions
.\tools\motion.ps1 views
.\tools\motion.ps1 heights
.\tools\motion.ps1 sweep
.\tools\motion.ps1 terrain
```

- [本轮重构验收](docs/动作重构验收.md)列出了新旧差异、剩余的跨频率问题和复测站位。
- `test-regression` 检查侧翻选片、滚翻窗口、真实按键、镜头和转角遮挡，并跑 486 条试点输入。要对照两个版本，用 `-RunName` 分别留档，再用 [terrain_compare.py](tools/terrain_compare.py) 找第一处分歧。命令见[动作回归指南](docs/动作回归指南.md)。
- `test-cells` 检查单元属性、片段区间、F4 菜单、各个版本的实际播放和角色走过的衔接。默认 60 Hz，可用 `-Rate 30` 或 `-Rate 120` 单独复测。
- `test-mountain -TerrainSet cells -Action front -CellMask 2 -Station 8 -Body woman -Cm 135 -Rate 60` 复测上坡只换剪式中段。按[重跑说明](docs/子动作实测.md#复测)生成实测报告和查询页。`cell-film` 录制三栏对照。
- `test-contacts` 检查步速、贴墙跳接、夹缝后翻、坡侧攀爬、松手再抓，以及[台沿站稳和离台](docs/身高实测.md#站在台沿)。默认 60 Hz。选 `-Rate 120` 还会用 Blender 自带的 Python 检查实际蒙皮。
- `test-flights` 逐帧对照普通跳和接翻，测左右选择、侧翻离地时间、沿墙前后翻、平地增程、窄台和低顶。选 `-Rate 120` 时额外核对蒙皮。用 `jumps` 录制[六组同屏对照](docs/预览/跳接对照.mp4)。
- `test-mountain` 用实机控制器按键测试。`-Family side` 选中四种 X 输入，`-TerrainSet rim` 单列 32 号台沿所有操作。给 `-Action` 单测一个输入时，默认覆盖 28 个站位并逐点打印结果。抓取动作还会测两个台沿。加 `-Station` 只测一个起点。加 `-Seed 42013` 在起点附近换一步、转个角度，换种子可再测一组。两个抓取台沿保留固定站位。`-TerrainSet angles` 对照贴紧、斜对和背对墙角，`-TerrainSet variants` 把每个 F4 备选动作放到同样的 28 个站位复测。完整命令与结果在[山地实测](docs/山地实测.md#重跑)。`mountain-film` 用两个镜头录同一个角色。
- `gaits` 同步录制三条 6 秒的移动轨迹，输出到 `build/preview/gaits/motion-lab.mp4`。需要支持 libx264 的 FFmpeg。
- `test` 核验 [165 项输入摘要](assets/inputs.sha256) 和动作索引，运行控制器与蒙皮检查。日志在 `build/logs/`，逐帧结果在 `build/validation/`。结束后可在 `build/validation/height_summary.md` 查看本机的身高实测表。
- `motions` 保留现有体型，重新烘焙、验证并发布动作。改了骨架、身体部件或蒙皮时用 `build` 全量构建。两种流程都在 `build/staging/` 隔离生成，发布前检查源文件。手工雕改请另存副本。
- `actions` 把烘焙结果挂回可编辑的 Blender 副本。新克隆先运行 `motions` 生成中间文件，再运行 `actions`。三种体型的副本位于 `build/actions/`。
- `views` 生成四套三视图和带等比例底图的参考工程，位于 `build/views/`。也可双击 [三视图.cmd](三视图.cmd)。两种副本都生成后运行 `python tools/check_outputs.py` 复核。
- `heights` 用 Godot 和带 libx264 的 FFmpeg 录制五档身高的同步对照。结果在 `build/preview/heights/motion-lab.mp4`，也可以直接[看现成录像](docs/预览/身高对照.mp4)。
- `sweep` 单跑九类生成地形。用 [固定种子复现](docs/运动框架.md#重跑与定位) 一组试验。用 `terrain` 录制坡顶起跳、坡上前翻、坡边后翻、越栏折返、登阶、抓沿和落点消失，结果在 `build/preview/terrain/motion-lab.mp4`。

继续开发先看 [项目接续](docs/项目接续.md)。[原版片段与接触解算](docs/动作与验证.md) 记录本地来源与旧版对照数据。不同素材有各自的授权、署名与使用限制，发布前请查阅 [主工程鸣谢](godot/素材鸣谢.md) 和 [样本库来源](catalog/来源与验证.md)。
