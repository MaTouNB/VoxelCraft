# VoxelCraft 项目交接文档

> macOS 原生 Minecraft 式体素沙盒游戏。纯 Swift + Metal，**零第三方依赖、零资源文件**——纹理、图标、音效、App 图标全部由代码程序化生成。
> 本文档面向接手维护/开发的工程师，覆盖构建、架构、核心算法、数据表与扩展指南。
> 日常开发速查请看 [CLAUDE.md](CLAUDE.md)。

---

## 一、项目概览

| 项 | 值 |
|---|---|
| 平台 | macOS 13+（Apple Silicon / Intel 均可） |
| 语言 | Swift 5.9（Swift Package Manager，单 executable target） |
| 渲染 | Metal（着色器以字符串内嵌在 `Renderer.swift`，运行时编译） |
| UI | AppKit 直绘（NSView `draw(_:)`），**不是 SwiftUI** |
| 音频 | AVAudioEngine，全部实时合成的 PCM buffer |
| 依赖 | 仅系统框架：AppKit / MetalKit / AVFoundation / simd |
| 代码量 | 8 个源文件，约 5,600 行 |
| 存档 | 单文件 JSON：`~/Library/Application Support/VoxelCraft/world.json` |

已实现的玩法（对齐 Minecraft 核心循环）：

- 无限地形流式生成（生物群系、洞穴、矿石、树/仙人掌、海洋）
- 昼夜循环（10 分钟/天）、天气（雨/雪、暴风天空）、星空/日月
- 生存模式：生命、**饥饿系统**（活动消耗/食物补饥饿/满饥饿回血/饥饿掉血/低饥饿禁疾跑）、氧气/溺水、摔落伤害、死亡/重生、床设置出生点
- 挖掘/放置、镐等级门控掉落、工具耐久、合成（含工作台配方）、箱子、熔炉冶炼、**梯子攀爬**、树叶掉苹果
- 生物：猪/羊/牛（被动）、僵尸/骷髅/苦力怕（夜间敌对）、TNT、弓箭
- 创造模式：飞行、即时破坏、无限物品

---

## 二、构建、运行与测试

```bash
swift build                        # 调试构建
.build/debug/VoxelCraft            # 运行（窗口游戏）
.build/debug/VoxelCraft --selftest # 无头自测：56 项断言，改核心逻辑后必跑
.build/debug/VoxelCraft --icon out.png  # 导出 1024px 草方块图标（打包脚本内部用）
swift build -c release             # 发布构建
./package.sh                       # release + 打包 VoxelCraft.app（含图标、ad-hoc 签名）
```

- **没有 XCTest**。测试就是 `--selftest`（[SelfTest.swift](Sources/VoxelCraft/SelfTest.swift) 的 `runSelfTests()`），进程退出码 0/1，可直接接 CI。
- `package.sh` 的图标由游戏自身 `--icon` 渲染 → `sips` 缩放 → `iconutil` 合成 `.icns`，无需任何美术资源。
- 构建产物 `.build/`、`VoxelCraft.app/` 已被 `.gitignore` 排除。

---

## 三、目录结构

```
VoxelCraft/
├── Package.swift              # SPM 清单（macOS 13+，单 executableTarget）
├── package.sh                 # 打包 .app 脚本
├── CLAUDE.md                  # AI 协作/开发速查
├── README.md                  # 本文档
└── Sources/VoxelCraft/
    ├── main.swift             # App 启动、窗口、UI 状态机、输入、HUD/菜单绘制
    ├── Game.swift             # 玩家与游戏逻辑中枢（物理/交互/合成/熔炉/存档）
    ├── World.swift            # 分块世界：地形生成、光照、网格、射线
    ├── Blocks.swift           # 全部静态数据表 + 程序化纹理图集
    ├── Renderer.swift         # Metal 渲染器 + 内嵌着色器
    ├── Entities.swift         # 实体系统：AI、物理、爆炸、粒子、实体网格
    ├── Audio.swift            # 程序化合成音效引擎
    └── SelfTest.swift         # --selftest 断言集
```

模块依赖关系（自上而下单向）：

