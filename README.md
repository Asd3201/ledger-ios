# 记账本 iOS v2.0（TrollStore 版）

同一套界面/数据逻辑，安卓版网页资源直接复用，外面套一个 WKWebView 原生壳，编译出**未签名（ad-hoc 签名）IPA**，用 TrollStore 直接装。

- 显示名：记账本（主屏图标下就是这个）
- Bundle ID：`com.ledger.salary`
- 最低系统：iOS 14.0（TrollStore 2 支持的 iOS 14.0 – 16.6.1 / 17.0）
- 数据存储：WKWebView 的 localStorage（存在 App 沙盒里），卸载 App 数据会没，用「备份」导出 JSON 保底
- 备份/恢复：备份走原生桥 → 生成 `记账本备份-yyyyMMdd-HHmm.json` → 弹系统分享面板，存到「文件」即可；恢复在设置页点「恢复」选这个 JSON 文件

## 目录结构

```
ledger-ios/
├─ project.yml                  # XcodeGen 工程描述（推荐用它生成 xcodeproj）
├─ .github/workflows/ios.yml    # GitHub Actions：云端 macOS 编译 + 打包 IPA
├─ LedgerApp/
│  ├─ AppDelegate.swift         # 入口，纯代码 UIWindow
│  ├─ WebViewController.swift   # WKWebView + alert/confirm/prompt 回调 + 备份分享
│  ├─ Info.plist                # 显示名、竖屏、文件共享
│  ├─ Assets.xcassets/          # AppIcon（绿底账本 + ￥）
│  └─ www/index.html            # 记账本全部页面与逻辑（单文件，已做 iOS 安全区适配）
└─ README.md
```

## 怎么出 IPA（不用 Mac，不用开发者账号）

1. 打开 github.com，登录后点右上角 **+ → New repository**，名字随便（例如 `ledger-ios`），选 **Public**（public 仓库的 macOS 编译额度不限），**不要**勾选任何初始化文件，创建。
2. 在新仓库页面点 **uploading an existing file**，把本文件夹里的 `project.yml`、`LedgerApp` 文件夹、`README.md` 一起拖进去（`.github` 文件夹也要拖，网页上传支持拖文件夹），Commit。
3. 进仓库 **Actions** 标签页 → 左侧选 **build-ipa** → 右侧 **Run workflow** → 绿色按钮。第一次会提示启用 Actions，点允许即可。
4. 等 5–10 分钟，任务变绿后点进去，页面底部 **Artifacts → LedgerBook-ipa** 下载，得到一个 zip，解开里面就是 `LedgerBook.ipa`。
5. 把 `LedgerBook.ipa` 传到 iPhone（微信传文件→用其他应用打开→存到「文件」，或 iCloud/爱思/隔空投送都行），用 **TrollStore → 点右上角 + → Install IPA**，选中它安装。

后续改代码（比如换界面文字）只要重新 Commit，Actions 会自动跑一遍，再去 Artifacts 下新 IPA 覆盖安装即可，**同 Bundle ID 覆盖安装，localStorage 里的账目不会丢**。

## 本机（Windows）已经做过的事

- 网页端已改：`iosBridge()` 探测 `window.webkit.messageHandlers.backup`；备份优先走 iOS 桥，其次安卓桥，都没有就提示不支持；恢复走隐藏 `<input type=file>` + FileReader，读完仍走原来的校验覆盖流程。
- 已加 `viewport-fit=cover` 与安全区 CSS：顶部避让刘海/灵动岛，底部导航与悬浮按钮抬高 `safe-area-inset-bottom`。
- 已在本机 Edge 里跑过改造后的 index.html，页面与脚本正常（无 JS 报错）。

## 常见报错对照

| 现象 | 原因 / 处理 |
| --- | --- |
| Actions 里 `xcodegen: command not found` | 用 workflow 自带的 `brew install xcodegen` 步骤，别删 |
| `error: Building for iOS, but the linked framework ...` | 说明多引了模拟器架构，确认 `-sdk iphoneos -arch arm64` 没被改 |
| Artifacts 里没有 IPA | 看 "Ad-hoc sign and package IPA" 这步日志，多半是 `build/Release-iphoneos/LedgerBook.app` 路径没生成（`-target` 笔误） |
| TrollStore 装完闪退 | iOS 版本低于 14.0，或装的是 x86 包；本项目固定 arm64 |
| 打开一片空白 | `www` 没被当成文件夹引用打进包，检查 project.yml 里 `type: folder` |
| 弹窗不显示 | WKUIDelegate 三个回调缺失，本项目已实现 |
| 底部按钮被小白条挡住 | 安全区 CSS 被覆盖了，恢复 `calc(62px + env(safe-area-inset-bottom))` |

## 本地预览（不装机也能看界面）

直接用浏览器打开 `LedgerApp/www/index.html`，功能与手机上一致，只是数据存到浏览器 localStorage、备份按钮会提示"当前环境不支持文件备份"。
## v2.0 新增（2026-12-10）

- 生成工资条图片：月份详情页 →「生成工资条图片」，是 750×2 的高清 PNG，走系统分享面板，可存相册/发微信。
- 生成借条：每笔借支右侧「生成借条」，金额自动转大写，含借款人、事由、承诺条款与签字位。
- 垫资报销台账：新增「垫资」标签页，逐笔记录垫付的费用（日期/类形/事由/票据照片），未报销合计常驻顶部。
- 一键报销单：勾选若干笔 →「生成报销单」，输出 A4 比例的报销单图片，含序号、日期、类别、事由、金额、合计、大写、签字区，直接发微信给报销人。
- 拍照存票据：记一笔垫资时可拍照或从相册选图，图片压缩到 900px 后存本机，不上传。
- 设置页新增姓名/单位，用于单据落款。

> 说明：出图用的是 HTML Canvas 手绘（不引第三方库，离线可用），原生侧新增 `shareImage` 桥，只负责把 PNG 写入临时目录并弹分享面板。
