<div align="center">
   <img width="217" height="217" src="./screenshots/livecontainer_icon.png" alt="Logo">
</div>

<div align="center">
  <h1><b>LiveContainer</b></h1>
  <p><i>在容器内运行 iOS 应用，无需真正安装。</i></p>
</div>

**本项目基于 [LinkPass888/LiveContainer](https://github.com/LinkPass888/LiveContainer) 二次开发。** 应用网格、软件源界面和原版悬浮返回按钮均沿用 LinkPass888 版本。本仓库在此基础上改进全屏多任务 Dock 的手势、任务切换和后台恢复体验。

早期自定义的「微珠」模块已移除，旧版微珠开关不会影响 Dock。软件内部版本号沿用上游。

> [!CAUTION]
> 所有应用都安装在 LiveContainer 容器内运行，容器能访问其中应用的数据，包括钥匙串与登录凭证。请只从本仓库的 Releases 下载，不要使用来路不明的第三方构建。

## 下载

在[本仓库的发布页](https://github.com/yangang01/LiveContainer/releases)选择标有 Pre-release 的版本，核对说明中的本仓库提交和 LinkPass888 基线，按安装方式下载未签名的 IPA。

- **独立版** `LiveContainer.ipa`
- **整合版** `LiveContainer+SideStore.ipa`（内置 SideStore）

LinkPass888 原版另提供 AltStore / SideStore 软件源：[独立版](https://linkpass888.github.io/Sideload/source.json) · [整合版](https://linkpass888.github.io/Sideload/source-ss.json)。安装本仓库的 Dock 版本请使用上方预发布页。

## 全屏多任务 Dock

- **展开、折叠与移动**：轻点按钮切换展开与折叠，折叠后停在原位。向外侧滑即可贴边隐藏，从屏幕两侧边缘向内滑可唤回；在运行中的 Guest 应用内，隐藏后会沿用侧滑松手时的纵坐标显示细小边缘指示条，支持轻点指示条附近、单指长按（0.55s）或边缘内滑恢复 Dock。首次贴边隐藏时会以脉冲动画提示边缘指示条位置。上下拖动可调整高度，跨过屏幕中线可切换停靠侧，并避免隐藏偏移随自适应宽度失调。
- **切换、高亮与区分多开**：点击任务图标切换应用，采用原生 `Button` 按压反馈，与长按菜单及 Dock 拖拽互不冲突。当前前台任务图标带有白色细描边高亮；同一应用多开不同容器时，图标底部会显示容器名称（或序号）角标。隐藏态下点击露出边缘的任意位置都会直接恢复 Dock，避免误触切应用。点顶部小屋返回 LiveContainer，其他任务继续运行。
- **自动收起与延时控制**：多任务设置中已补全「隐藏折叠后的 Dock」开关，并新增「切换应用后自动收起 Dock」：可选「自动贴边隐藏（默认）」或「自动折叠」，并支持 `0～30` 秒延时收起（`0` 秒为立即）。倒计时期间若再次点击、折叠或拖动 Dock 会自动取消计时。
- **关闭任务与反馈**：长按任务图标可关闭该任务，或保留它并关闭菜单所列的其他任务；关闭等待期间禁用重复点击，超过 0.45 秒会叠加加载指示。长按小屋可查看任务数量并关闭全部（任务数 ≥ 2 时弹出二次确认），执行后返回应用页，最后一个任务退出时收起 Dock。折叠、展开、返回容器等操作均已统一轻触觉反馈。
- **悬浮返回按钮**：有多任务会话时，已启用的原版悬浮返回按钮会显示为「多任务期间暂停」。仍可在设置中修改偏好，所有任务退出后按最新设置恢复。

## 从 LinkPass888 继承的功能

- 主页主屏幕式网格，长按图标菜单，可自由摆放
- 自定义背景，深色/浅色分别设置；应用页和 Dock 共用浅色、深色或跟随系统的图标设置
- 软件源三分类：按源分组 / 平铺 / 可更新；应用详情页；支持添加 GitHub 仓库作为源；图标缓存
- 下载改为图标进度样式
- 模块可从 IPA 与已安装应用提取
- 设置重新分类

## 系统要求

- iOS / iPadOS 15+（多任务需 16.0+）
- AltStore 2.0+ / SideStore 0.6.0+

## 安装与使用

安装、多任务、JIT、模块等通用说明见上游文档：[livecontainer.github.io](https://livecontainer.github.io/docs/intro)（上游文档，部分界面描述与本 fork 不同）。

## 构建

打开 Xcode，把 `xcconfigs/Global.xcconfig` 里的 `DEVELOPMENT_TEAM[config=Debug]` 改为自己的 Team ID 后编译。

## 上游同步与预发布验收

直接上游为 [LinkPass888/main](https://github.com/LinkPass888/LiveContainer/tree/main)。每周或手动运行 **Check LinkPass888 updates**，已有提交会跳过。新提交在同步分支合并，由草稿 PR 审查。冲突文件列在工作流摘要中。发布基于本仓库 `main`，说明中记录本仓库提交、上游基线和真机验证状态。

- 安装更新涉及改动时，分别在下载、签名和替换阶段中断，再次启动后核对应用能打开、容器绑定正确，并检查临时文件。
- 多任务涉及改动时，检查切后台再返回、Guest 内首次轻点唤回 Dock、多开重启原容器，以及最后一个任务退出后的悬浮返回按钮。
- 反馈问题时，可在设置的「关于」中复制诊断摘要，附上复现时间与操作。

## 致谢

- 感谢 [LinkPass888/LiveContainer](https://github.com/LinkPass888/LiveContainer) 的作者和贡献者，本仓库以该版本为直接开发基础。
- 感谢 [LiveContainer/LiveContainer](https://github.com/LiveContainer/LiveContainer) 原始上游项目及其贡献者提供容器运行能力。
- [RyukSign](https://github.com/faroukbmiled/RyukSign)：软件源界面参考
- [LC-Floating-Return](https://github.com/LinkPass888/LC-Floating-Return)：悬浮返回按钮原项目，现已内置

## 许可证

[GNU Affero General Public License v3.0](./LICENSE)，与上游一致。