```
main.swift ──► Renderer ──► Game ──► World ──► Blocks
    │             │           ├────► EntityManager (Entities)
    │             │           └────► SoundEngine  (Audio)
    └── HUD/Overlay 直接读 Game 状态绘制
```

---

## 四、总体架构与帧循环

**一切由 MTKView 的每帧回调驱动，单线程（主线程），没有独立的游戏逻辑线程。**

```
MTKView 每帧 (60fps)
  └─ Renderer.draw(in:)
       ├─ game.tick(dt)                  # dt 上限 0.05s，防跳帧穿模
       │    ├─ world.streamStep(...)     # 每帧最多生成 1 个新 chunk
       │    ├─ 自动存档（90s 一次）/ 远处 chunk 卸载（keepRadius 10）
       │    ├─ onFrame?()                # 回调 → GameViewController.frameTick()
       │    │                            #   刷 HUD、弹 chest/furnace/死亡界面
       │    ├─ [仅 captured 且未死亡时] ↓  # 暂停 = 整个模拟停摆
       │    ├─ 昼夜推进、天气、mobs.tick、tickFurnaces
       │    ├─ physics(dt)               # 玩家移动/碰撞/落地伤害
       │    ├─ interact(dt)              # 挖掘/放置/攻击/弓
       │    └─ survivalTick(dt)          # 氧气/溺水/回血
       ├─ rebuildReadyMeshes(limit: 3)   # 每帧最多重建 3 个 chunk 网格（按离玩家距离排序）
       └─ Metal 编码，渲染顺序（重要）：
            天空穹顶(全屏三角,depthAlways) → 不透明方块 → 实体+粒子
            → 挖掘裂纹叠加 → 选中线框 → 水(按 chunk 距离从远到近)
            → 云层 → 手持物品(第二个 render pass，清空深度)
```

**UI 状态机**（`GameViewController.setState`，7 态）：
`menu / playing / paused / inventory / chest / furnace / dead`

- 进入 `playing`：`CGAssociateMouseAndMouseCursorPosition(0)` + 隐藏光标 = 鼠标捕获；离开时反向恢复并清空按键/鼠标状态（防"粘键"）。
- 窗口失焦（`didResignKeyNotification`）自动暂停。
- 游戏逻辑想弹 UI 时不直接碰视图，而是设 `game.pendingUI`（chest/furnace/crafting），由 `frameTick()` 消费——**逻辑层与 UI 层的唯一通信通道**。

视图层级（同一窗口三层叠放）：

| 层 | 类 | 职责 | 交互 |
|---|---|---|---|
| 底 | `GameView: MTKView` | Metal 3D 画面 + 键鼠事件入口 | 捕获模式下接收全部输入 |
| 中 | `HUDView` | 准星、快捷栏、血/氧、耐久条、toast、F3 调试 | `hitTest` 返回 nil，纯显示 |
| 顶 | `OverlayView` | 菜单/背包/箱子/熔炉/死亡界面 | 按钮 = 绘制时记录 `(NSRect, closure)`，mouseDown 命中执行 |

---

## 五、模块详解

### 5.1 Blocks.swift — 数据即代码

所有游戏内容的"数据库"，改玩法数值基本只动这个文件。

**ID 规则（全项目最重要的约定）**：方块和物品共用 `UInt8` ID 空间——

- 方块：`0..28`（`AIR=0` … `FURNACE_LIT=27`、`LADDER=28`），`BLOCK_COUNT = 29`。`BLOCKS` 数组按 ID 顺序索引，**顺序 = ID，不能乱**。
- 物品：从 `200` 起（`PORKCHOP=200`、镐 `210..213`、剑 `214..217`、`BOW=219`、`APPLE=220` 等），查 `ITEMS: [UInt8: ItemInfo]` 字典。
- ⚠️ **ID 会被序列化进存档**（背包、快捷栏、方块编辑、箱子内容全是裸 ID）。已发布的 ID 值不可更改，只能追加新值，否则旧档物品会错乱。

关键表：

