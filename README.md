<div align="center">

# COILFALL · 下坠协议

一款基于双体弹簧物理的 2D 平台解谜游戏 —— 压缩、释放、分体与回收，一路砸穿 15 层深井。

![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?style=for-the-badge&logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/GDScript-100%25-355570?style=for-the-badge)
![Level Editor](https://img.shields.io/badge/Web-关卡工作台_v2-20865F?style=for-the-badge)
![Game Jam](https://img.shields.io/badge/Game_Jam-Fall_主题-ffb476?style=for-the-badge)

</div>

![COILFALL 最新实机画面 — 分体回收与机关解谜](docs/screenshot.png)

## 实机与工具预览

| 弹簧蓄力砸击与圆弧轨道 | 内置单文件关卡工作台 v2 |
| :---: | :---: |
| ![蓄力下坠与冰面蹦床机关](docs/gameplay-drop.png) | ![COILFALL 关卡工作台 v2 界面](docs/editor-preview.png) |

## 这是什么

**COILFALL（下坠协议）** 是围绕「Fall / 下坠」主题打造的校内 Game Jam 2D 平台解谜作品。主角不是传统意义上的跳跃角色，而是由一根弹簧连接起来的**双体结构（头部 + 脚部）**：通过压缩蓄力、弹性释放、分体移动与路径回收，利用真实的下落冲击能量击碎橙色裂纹地板、穿越机关向深井底部推进。

- **15 个递增关卡 + 13 种以上机关组件**：涵盖粘性平台、蹦床、冰面、传送带、单向平台、半透膜、冲击压力板、活塞、可推木箱、圆弧轨道与终局弹射板，支持对话点、即时重生与自定义键位。
- **开箱即用的浏览器关卡工作台（`关卡编辑器v2.html`）**：单文件零依赖，内置 240 Hz 物理试玩、整体关卡编排、实时参数调节，并支持一键导出独立可玩 HTML 游戏或 Godot `.tscn` 关卡。

## 基本操作

| 按键 | 功能 |
| :--- | :--- |
| `A` / `D` 或 `←` / `→` | 左右移动 |
| `S` / `↓`（按住蓄力，松开释放） | 压缩弹簧并弹射 / 下砸 |
| `C`（按住） | 回收弹簧，将头脚拉拢合体 |
| `E` | 与场景中的机械构件对话 |
| `R` / `P` | 重置当前房间 / 暂停与改键 |

## 快速开始

| 方式 | 说明 |
| :--- | :--- |
| **直接打开关卡工作台（推荐体验）** | 浏览器直接双击打开根目录 [`关卡编辑器v2.html`](关卡编辑器v2.html)，无需安装引擎即可编辑并试玩 |
| **Windows 一键启动 Godot 版** | 安装 Godot 4.4+ 后双击 [`试玩.cmd`](试玩.cmd)（自动完成首次资源导入并运行） |
| **Godot 编辑器打开** | 导入 [`project.godot`](project.godot)，按 `F5` 运行主流程，或运行 `lab/lab.tscn` 体验组件实验室 |

## 贡献者 · Contributors

感谢每一位为本项目提交过代码、机制与关卡的团队成员：

<table>
  <tbody>
    <tr>
      <td align="center" valign="top" width="25%">
        <a href="https://github.com/HHN224">
          <img src="https://avatars.githubusercontent.com/u/150521675?v=4&s=100" width="72" alt="HHN224" /><br />
          <sub><b>HHN224</b></sub>
        </a><br />
        <sub>核心程序 · 编辑器与主线集成</sub>
      </td>
      <td align="center" valign="top" width="25%">
        <a href="https://github.com/Uenhe">
          <img src="https://avatars.githubusercontent.com/u/119563256?v=4&s=100" width="72" alt="KochiyaUenehaaa" /><br />
          <sub><b>KochiyaUenehaaa</b><br />(@Uenhe)</sub>
        </a><br />
        <sub>冲击进度条 · 可破碎反馈 · 手感回归</sub>
      </td>
      <td align="center" valign="top" width="25%">
        <a href="https://github.com/qwqeee555-svg">
          <img src="https://avatars.githubusercontent.com/u/366108465?v=4&s=100" width="72" alt="qwqeee555-svg" /><br />
          <sub><b>qwqeee555-svg</b></sub>
        </a><br />
        <sub>合体姿态 · 分体对话 · 关卡设计</sub>
      </td>
      <td align="center" valign="top" width="25%">
        <a href="https://github.com/zqyyyyy1">
          <img src="https://avatars.githubusercontent.com/u/351791748?v=4&s=100" width="72" alt="zqyyyyy1" /><br />
          <sub><b>zqyyyyy1</b></sub>
        </a><br />
        <sub>单文件关卡编辑器 · 机关逻辑</sub>
      </td>
    </tr>
  </tbody>
</table>

## 进阶文档

- [组件参数与接线手册](docs/COMPONENTS.md) · [Godot 关卡制作指南](docs/LEVEL.md) · [Windows 打包脚本](tools/build_release.ps1)
