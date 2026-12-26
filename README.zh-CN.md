<h1 align="center">Flick</h1>
<p align="center"><strong>按一下鼠标侧键，常用动作就出现在光标旁。</strong></p>
<p align="center">
  <a href="https://github.com/Oarlight/flick/releases/latest">下载 Mac 版</a> ·
  <a href="README.md">English</a> ·
  <a href="docs/guide.zh-CN.md">使用指南</a> ·
  <a href="LICENSE">MIT 开源</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
    <img src="docs/panel.png" width="302" alt="通用面板，下方可发送时间、识别二维码或无格式粘贴">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel-finder-dark.png">
    <img src="docs/panel-finder.png" width="302" alt="访达面板，上方动作保持原位，下方切换为复制路径、终端打开和新建文本">
  </picture>
</p>
<p align="center"><em>从浏览器切到访达，截图还在原位，底下多了「复制路径」。</em></p>

## 哪些动作值得放在手边？

从网页复制一段话，准备发到聊天框里。按一下侧键，点**无格式粘贴**，就能把文字贴进去，丢掉原来的字号和底色。

切到访达，选中文件，再按同一颗侧键。面板下方换成了访达专属动作，点**复制路径**就能把路径带走。上面的截图、识字、切换音频还在熟悉的位置。

你可以给常用的 App 各排一页。把动作拖到顺手的位置，**想留空的格子就留空**。没有专属页的 App 共用「通用」页。

## 第一次用 Flick

1. [下载 ZIP](https://github.com/Oarlight/flick/releases/latest)，解压后将 Flick 拖进「应用程序」。打开后，在菜单栏找闪电图标。
2. 进入 **设置 → 触发方式**，按提示允许辅助功能。选择鼠标侧键或中键，用触控板也可以绑定键盘快捷键。
3. 试试在访达里选中文件，呼出面板，点**复制路径**。只想看看布局，可以先点设置左下角的**预览面板**，里面的动作不会执行。

**系统要求**　Apple 芯片 Mac，macOS 14 或更新版本。界面为简体中文。当前安装包使用临时签名，未经 Apple 公证，macOS 可能阻止打开。也可以[从源码构建](docs/guide.zh-CN.md)。

## 还有几个顺手的用法

- **图里的字选不中？** 点「OCR 识字」，框选区域，识别出的文字会复制到剪贴板。首次使用需要屏幕录制权限。
- **忘了动作放在哪？** 面板打开后按空格，输入 `jt` 就能搜到「截图」。按住 ⌥ 可以看每个格子对应的按键。
- **总在重复同几步？** 把「OCR 识字」和「打开网址」串起来，用 `{result}` 把识别结果交给搜索网站。运行时这段文字会发送给该网站。

Flick 用 SwiftUI 和 AppKit 构建，配置保存在本机。[查看权限、脚本与导入说明](docs/guide.zh-CN.md)。

## 一起改进 Flick

你在哪个 App 里最常打开 Flick？[分享你的动作布局或报告问题](https://github.com/Oarlight/flick/issues)。反馈问题时，请附上 macOS 版本、触发方式和复现步骤，记得遮住截图里的私人信息。

本项目与 getflick.dev 的同名商业软件无关。

感谢 [LINUX DO](https://linux.do) 社区的支持与反馈。