| 表 | 内容 |
|---|---|
| `BLOCKS: [BlockInfo]` | 每方块：名字、顶/侧/底纹理、硬度(秒,负=不可破坏)、透光度 opacity、发光 emission、碰撞 solid、cube/十字模型、liquid、音效材质、drops（255=掉自身，0=不掉） |
| `ITEMS` | 食物值 food（补饥饿；创造模式直接回血）、镐等级 tier(1-4)、剑伤害 damage、耐久 durability |
| `RECIPES` | 19 个配方：产出/数量/材料/是否需要工作台 |
| `SMELTS` + `fuelSeconds()` | 冶炼映射（铁矿→铁锭、沙→玻璃、圆石→石头、生肉→熟肉），燃料时长（煤 40s、木 7.5s、棍 2.5s），`SMELT_TIME = 5s` |
| `pickRequirement()` | 掉落的镐等级门槛：石系=1、铁矿=2、金/钻矿=3、其他=0 |
| `PALETTE` / `DEFAULT_HOTBAR` | 背包界面方块排序 / 初始快捷栏 |

**程序化纹理**：256×256 RGBA 图集 = 16×16 个 tile，每 tile 16×16 像素。`texPixel(tile, x, y)` 是一个大 switch，逐像素生成（草皮噪点、砖缝、矿石斑点、生物脸……）；确定性哈希 `th(x,y,salt)` 保证每次启动纹理一致。`buildAtlasRGBA()` 汇总生成（现用到 tile 82 `T_APPLE`）；tile 24-33 是 10 级挖掘裂纹（随机游走算法画裂缝）。`blockIconRGBA()` 用仿射逆变换把 tile 渲染成 32×32 等距立方体图标（HUD/背包用）。

### 5.2 World.swift — 世界、光照、网格

**常量**：`CHUNK=16`（水平尺寸）、`WORLD_H=80`（高度）、`SEA_LEVEL=30`。

**存储**：`Chunk` 持有三个平铺数组 `blocks / sky / blk`（各 16×16×80 字节），线性索引 `lidx(x,y,z) = (y<<8)|(z<<4)|x`。`World.chunks: [ChunkPos: Chunk]` + 一格 chunk 查询缓存。
⚠️ **未生成的 chunk 读作 STONE**（哨兵值，防止渗光/掉虚空）；`y<0` 读作 BEDROCK，`y>=80` 读作 AIR。

**地形生成** `generateChunk`（确定性，同 seed 必同世界，selftest 有断言）：

1. 高度场：`16 + 大陆噪声*26 + 丘陵*9 + 山峰(pow放大,最高+100)`，钳到 `[2, 72]`
2. 生物群系（由高度+温度+森林密度导出，无显式存储）：Ocean(h≤30) / Snowy Peaks(h≥56) / Desert(温度>0.68) / Snowy Plains(<0.25) / Forest(森林度>0.5) / Plains
3. 表层：沙漠与海滩铺沙，雪地/高山铺雪，普通铺草+泥土
4. 洞穴：双 3D 噪声交叉带 = 意面隧道；y<26 另有大洞窟；表层留 3~6 格"密封顶"防漏
5. 矿石（越深越贵）：钻石 y<14 (0.3%)、金 y<20 (0.4%)、铁 y<34 (0.8%)、煤 y<50 (1.1%)
6. 基岩 y=0（y=1 随机 50%）；水填到海平面
7. 树/仙人掌：扫描周边 3 格 margin，保证跨 chunk 的树两边生成一致
8. **最后重放 `edits`**（玩家改动），这就是编辑持久化的机制

**玩家编辑**：`editBlock` = 写方块 + 记入 `edits[ChunkPos][线性索引]` + 半径 1 重算光照 + 标脏网格（边界方块连带邻 chunk）。爆炸走 `editBlocks` 批量版（一次 relight 半径 2）。

**光照（本项目最精巧的部分）**：双通道 0-15——`sky`（天光，受昼夜系数缩放）+ `blk`（方块光：火把 14、萤石 15、点燃熔炉 13）。`relight(center:radius:)` 对区域全量重算：

1. 每列从顶往下投天光（遇不透明按 opacity 衰减），收集种子
2. 清空方块光，收集发光体种子
3. **区域边界外一圈**的已加载 chunk 光值也作为种子（防止区域接缝出现光断层）
4. BFS 泛洪：节点打包成 Int64（`light(5)|y(7)|z(21)|x(21)`，坐标偏移 2^20 支持 ±100 万格——selftest 专门测了 x=5000 处火把）；天光垂直向下且 opacity=0 时不衰减（阳光直射）
5. 返回光值有变化的 chunk 集合（外扩一圈，因为网格采样邻居光照）

