# FFR-31MR 霜刃 · 侦察观测任务

一个**纯前端、零外部资源**的 Three.js 三维空战 / 侦察演示。单个 HTML 文件承载全部逻辑，
所有模型、贴图、音效均在运行时程序化生成，无需任何图片、模型或音频文件。

> 软件园 / 低配机也能跑：低面数实体 + 平面法线块面明暗，48 km 级场景，
> 对数深度缓冲保证高空不闪烁。

---

## 截图

**FAF 空战模式（低空）**

![FAF 空战模式](./assets/screenshot-01-faf-dogfight.jpg)

**女妖观测 BANSHEE**

![女妖观测](./assets/screenshot-02-banshee.jpg)

**标题界面 / 模式选择**

![标题界面](./assets/screenshot-03-title.jpg)

---

## 项目简介

扮演 FAF（联邦空军）飞行员，驾驶 **FFR-31MR 霜刃** 执行三类任务。
场景包含周期性高度场地形、FAF 前线机场（跑道 / 机库 / 塔台 / 停放机）、
伪装地面设施（雷达 / 干扰车 / SAM 阵地 / 掩体 / 通信站）、
JAM 空中编队与 BANSHEE 巨型空中母舰。

核心玩法以**扫描回传情报**为主、自卫武器为辅：

- **吊舱扫描**：细锥 ±10°、距离 ≤12 km，扫描 2.0 s 确认目标并回传情报
- **AI 空战**：Patrol → Intercept → Dogfight → Fire 完整状态机，
  JAM 编队会主动拦截、绕飞、占位射击，并被地形遮蔽影响
- **无线电对话**：独立 Canvas 2D 模块，带优先级队列、淡出与 WebAudio 提示音
- **地形遮蔽**：真实计算 LOS 遮挡，影响锁定与导弹命中率
- **长程导弹**：射程 50 km，全战场可打击

---

## 三种模式

| 模式 | 说明 |
| --- | --- |
| **雪风侦察模式**（10000 m+） | 高空侦察。玩家 Y 9200~11000，吊舱扫描为主，FAF 2 机护航 |
| **FAF 空战模式**（低空） | 低空狗斗。机场起飞，FAF 4 机 vs JAM 6 机，机炮 + 格斗弹 |
| **女妖观测 BANSHEE** | 观测巨型空中母舰。铁灰 X 形舰体，可打部位（引擎 / 舰桥），有 CIWS 防御 |

---

## 操作说明

以下键位与游戏内标题界面的说明文字一致（README 略全）。

### 通用

| 按键 | 功能 |
| --- | --- |
| `Shift` | 加力 |
| `Ctrl` | 减速板 |
| `Space` / 鼠标左键 | 机炮 |
| `1` | 导弹 |
| 鼠标右键 | 导弹（侦察）/ 开镜（FAF） |
| `Tab` | 锁定循环 |
| `2` | 干扰弹 |
| `~` | 召唤 / 脱离 |

### 跃动骑士（僚机指令）

| 按键 | 功能 |
| --- | --- |
| `4` / `5` / `6` | 跟随 / 自由 / 集火 |
| `9` | 规避 |

### 镜头

| 按键 | 功能 |
| --- | --- |
| `H` | 隐藏 / 显示 HUD |
| `P` | 拍照环绕（`K` 保存 PNG 截图） |
| `O` | 观察锁定目标 / 特殊 JAM / 女妖 |
| `T` | 追踪视角（锁定 / 前方最近目标） |
| `Esc` | 暂停 |

### 侦察（雪风模式）

| 按键 | 功能 |
| --- | --- |
| `3` / `V` | 吊舱（俯仰 / 平移 / 变焦） |
| `J` | 导弹（`1` 别名） |
| `C` | 干扰弹（`2` 别名） |
| `X` | 雪风（自律机动） |
| `G` | 全权控制（自主巡航 / 规避热诱 / 索敌导弹 / 机炮） |
| `B` | B4 中继 |
| `N` | 辅助回正 |
| `R` | 快速改平 |
| `M` | 全局静音（含无线电） |

吊舱模式下（游戏内控制台另有输出）：

| 按键 | 功能 |
| --- | --- |
| `V` | 吊舱切换 |
| `Q` / `E` | 平移 ±0.85 rad |
| `W` / `S` | 俯仰 −86° ~ −31° |
| `Z` / `X` / 滚轮 | FOV 24° ~ 45° |

扫描：2.0 s 细锥 ±10°，距离 ≤ 12000。

便利键（不逐一列入标题界面）：上述数字键的小键盘镜像；吊舱模式下 `7` / `8` 等价于 `Z` / `X`。

### FAF 空战模式

点击画面锁定鼠标 → 移动鼠标引导机头 → 右键开镜 → `C` 自由观察 → `T` 追踪视角 → `F` 鼠标控制开关 → `Shift` 加力。

标题界面可调：鼠标灵敏度、鼠标反转 Y、主音量、难度（简单 / 普通 / 困难）、HUD 显隐。

---

## 运行方式

### ⚠️ 必须用本地服务器，不要直接双击 HTML

浏览器对 `file://` 协议的资源加载策略与 `http://` 不一致，
直接双击打开可能出现「本地正常、上线白屏」的假象。请始终用本地服务器测试。

```bash
# 方式一：npx serve（推荐）
npx serve .

# 方式二：Python
python -m http.server 8080

# 方式三：Node
npx http-server .
```

