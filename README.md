# REF02 · 角色与动作训练场

用同一套按键，把同一个动作交给不同身体，直接在 Godot 里试手感。主工程沿用公司版庭院、中文编号和衔接规则，演员换成三套独立绑定的成人灰模。默认白龙娘保留角和小翼，隐藏尾巴、头发和眼部装饰。

**[公司庭院](公司庭院.cmd)　[动作搭配](动作搭配.cmd)　[试玩路线](docs/明早试玩.md)　[五档身高实机对照](docs/预览/身高对照.mp4)　[身高实测表](docs/身高实测.md)　[中文动作目录](动作目录.md)　[整合与验证](docs/REF02整合.md)**

![公司庭院实机画面](docs/预览/公司庭院.png)

## 先跑一圈

Windows 上解压或克隆整个仓库，双击 **公司庭院.cmd**。第一次启动先导入资源。只试玩用 Godot 4.8 即可。启动器会查找 `GODOT_EXE`、`GODOT_BIN`、PATH 和 Steam 库。也可在仓库根目录手动运行。

```powershell
godot --headless --path godot --import
godot --path godot -- --office
```

| 想试什么 | 操作 |
| --- | --- |
| 走、跑、停 | 鼠标转镜头，WASD 移动，Alt + W 慢跑，Shift + W 冲刺。跑中松开 W，或直接反按 S |
| 前翻接跑 | 按 1，Shift + W 跑稳后按 Q。一直按住可续跑，空中松键可收步。再试前翻下落时按 V |
| 贴墙跳 | 按 3，冲向蓝墙，快到墙面或已贴住时按空格。空中按 F 抓墙，接着按 W 向上爬。斜跳时可沿墙移动 |
| 低通道 | 4 号用 C 蹲行，5 号用 Z 匍匐。用 `[` 和 `]` 到外侧，试空格起跳接 F 登顶 |
| 对比身高 | 在庭院空旷处站稳，PgUp / PgDn 切换 120、135、150、165、180 厘米，Home 恢复角色原身高，T 换角色 |
| 跨阶与登台 | 按 F10 到同一级 60 厘米台阶，按 F 比较迈步和扶沿。按 F7 到 1.60 米高台，直接够不到时可先跳再按 F |
| 切换与回看 | F5 切换庭院和本地场，0 重试庭院站点。Tab 慢放，P 暂停，逗号和句号逐帧，K 在本机留截图和动作记录 |

按 **H** 切换提示。**Esc** 先释放鼠标，单击回到跟随视角。**试玩.cmd** 从本地训练场开始，**公司动作.cmd** 从公司片段检视进入。编辑器导入 [godot/project.godot](godot/project.godot) 后按 F5 运行，场地和角色会在运行时装配。

## 边选边看

按 **F4**，用鼠标或数字 1、2、3 换页，上下选行，左右换版本。右侧用当前灰模循环预览。V 切换情景，空格暂停，P 半速，R 重播。Enter 应用，Esc 放弃本轮修改。点 **公司全套** 可恢复默认。搭配保存在本机 `user://motion_choices_v2.json`，三套角色共用。

![动作搭配的前空翻预览](docs/预览/动作搭配.png)

- **奔跑** 可选公司冲刺、跑酷、常规。F2 也能直接轮换。**前空翻** 可选公司团身、公司剪式和本地版。
- **动作衔接** 在第 2 页。公司衔接会等支撑脚进入合适的时间段，偏好按键立即响应时选即时衔接。按片段播放可看完整收势。
- 想逐个比较时，按 M 进检视台，按 / 搜中文或编号。例如 `043` 对应公司团身前空翻。详见 [目录](动作目录.md) 和 [机器可读索引](动作索引.json)。

## 两个库与一个控制器

| 入口 | 用途 |
| --- | --- |
| [生物库](godot/library/creatures) · [体型配置](skeleton/profiles.json) · [骨架](skeleton/rig.py) | 体型、蒙皮、骨长、扩展骨、挂点和量体。每个角色都有独立的 [骨架源工程](skeleton/blend/rigs) 和 [带身体的工程](skeleton/blend/models) |
| [动作库](godot/library/motions) · [烘焙](skeleton/bake.py) · [打包](godot/library/import_motion.gd) | 18 组 168 段，含镜像、分段、过渡和组合。每个模型有适配后的 AnimationLibrary，按动作键连接，不把三个模型重复计数 |
| [控制器](godot/player.gd) · [衔接](godot/library/ref_links.gd) · [地形](godot/traversal.gd) | 输入、支撑脚、预输入、落脚、净空及水平碰撞。原版窗口和地形数据在 [links](godot/library/links) |
| [骨架与服装.cmd](骨架与服装.cmd) · [样本库](catalog/README.md) | 独立的角色和生物浏览器。狐狸等非人形保留原骨架与动作，不混入人形目录 |

三套灰模的身高档是按比例缩放的试验体。胶囊、探测距离、起跳和接触计算会随体型调整。独立臂长、衣物模拟和从立绘自动生成可玩角色仍在[制作路线](docs/角色制作路线.md)里。

## 验证与重建

已在 Windows、Steam Godot 4.8、Blender 5.3.1 环境使用。验证与构建使用 Blender 自带的 Python，可用 `BLENDER_EXE` 指定安装位置。试玩资源已放进仓库。`build/` 与 `feedback/` 只在本机生成。

```powershell
.\tools\motion.ps1 test
.\tools\motion.ps1 motions
.\tools\motion.ps1 actions
.\tools\motion.ps1 views
.\tools\motion.ps1 heights
```

- `test` 核验 [165 项输入摘要](assets/inputs.sha256) 和动作索引，运行控制器与蒙皮检查。日志在 `build/logs/`，逐帧结果在 `build/validation/`。结束后可在 `build/validation/height_summary.md` 查看本机的身高实测表。
- `motions` 保留现有体型，重新烘焙、验证并发布动作。改了骨架、身体部件或蒙皮时用 `build` 全量构建。两种流程都在 `build/staging/` 隔离生成，发布前检查源文件。手工雕改请另存副本。
- `actions` 把烘焙结果挂回可编辑的 Blender 副本。新克隆先运行 `motions` 生成中间文件，再运行 `actions`。三种体型的副本位于 `build/actions/`。
- `views` 生成四套三视图和带等比例底图的参考工程，位于 `build/views/`。也可双击 [三视图.cmd](三视图.cmd)。两种副本都生成后运行 `python tools/check_outputs.py` 复核。
- `heights` 用 Godot 和带 libx264 的 FFmpeg 录制五档身高的同步对照。结果在 `build/preview/heights/motion-lab.mp4`，也可以直接[看现成录像](docs/预览/身高对照.mp4)。

继续开发先看 [项目接续](docs/项目接续.md)。[原版片段与接触解算](docs/动作与验证.md) 记录本地来源与旧版对照数据。不同素材有各自的授权、署名与使用限制，发布前请查阅 [主工程鸣谢](godot/素材鸣谢.md) 和 [样本库来源](catalog/来源与验证.md)。