**网格构建** `buildMesh`：要求 3×3 邻域全部生成完（`meshReady`）。逐方块逐面剔除（被不透明方块贴住的面不发射；水/玻璃/树叶同类相邻也剔除）。顶点带**逐角环境光遮蔽**（AO，采样面外 4 邻格，`AO_LEVEL` 四档）+ 天光/方块光双值；四边形按 AO 对角差选择三角剖分方向（防 AO 接缝伪影）。产出交错顶点流：**不透明 7 float/顶点**（pos3+uv2+sky+blk）、**水 8 float**（多一个 wave 分量，岸边水面下沉 0.12 并在着色器里做正弦波动）。火把走 `emitCross` 十字双面片。

**射线** `raycast`：标准 DDA 步进，最多 120 步，水视为透明；返回命中方块坐标 + 相邻放置格坐标。

**流式加载**：`streamStep`（每帧 1 个 chunk 预算，按环形距离由近及远，生成半径 7）+ `unloadFar`（保留半径 10，约每 5 秒扫一次）。

### 5.3 Game.swift — 玩家与逻辑中枢

**物理**：AABB 玩家（高 1.8、半宽 0.3、眼高 1.62），逐轴移动+碰撞（`collide` 对每轴独立求解贴墙值）。重力 -32、跳跃初速 9；速度：走 4.32 / 冲刺 5.6 / 潜行 1.31 / 飞行 10.9(冲刺×1.8) / 游泳 2.2。潜行有**边缘保护**（悬空则回退该轴，MC 同款）。摔落伤害 = 下落高度 - 3.2；y<-20 虚空即死。水中浮力/下潜由目标速度插值实现。垂直运动四种模式互斥，优先级 **飞行 > 水中 > 梯子 > 重力**：身体（y+0.2 或 y+1.0 处）在 `LADDER` 格内即进入攀爬——Space 上爬 3.6、Shift 悬停、默认缓降 2.2，并持续重置坠落峰值（梯子上不吃摔落伤害）。

**饥饿系统**（仅生存模式）：`hunger` 0-20，HUD 右侧鸡腿条与左侧红心对称。`exert(amount)` 累积 `exhaustion`，每满 4 点扣 1 饥饿。消耗源：冲刺移动 0.6/s、行走 0.08/s、跳跃 0.2/次、破坏方块 0.05/块、攻击 0.3/次、自然回血 1.5/HP。规则（`survivalTick`）：饥饿 ≥18 且脱战 5s → 每 2s 回 1 HP（消耗饥饿）；饥饿 =0 → 每 4s 扣 1 HP **但最低到 1 不饿死**；饥饿 ≤6 → 强制取消冲刺。`eatHeld`：生存吃食物补饥饿不补血（创造模式保留旧行为直接回血）。存档字段 `hunger: Double?`，旧档默认 20。

**输入**（macOS 虚拟键码在 `KC`）：WASD 移动、双击 W 或 Ctrl+W 冲刺、Space 跳/双击切飞行(创造)、Shift 潜行/飞行下降、F 切飞行、1-9/滚轮选栏、E 背包、F3 调试、Esc 暂停；左键挖/攻击、右键放置/交互/拉弓、中键取方块。

**挖掘/放置** `interact(dt)`：

- 攻击优先于挖掘：视线命中生物（`entityOnRay`，AABB slab test + 方块遮挡采样）则挥击（0.3s CD，伤害=剑值或空手 2，带击退）
- 生存挖掘：按住累积 `miningProgress`，达到 `hardness / miningMultiplier` 才破坏；镐加速石系方块 [1,2,3,5,8]×；裂纹阶段 = 进度/硬度×10
- 掉落门控：`pickRequirement` 不满足则**什么都不掉**（但方块仍消失）；树叶破坏时 12% 概率掉苹果（`performBreak` 特判）
- 破坏连带：上方火把弹出、箱子/熔炉溢出内容物（`spillStorage`，上限 40 个掉落实体防雪崩）
- 放置约束（`tryPlace`）：不与玩家相交、火把需下方实心、**梯子需至少一个水平相邻实心方块**（`hasSideSupport`）
- 右键分派（非潜行时优先交互）：TNT 点燃→箱子/熔炉/工作台弹 UI→床设出生点(夜间跳到早晨)→否则放方块；手持食物则进食。潜行+右键强制放方块（MC 行为）
- 弓：右键蓄力（`bowCharge` 0→1），松开发射（速度 8+18×蓄力、伤害 2+5×蓄力），消耗 1 箭+1 耐久；蓄力时 FOV 收窄做瞄准感

