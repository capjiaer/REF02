# 骨架与服装样本库

双击项目根目录的 [骨架与服装.cmd](../骨架与服装.cmd) 打开独立的 Godot 预览。也可以用 Godot 打开 [viewer/project.godot](viewer/project.godot) 后按 F5。模型在运行时从旁边的 [models](models) 加载，首次切换人形需要解码两套服装的贴图。

**建议先这样看**　选女性人形，按 T 换游侠装，按空格暂停。把下装改成平民款，转到背面看腰线。打开骨架后切换男女，观察同一个动作进度下肩膀和手腕的位置。

![预览中的女性游侠和骨架](preview/viewer.png)

| 操作 | 效果 |
| --- | --- |
| 左侧列表、↑ ↓ | 选择样本。两个人形之间会保留动作和播放进度 |
| T、切换整套 | 在两套服装间切换 |
| 上装、下装 | 各有平民和游侠两款。衣袖跟随上装，靴子跟随下装 |
| 兜帽、肩甲 | 选择游侠上装后可单独开关。戴兜帽时自动隐藏发型 |
| 空格、时间条、Tab | 播放或暂停，拖动查看姿势，切换 0.35 倍速 |
| ← →、动作下拉框 | 切换人形或赤狐的动作。其余生物各有一段示例 |
| B、R | 显示或隐藏骨架，复位视角 |
| 左键拖动、右键拖动、滚轮 | 旋转、平移、缩放 |
| 查看 Blender 文件、Esc | 定位当前样件的源工程，退出预览 |

## 人形

![男女两种体型的平民和游侠套装](preview/outfits.png)

| 体型 | 可编辑工程 | 可单独使用的 GLB |
| --- | --- | --- |
| 男 | [male.blend](blend/male.blend) | [平民](models/male-peasant.glb) · [游侠](models/male-ranger.glb) |
| 女 | [female.blend](blend/female.blend) | [平民](models/female-peasant.glb) · [游侠](models/female-ranger.glb) |

两套人形有各自的骨长和蒙皮，共用 65 个骨名和相同的父子关系。四个 GLB 各带重定向后的 15 段动作。预览中上下装可以混搭，两种体型合计 8 种基础组合，不含配饰的变化。四个 GLB 保存的是整套搭配。

在 Blender 的大纲视图中保留 **01 Shared**，把 **02 Peasant + hair** 和 **03 Ranger + hood** 两个集合的勾选状态互换。默认用行走动作，其他动作可以在动作编辑器里选择。工程使用 [outfits](sources/outfits) 中的共享贴图，移动时请保留目录结构。GLB 已内嵌贴图，可单独复制。

## 其他生物

![九种生物的实机渲染](preview/creatures.png)

| 样本 | Blender 骨骼总数 | 导出骨数 | 工程和示例动作 |
| --- | ---: | ---: | --- |
| 赤狐 · REF | 24 | 24 | [工程](blend/ref02_fox.blend) · [观察、行走和奔跑](models/ref02_fox.glb) |
| 狐狸 | 115 | 53 | [工程](blend/fox.blend) · [行走](models/fox.glb) |
| 马 | 66 | 56 | [工程](blend/horse.blend) · [小跑](models/horse.glb) |
| 鬣蜥 | 108 | 49 | [工程](blend/iguana.blend) · [行走](models/iguana.glb) |
| 鸟 | 114 | 55 | [工程](blend/bird.blend) · [扇翅](models/bird.glb) |
| 飞龙 | 165 | 99 | [工程](blend/dragon.blend) · [振翅飞行](models/dragon.glb) |
| 巨兽 | 124 | 58 | [工程](blend/kaiju.blend) · [行走](models/kaiju.glb) |
| 鲨鱼 | 33 | 33 | [工程](blend/shark.blend) · [水平游动](models/shark.glb) |
| 蛇 | 38 | 28 | [工程](blend/snake.blend) · [侧向蜿蜒](models/snake.glb) |
| 蜘蛛 | 75 | 56 | [工程](blend/spider.blend) · [行走](models/spider.glb) |

上图展示原有九种生物。选列表末尾的「赤狐 · REF」，用左右键切换公司版的三段动作。它与上方的 Mesh2Motion 狐狸各用自己的骨架。Blender 统计包括控制骨和辅助骨，导出时只取形变骨。预览对不同物种分别取景，不能用图片比较实际体长。

## 使用边界

这批模型用于检查骨架、服装和动作。奇幻装与发型都是样例，角色设定和美术方向待定。衣服带有必要的手臂、手等身体区域，头部独立。直接叠一层完整身体容易穿模。两个版型按各自的比例制作，暂时没有自动量体、布料模拟或独立的裙摆骨链。

预览播放原地动作，没有连接训练场控制器、碰撞和墙体。蹬地、翻越和攀墙时可能看到脚底悬空或手掌缺少支撑。进入游戏前要按体型校准手脚接触，尤其是攀墙动作。原训练场的入口仍是 [试玩.cmd](../试玩.cmd)。

[资产来源、适配方法、实测范围与复现命令](来源与验证.md)