然后访问终端输出的地址（通常是 `http://localhost:3000`）。

### 部署到 GitHub Pages

1. 仓库根目录即站点根目录（`index.html` 就在根下）
2. **Settings → Pages → Build and deployment → Source: Deploy from a branch**
3. Branch 选 `main`，目录选 **`/ (root)`** → Save
4. 等待 Actions 里 `pages build and deployment` 变绿（约 1 分钟）
5. 访问 **https://sakiko214.github.io/yukikaze/** 实际打开验证（约 1 分钟生效）

> **为什么资源路径必须写成 `./xxx` 而不是 `/xxx`**
> GitHub Pages 的项目站点部署在**子路径**下（`/仓库名/`）。
> 用 `/xxx` 绝对路径会指向域名根，必然 404。本项目的 `three.min.js`
> 已写成 `<script src="./three.min.js">`，可安全部署在任意子路径。

### 本地直接打开（不推荐，仅调试用）

本项目没有 `fetch`、没有 ES module、没有 XHR，所有资源都在文件内部，
因此双击 `index.html` **通常也能运行**。但跨域行为与线上一致性无法保证，
**验收请以本地服务器 + Pages 实际访问为准**。

---

## 技术栈

| 类别 | 选型 |
| --- | --- |
| 3D 渲染 | **Three.js r128**（本地 `three.min.js`，UMD 构建，MIT） |
| 图形 API | WebGL 1 / 2（`WebGLRenderer` + 对数深度缓冲 `logarithmicDepthBuffer`） |
| 场景 | 程序化高度场地形、非索引几何 + 逐面法线块面明暗、`HemisphereLight` + `DirectionalLight` |
| 2D 界面 | 原生 Canvas 2D（HUD / 雷达 / 无线电对话 / 菜单） |
| 音频 | WebAudio API 实时合成（无任何音频文件） |
| 构建工具 | **无**。无打包、无转译、无 CDN 混用，浏览器原生直接运行 |

### 目录结构

```
.
├── index.html                  # 唯一入口，全部逻辑内联（约 13,300 行）
├── three.min.js                # Three.js r128，版本写死，文件头版权注释完整保留
├── assets/                     # README 截图（不参与页面运行）
│   ├── screenshot-01-faf-dogfight.jpg
│   ├── screenshot-02-banshee.jpg
│   └── screenshot-03-title.jpg
├── THIRD-PARTY-NOTICES.md      # 第三方组件与许可证全文
├── LICENSE                     # 本项目许可证：MIT
├── .gitignore
├── .gitattributes              # 统一 LF 换行，二进制文件不转换
└── README.md
```

**运行时零外部请求**：页面加载后不发起任何网络请求（无 CDN、无字体、无图片、
无模型、无音频）。`index.html` + `three.min.js` 两个文件即可离线运行。

---

## 浏览器要求

- 需要支持 **WebGL** 的现代浏览器：Chrome / Edge / Firefox / Safari 近两年版本
- 建议开启硬件加速；核显或软件渲染（SwiftShader）下帧率会明显下降
- 移动端可运行，但推荐桌面端键鼠体验

### 已知问题

- 历史上给 `MeshLambertMaterial` 传 `flatShading: true` 会刷出约 200 条
  `THREE.MeshLambertMaterial: 'flatShading' is not a property of this material.` 警告
  （Three.js r128 的 Lambert 材质不支持该属性）。**已修复**：全部无效传参已移除，
  控制台不再出现该警告；块面感由非索引几何 + 逐面法线实现，画面不变。
- `#flamecheck` 是一个开发期调试钩子（URL 带 `flamecheck` 时自动进入 FAF 并
  把一架友军钉在相机前核对尾喷口对位），正常访问不会触发。

---

## 技术栈 / 致谢

本项目使用的开源库及其许可证类型：

| 开源库 | 版本 | 许可证 | 用途 | 地址 |
| --- | --- | --- | --- | --- |
| **Three.js** | r128（写死，非 `latest`） | **MIT License** | 全部三维渲染 | [threejs.org](https://threejs.org) · [GitHub](https://github.com/mrdoob/three.js) |

**许可证合规说明：**

- `three.min.js` 文件头部的原始版权注释（`@license Copyright 2010-2021 Three.js Authors
  SPDX-License-Identifier: MIT`）**完整保留，未做任何修改或删除**。
- Three.js 的 MIT License 全文见 **[THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md)**。
- 项目**未使用** Three.js 的 addons（`three/addons/`）模块，
  因此不存在主库与 addons 版本不一致的问题；也未混用任何构建工具与 CDN 引入方式。
- 项目**未直接复制粘贴**任何第三方代码片段，全部逻辑为原创。
- 所有三维模型、贴图、音效均为运行时程序化生成，**不含任何第三方素材**。

> 本项目与 Three.js 官方、以及任何航空航天厂商均无关联。
> 项目中出现的装备名称与编号仅用于虚构场景演示。

---

## 许可证

本项目以 **MIT License** 发布，全文见 **[LICENSE](./LICENSE)**。

你可以自由使用、修改、分发本项目的代码，唯一条件是保留原版权声明与许可证声明。
注意：仓库内的 `three.min.js` 属于 Three.js 项目，其版权归
**Copyright © 2010-2021 three.js authors** 所有，同样以 MIT License 授权，
详见 **[THIRD-PARTY-NOTICES.md](./THIRD-PARTY-NOTICES.md)**。