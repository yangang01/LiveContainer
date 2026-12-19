# LiveContainer v1.0.7

本版本基于 [LinkPass888/LiveContainer](https://github.com/LinkPass888/LiveContainer) 二次开发，重点优化**全屏多任务 Dock** 的手势稳定性、视觉辨识度、防误触体验以及自动收起设置。

> **基线信息**
> - 直接上游：[LinkPass888/main](https://github.com/LinkPass888/LiveContainer/tree/main)（`79cc8dc` / `v1.0.3`）
> - 本仓库功能提交：`292b37f`（包含 `90e329a` 及之前的 Guest 边缘指示条与手势对齐改进）

## 下载

- **独立版**：`LiveContainer.ipa`
- **整合版**：`LiveContainer+SideStore.ipa`（内置 SideStore）

> 请仅从本仓库 Releases 下载未签名 IPA，使用 AltStore 2.0+ / SideStore 0.6.0+ 签名安装。

## 本次更新内容

### 手势与稳定性修复
- **重构图标点击手势**：移除基于 `DragGesture(minimumDistance: 0)` 的自定义 `onPressGesture`，改用原生 `Button` + `DockIconButtonStyle`，解决长按弹出菜单后或拖拽 Dock 时误触发切换应用的问题。
- **精准管理边缘恢复手势**：`MultitaskDockManager` 改为持有自身创建的左右 `UIScreenEdgePanGestureRecognizer` 引用并在 `self.keyWindow` 上按引用增删，不再误删窗口上其他手势。
- **消除拖拽竞态与强解包风险**：移除多处 `keyWindow!` 强解包和未使用的 `isMoving` 状态，引入可取消的 `dragEndWorkItem` 防止连续拖拽或旋转屏幕时旧偏移量重复叠加，避免侧滑隐藏时叠加双套动画。
- **自适应隐藏偏移**：隐藏偏移改为基于当前自适应 `dockWidth * 2 / 3` 计算，避免任务较多、Dock 变窄后露出比例失调。

### Guest 边缘指示条与视觉/交互体验提升
- **Guest 边缘指示条锚定**：侧滑隐藏 Dock 时，Guest 边缘恢复指示条会锚定在隐藏手势松手时的纵坐标，并扩大触控热区，支持**轻点指示条附近**、**单指长按（0.55s）**或**边缘内滑**恢复 Dock。
- **首次隐藏脉冲引导**：首次将 Dock 贴边隐藏时，Guest 边缘指示条会短暂脉冲高亮，提示恢复方式（仅提示一次）。
- **当前活跃任务高亮**：依据 `activeAppUUID` 为当前前台应用图标添加白色细描边高亮。
- **多开容器角标**：同一应用多开不同容器时，图标底部显示容器名称（或序号）胶囊角标，无需长按即可区分。
- **隐藏态防误触**：当 Dock 处于隐藏态时屏蔽内部图标/按钮点击，轻点露出边缘的任意区域均直接展开 Dock。
- **关闭等待态反馈**：接入 `pendingClose` / `slowClose`，关闭期间降低图标透明度并禁用点击，超过 0.45 秒叠加 `ProgressView` 加载提示。
- **防误触与触觉反馈统一**：后台任务数 ≥ 2 时点击「关闭全部任务」弹出二次确认；折叠、展开与返回容器统一补充轻触觉反馈（`.light`）。

### 多任务设置增强
- **补全已有开关**：在「多任务设置」中暴露「隐藏折叠后的 Dock」（`LCHideCollapsedDock`）。
- **新增「切换应用后自动收起 Dock」**：
  - **收起方式**：默认 **自动贴边隐藏**，可选 **自动折叠**。
  - **延时收起**：支持 **0 秒（立即）～ 30 秒**（步进 1 秒），倒计时期间若再次操作 Dock 会自动取消计时。
