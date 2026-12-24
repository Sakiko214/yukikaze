# 第三方开源组件声明 / Third-Party Notices

本项目（FFR-31MR 霜刃 · 侦察观测任务）在发布时包含以下第三方开源组件。
除下列组件外，项目中的全部代码、几何模型、贴图与音效均为本项目原创，
在运行时程序化生成，不包含任何第三方素材。

---

## 1. Three.js

| 项目 | 内容 |
| --- | --- |
| 组件名称 | Three.js |
| 版本 | **r128**（`REVISION = 128`，版本号已写死，未使用 `latest`） |
| 引入方式 | 本地静态文件 `./three.min.js`（UMD 构建，`<script src>` 引入） |
| 版权 | Copyright © 2010-2021 three.js authors |
| 许可证 | MIT License |
| 项目地址 | https://threejs.org |
| 源码仓库 | https://github.com/mrdoob/three.js |

`three.min.js` 文件头部的原始版权注释完整保留，未被修改或删除：

```js
/**
 * @license
 * Copyright 2010-2021 Three.js Authors
 * SPDX-License-Identifier: MIT
 */
```

### MIT License 全文

```text
The MIT License

Copyright © 2010-2021 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

---

## 2. 其他说明

- 项目**未使用**任何构建工具（无 webpack / vite / rollup 等），也未混用 CDN 引入，
  仅通过一个原生 `<script>` 标签加载本地 `three.min.js`。
- 项目**未使用** Three.js 的 addons（`three/addons/`）目录中的任何模块，
  因此不存在主库与 addons 版本不一致的问题。
- 项目**未直接复制粘贴**任何第三方代码片段；所有逻辑均为本项目原创。
- 所有三维模型（FAF 战机、Super Sylph、Normal Sylph、BANSHEE 等）均为
  代码内程序化放样生成的低面数实体，非导入的第三方模型文件。
- 所有贴图（地形细节纹理、云、粒子、HUD 图标）均由 Canvas 2D 在运行时程序化绘制，
  不存在外部图片资源。
- 所有音效由 WebAudio API 实时合成，不存在外部音频文件。