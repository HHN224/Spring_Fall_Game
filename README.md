<div align="center">

# COILFALL · 下坠协议

一款单文件 HTML5 双体弹簧物理平台解谜游戏 —— 压缩、蓄力、分体与路径回收，一路砸穿 15 层深井。

![HTML5 Canvas](https://img.shields.io/badge/HTML5-Canvas_2D-E34F26?style=for-the-badge&logo=html5&logoColor=white)
![Single File](https://img.shields.io/badge/Single_File-Zero_Deps-20865F?style=for-the-badge)
![Windows EXE](https://img.shields.io/badge/Windows-EXE_Packager-0078D4?style=for-the-badge)
![Game Jam](https://img.shields.io/badge/Game_Jam-Fall_主题-ffb476?style=for-the-badge)

</div>

![COILFALL 最新 HTML 版实机画面 — 分体回收与机关解谜](docs/screenshot.png)

## 实机与工作台预览

| 终局跳板与木箱解谜 | 单文件本体 · 关卡工作台 v2 |
| :---: | :---: |
| ![COILFALL HTML 版终局关卡实机画面](docs/gameplay-drop.png) | ![COILFALL 关卡工作台 v2 界面](docs/editor-preview.png) |

## 这是什么

**COILFALL（下坠协议）** 是围绕「Fall / 下坠」主题制作的校内 Game Jam 2D 平台解谜作品。游戏本体为**单文件零依赖 HTML5 应用**（内置 240 Hz 双体弹簧物理引擎与关卡工作台），并支持一键导出独立可玩 HTML 或封装为 Windows 可执行文件（`.exe`）。

- **独特的双体弹簧手感**：主角由弹簧连接头部与脚部，通过蓄力弹射、收杆、分体移动与沿路径收回，利用真实下落冲击能量砸穿裂纹地板。
- **丰富的机关与关卡工具**：涵盖粘性平台、蹦床、冰面、传送带、单向平台、半透膜、冲击压力板、活塞、可推木箱、圆弧轨道与终局弹射板，内置对话系统、暂停自定义键位与整关编排。

## 默认操作（支持游戏内自定义改键）

| 按键 | 功能 |
| :--- | :--- |
| `A` / `D` 或 `←` / `→` | 左右移动 |
| `S` / `↓` | 蓄力 / 发射 |
| `Space` | 小跳 |
| `C` | 收杆 |
| `F` | 分体 / 沿路径收回下半身 |
| `E` | 对话 / 交互 |
| `R` / `N` | 本关重生 / 跳到下一关 |

## 快速开始

| 方式 | 操作 |
| :--- | :--- |
| **直接游玩 / 编辑（单文件 HTML 本体）** | 浏览器直接双击打开 [`关卡编辑器v2.html`](关卡编辑器v2.html)，点击顶部「试玩当前房间」或「生成当前完整游戏」导出独立可玩 HTML |
| **打包为 Windows `.exe` 二进制** | 对导出的完整游戏 HTML 运行下方 PowerShell 命令（利用系统自带 `.NET csc.exe` 封装，无需额外运行库） |

```powershell
powershell -ExecutionPolicy Bypass -File tools/pack_windows_exe.ps1 .\COILFALL.html
```

> 注：仓库内早期的 Godot 原型文件（`project.godot`、`试玩.cmd` 等）已停止维护并归档，当前正式本体均为单文件 HTML 及其打包生成的二进制文件。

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
        <sub>核心程序 · 工作台与主线集成</sub>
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