**工具耐久**：`toolWear[id]` 只记"当前那把"的磨损；耗尽时 `inv[id] -= 1`、归零重计。⚠️ 已知简化：同类工具共享一个磨损计数，不是每把独立。

**合成**：`canCraft`（材料够 + 需要时 3×3×4 范围内有工作台）→ `craft` 扣料加产物，自动塞进快捷栏空位。创造模式禁用合成。

**熔炉** `tickFurnaces`：每台 `FurnaceState`（输入/燃料/输出三槽 + progress + burnLeft）。烧完一个燃料点燃 `burnLeft`，进度满 `SMELT_TIME` 产出一个；burnLeft>0 时把世界方块换成 `FURNACE_LIT`（发光 13），熄灭换回来——光照自动跟随。⚠️ 熔炉只在游戏进行中 tick，**暂停/菜单期间不冶炼**（整个模拟都停）。

**生存数值**：HP 20；水下憋气 15 秒后每秒 -2；自然回血见上文饥饿系统（需饥饿 ≥18）；受击红屏 `flash` + 击退。

**存档**（详见第七节）：90 秒自动存 + 退出/暂停菜单手动存 + `applicationWillTerminate` 兜底。

### 5.4 Entities.swift — 实体与 AI

`Entity` 是统一类（枚举 `kind` 区分 9 种），AABB 物理与玩家同构（逐轴碰撞、`hitWall`/`onGround` 标记）。`EntityManager.tick` 每帧：逐实体 AI → 通用重力/水浮/阻力 → 移动 → 延迟执行爆炸队列 → 黎明清场（敌对怪冒烟消失）→ 距离 80 外despawn / 掉落物 300s 过期 → 出生控制 → 粒子推进。

| 实体 | HP | 行为要点 | 死亡掉落 |
|---|---|---|---|
| 猪/羊/牛 | 10/8/12 | 随机漫游；被打后朝击退方向逃 5s；靠近玩家时叫声按距离衰减 | 猪排/羊毛/生牛肉 ×1-2 |
| 僵尸 | 20 | 18 格内追击，1.6 格内近战 3 伤（1.1s CD） | 无 |
| 骷髅 | 16 | **风筝 AI**：<7 格后撤、>11 格接近、中间站桩；2.2s CD 射箭（带距离抛物线补偿） | 箭×1-3，10% 弓 |
| 苦力怕 | 20 | 3.2 格内点燃 1.5s 引信（玩家跑出 7 格则取消）；爆炸 r3.2、伤害 16 | 无 |
| TNT | - | 引信 4s（被炸到会连锁点燃，随机短引信）；爆炸 r4.0、伤害 20 | - |
| 掉落物 | - | 2.6 格内磁吸、1.1 格拾取；旋转+浮动动画 | - |
| 箭 | =伤害值 | 命中方块后玩家箭掉回箭物品；骷髅箭只出粒子 | - |

**爆炸** `explode`：球形破坏（边缘 45% 羽化），跳过水/基岩；被炸容器同样 spill；30% 概率掉方块；对所有实体+玩家按距离线性衰减伤害+击退。⚠️ 爆炸必须经 `requestExplosion` 入队、tick 尾部统一执行——**在实体遍历中途直接爆会变异数组**。

**出生控制**（每秒一次）：被动怪白天草/雪地上限 8 只（24-56 格环带）；敌对怪夜间上限 10 只（僵尸 45%/骷髅 25%/苦力怕 30%）。

