# VoxelCraft

macOS 原生 Minecraft 式体素游戏。纯 Swift + Metal，零第三方依赖，单可执行目标（Swift Package Manager，macOS 13+）。

详细架构、算法说明与扩展指南见交接文档 [README.md](README.md)。

## 常用命令

```bash
swift build                        # 调试构建
.build/debug/VoxelCraft            # 直接运行（窗口游戏）
.build/debug/VoxelCraft --selftest # 无头自测（56 项断言，改动后必跑）
./package.sh                       # release 构建 + 打包 VoxelCraft.app（图标由游戏自身 --icon 渲染）
```

没有 XCTest——测试就是 `--selftest`（入口在 [SelfTest.swift](Sources/VoxelCraft/SelfTest.swift) 的 `runSelfTests()`）。改了世界生成、光照、物理、合成、存档等逻辑后运行它验证；新增机制时在这里补断言。

## 架构（8 个源文件，职责边界清晰）

| 文件 | 职责 |
|---|---|
| `main.swift` | AppKit 启动、`GameViewController` 状态机（menu/playing/paused/inventory/chest/furnace/dead）、输入事件、HUD 与菜单（NSView 直绘）、鼠标捕获 |
| `Game.swift` | 玩家状态与游戏逻辑：物理、挖掘/放置、合成、箱子/熔炉、饥饿/生命、存档（`SaveData` Codable） |
| `World.swift` | 分块世界（16×80×16）：噪声地形生成、天光/方块光 BFS、贪心网格构建、射线拾取 |
| `Blocks.swift` | 全部数据表：方块/物品 ID、`ITEMS`、`RECIPES`、`SMELTS`、程序化纹理图集（`buildAtlasRGBA`） |
| `Renderer.swift` | Metal 渲染：着色器源码内嵌为字符串常量、天空/云/水/实体/粒子各管线 |
| `Entities.swift` | `EntityManager`:猪/牛/僵尸/骷髅 AI、掉落物磁吸、TNT 爆炸、箭、粒子 |
| `Audio.swift` | 程序化合成音效（AVAudioEngine，无音频资源文件） |
| `SelfTest.swift` | `--selftest` 全部断言 |

关键约定：

- **方块/物品共用 `UInt8` ID**：方块 0–28（`BLOCK_COUNT=29`，`LADDER=28`），物品从 200 起（`PORKCHOP=200`…`APPLE=220`）。新增方块要同步 `Blocks.swift` 的纹理图集与 `PALETTE`，只能追加不能重排（ID 会进存档）。
- **一切皆程序化**：纹理、图标、App 图标、音效全部代码生成，仓库无资源文件。
- **驱动链**：MTKView 每帧 → `Renderer.draw(in:)` → `game.tick(dt)` → `game.onFrame`（回调 UI 刷新）。
- **存档**：单文件 JSON，`~/Library/Application Support/VoxelCraft/world.json`；测试用 `Game.savePathOverride` 重定向。
- UI 是 AppKit 直绘（`HUDView`/`OverlayView`），不是 SwiftUI；游戏世界才走 Metal。