**渲染**：实体没有独立管线——`renderVerts` 把所有实体（`Box` 组合体模型：身/头/四腿，腿带 `walkPhase` 摆动，头有 faceTile 脸贴图）和粒子（相机朝向公告牌；雨滴垂直拉长）拼成与方块相同的 7-float 顶点流，共用世界管线一次画完。苦力怕点燃时闪白+膨胀，受击闪白 = 光照值直接置 1。

### 5.5 Renderer.swift — Metal 渲染

- 6 条管线：`vWorld/fWorld`（不透明+镂空，alpha<0.5 discard）、`vWater/fWater`（半透明混合+顶点波动）、`vCrack/fCrack`（裂纹叠加）、`vLine`（选框线）、`vCloud`（云）、`vSky/fSky`（全屏三角天空：昼夜渐变、太阳/月亮光斑、暴雨灰化、星星哈希闪烁）
- 光照合成在片元里：`l = max(天光×昼夜系数, 方块光)`，再 gamma 弯曲——**夜晚变暗不重算光照数据，只是天光系数变小**，这是昼夜平滑过渡零成本的关键
- 雾：按距相机距离混向地平线色；水下切换蓝雾+近距离；冲刺 FOV 1.32、拉弓收窄（平滑插值）
- 粗视锥剔除 `visible()`：仅水平面点积测试 + 距离带
- 手持物品是**第二个 render pass**（loadAction .load + 清深度），带挥动/走路摆动动画矩阵
- chunk 网格 GPU buffer 缓存于 `meshes`，脏表每帧最多重建 3 个、按离玩家距离优先；实体顶点每帧新建 buffer（量小，可接受）

### 5.6 Audio.swift — 程序化音效

全部声音在 init 时合成为 44.1kHz 单声道 PCM buffer（每种 3 个随机变体），经 10 个 `AVAudioPlayerNode` 轮转池播放。核心是 `renderBurst`：白噪声过一阶低通（可扫频）+ 指数衰减包络 + 可选低频正弦"闷响"/玻璃泛音——7 种材质的挖/放/踩全是同一 spec 的参数变体。另有专用合成器：受伤下滑音、拾取上滑 blip、猪哼/羊咩(颤音)/牛哞/僵尸呻吟(低频摆动)/骨架咔嗒(4连击)/弓弦/苦力怕嘶嘶(上升噪声)/爆炸(扫频噪声+55Hz 次低音)/进食(3连闷响)、2 秒无缝循环雨声。
**无声卡/无头环境下引擎置 nil，所有播放调用静默跳过**——selftest 能在 CI 跑就靠这个。

### 5.7 main.swift — 壳与 UI

程序入口（顶层代码直接 `app.run()`）。`--selftest` 和 `--icon` 两个 CLI 分支在最前面短路。其余见第四节状态机;绘制风格是"立即模式"：每帧重画全部 HUD/菜单，按钮矩形+闭包现场注册，没有任何持久控件树。菜单里能存档、切生存/创造、看键位表。

---

## 六、核心规则速查

**合成配方**（× 后为产量；⊠ = 需要工作台）：

| 产物 | 材料 | | 产物 | 材料 |
|---|---|---|---|---|
| 木板×4 | 原木×1 | | 各级镐 ⊠ | 材料×3 + 棍×2 |
| 木棍×4 | 木板×2 | | 各级剑 ⊠ | 材料×2 + 棍×1 |
| 火把×4 | 煤×1 + 棍×1 | | 箱子 ⊠ | 木板×8 |
| 工作台 | 木板×4 | | 熔炉 ⊠ | 圆石×8 |
| 箭×4 | 棍×1 + 圆石×1 | | 床 ⊠ | 羊毛×3 + 木板×3 |
| 梯子×3 ⊠ | 棍×7 | | TNT ⊠ | 沙×4 + 煤×5 |
| | | | 弓 ⊠ | 棍×3 + 羊毛×3 |

**冶炼**（5 秒/个）：铁矿→铁锭、金矿→金锭、沙→玻璃、圆石→石头、生猪排→熟猪排(+8)、生牛肉→牛排(+8)。燃料：煤 40s / 原木・木板 7.5s / 棍 2.5s。

**食物**（补饥饿点数）：苹果 +4（树叶 12% 掉落）、生猪排/生牛肉 +3、熟猪排/牛排 +8。

**工具**：镐挖石系加速 ×2/3/5/8（木/石/铁/钻），耐久 60/130/250/1500；剑伤害 4/5/6/7（空手 2）；弓耐久 120。

**时间**：一天 600 秒，`dayTime` 0-1（0.25 日出、0.75 日落）；夜间刷敌对怪，黎明敌对怪自动消失；床：任意时刻设出生点，夜间可睡到早晨。

---

## 七、存档格式

路径 `~/Library/Application Support/VoxelCraft/world.json`（测试可用 `Game.savePathOverride` 重定向）。原子写入。`SaveData` Codable 字段：

| 字段 | 内容 |
|---|---|
| `seed` | 世界种子（地形可完全重生成，**不存原始地形**） |
| `edits` | `"chunkX,chunkZ" → { "线性索引" → 方块ID }`——只存玩家改动的方块 |
| `px/py/pz/yaw/pitch/hp/fly/creative/dayTime` | 玩家与世界状态 |
| `hotbar/selSlot/inv/toolWear` | 物品栏（全是裸 UInt8 ID） |
| `hunger` | 饥饿值 0-20（Optional，旧档默认 20） |
| `chests` | `"x,y,z" → {ID→数量}` |
| `furnaces` | `"x,y,z" → FurnaceState` |
| `entities` | 存活实体（kind 序号硬编码 0-6，TNT/箭不存） |
| `bedSpawn` | 床出生点 [x, z] |

**向后兼容惯例**：后加的字段全部声明为 Optional（`entities?`、`chests?`……），旧档解码不炸。**新增字段请沿用此惯例；`SavedEntity.kind` 的序号映射（save/init 两处 switch）不可重排。**

---

## 八、常见扩展任务指南

### 8.1 新增一种方块（以"金块"为例）

1. `Blocks.swift`：加 `let GOLD_BLOCK: UInt8 = 29`，`BLOCK_COUNT` 改 30
2. 选一个空闲 tile 号（现用到 82，`T_GOLD_BLOCK = 83`），在 `texPixel` 加绘制分支
   - ⚠️ 若新 tile 号超出 `buildAtlasRGBA()` 的遍历范围（现为 `0...T_GLOW` ∪ `T_TNT_SIDE...T_APPLE`），要扩这个范围
3. `BLOCKS` 数组**末尾**追加 `blk(...)`（硬度/透光/发光/材质/掉落）
4. 加进 `PALETTE`（背包可选）；需要合成就加 `RECIPES`；需要镐门槛改 `pickRequirement`
5. 特殊行为按需挂接：放置约束在 `Game.tryPlace`（参考梯子 `hasSideSupport`）、右键交互在 `interactPlace`、特殊物理在 `physics`（参考梯子攀爬分支）
6. 跑 `--selftest`，进游戏放一个看纹理/光照/挖掘

> 现成范例：**梯子**（`LADDER=28`）完整走过 1-6 全流程——数据表、十字纹理、配方、放置约束、攀爬物理、自测断言，各挂接点直接搜 `LADDER` 就能找齐。

### 8.2 新增一种物品

`Blocks.swift` 加 ID 常量（200+ 段，避开已用号）+ tile + `ITEMS` 词条（food/tier/damage/durability 按需），加配方或掉落来源。物品图标自动走 `blockIconRGBA` 的平面分支，无需额外处理。

### 8.3 新增一种生物

1. `Entities.swift`：`EntityKind` 加 case；`Entity.init` 加尺寸/HP；写 `tickXxx` AI（可套用 `wanderTick`+`steer` 骨架）；`model(for:)` 加 Box 组合体；`kill` 加掉落；`spawnControl` 加刷新规则
2. `Blocks.swift` 加皮肤 tile（身体 + faceTile 脸）
3. **存档**：`Game.save()` 与 `init` 的 kind 映射两处 switch 都要加（追加序号，别插队）
4. 需要叫声则在 `Audio.swift` 照 `oink` 模式加合成器 + buffer 池
5. selftest 加"落地不穿模、存档往返"断言（照 pig/skeleton 的样例）

### 8.4 新增音效 / 配方 / 冶炼

- 音效：`Audio.swift` 加 buffer 数组 + `synthesizeAllBuffers` 里合成 + 公开一个播放方法，调用点随处 `game.sounds.xxx()`
- 配方：`RECIPES` 追加一行即可，背包界面自动列出
- 冶炼：`SMELTS` 加映射；新燃料改 `fuelSeconds`

---

## 九、测试与验证

`--selftest`（56 项）覆盖：地形确定性、光照传播/移除/远坐标 BFS 打包、网格 stride、DDA 射线、编辑重放、存档往返（种子/HP/饥饿/方块/箱子/熔炉/实体）、玩家落地物理、掉落物磁吸、TNT 破坏与越界爆炸回归、进食补饥饿、饥饿全链路（饿伤到 1 HP 止/满饥饿回血耗饥饿/低饥饿禁冲刺）、梯子攀爬、树叶掉苹果（150 次采样收敛）、合成消耗、镐门控掉落、熔炉全流程、弓射击与耐久、牛掉落、骷髅持久化。

随机机制的断言惯例：重复采样收敛而不是碰运气（苹果 12% × 150 次 → 失败概率 ~2e-9）。手动推进用 `Game(loadFromDisk: false, seed: N)` + `captured = true` + 循环 `tick(1.0/60)`；注意 `tick` 开头有 `guard captured, !dead` 早退。

改以下部位**必须**跑 selftest：World 的生成/光照/网格、Game 的存档字段、Blocks 的表、Entities 的爆炸与掉落。新机制请顺手在 `SelfTest.swift` 补断言——这是本项目唯一的回归防线。

手动冒烟：进游戏 F3 看 fps 与光照值；挖/放/合成/冶炼各点一遍；存档退出重进验证。

---

## 十、注意事项与已知约束（接手必读）

1. **单线程**：生成/光照/网格全在渲染线程，靠预算限流（1 chunk/帧生成、3 mesh/帧重建）保帧率。大半径 relight（爆炸）会有可感知的单帧尖峰——继续扩内容时优先考虑减小 relight 半径而不是并行化。
2. **方块 ID 与实体 kind 序号是存档格式的一部分**，只能追加不能重排/复用。
3. **未生成 chunk 读作 STONE**：写世界相关逻辑（AI 寻路、射线、爆炸）时记住这个哨兵语义。
4. **暂停即全停**：菜单期间熔炉不烧、怪不动、时间不走。这是刻意设计（防菜单挂机被怪打死），别"修"它。
5. `toolWear` 按物品 ID 共享，同类多把工具共用磨损——已知简化，改独立实例需动存档格式。
6. 天空是解析着色器不是几何体；昼夜明暗靠片元里的 `dayFactor` 系数，**不要**试图通过重算光照实现昼夜。
7. 水渲染按 chunk 排序而非按面排序，极端视角偶有混合瑕疵——已知取舍。
8. 音频在无输出设备时静默降级（engine=nil），任何新音效调用都天然安全，无需判空。
9. `main.swift` 的 UI 是立即模式绘制，改 UI 就是改 `draw` 函数——没有 storyboard/xib/SwiftUI，别找了。
10. 着色器是字符串内嵌、运行时编译，改完 `swift build` 即生效，无 `.metal` 文件与离线编译。
11. **梯子无朝向**：十字面片模型（同火把），不贴墙渲染；放置要求水平支撑，但支撑被挖后梯子不会连带脱落（火把有连带逻辑，梯子暂无）——若做朝向需引入方块状态位，牵扯存档格式。
12. 光照 BFS 的 Int64 打包中 y 占 7 位，`WORLD_H` 最大 127；改世界高度要同步检查 `pack/unpack`。

---

## 十一、版本记录

- **v2.1**（2026-07）：饥饿系统（HUD 鸡腿条、exert 消耗模型、回血/饿伤/禁跑、存档兼容）；梯子（攀爬物理、贴墙放置、棍×7 合成 3 个）；苹果（树叶 12% 掉落、+4 饥饿）。自测 48 → 56 项。
- **v2.0**：熔炉冶炼、弓箭、牛/骷髅、工具耐久、天气系统、床与重生点、箱子。
- **v1.x**：核心体素引擎（地形/光照/网格/物理）、生存基础、TNT、合成。
