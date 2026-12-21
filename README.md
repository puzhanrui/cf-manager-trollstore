# CF Manager — Cloudflare 管理 App（巨魔 / TrollStore）

iOS 15.0+ 原生 SwiftUI App，未签名 IPA，专为巨魔（TrollStore）安装设计。

## 功能

- **多账号管理**：添加 / 切换 / 编辑 / 删除多个 Cloudflare 账号，凭证互相隔离
- API Token / Global API Key 双认证（凭证仅保存在本机）
- 域名（Zone）列表、搜索、下拉刷新、凭证连通性检测
- DNS 记录新增、编辑、删除、类型/TTL/优先级/代理开关
- **DNS 增强**：按名称/内容/类型搜索、全选批量删除、BIND 格式批量导入与导出备份
- 一键清除指定域名的全部缓存，以及**按 URL 精确清缓存**
- **域名设置**：暂停/恢复解析、开发模式、SSL 加密模式、Always Use HTTPS、自动 HTTPS 重写、IPv6 开关
- **安全与规则**：近 7 天流量概览（请求/缓存/带宽/威胁）、防火墙规则增删改、Page Rules 管理
- **Workers 管理**（底部 Workers 标签）：脚本列表、**源码在线编辑与部署**、路由绑定/停用/删除、脚本删除
- **Workers 增强**：环境变量 / Secrets 管理（增改删）
- **KV 存储**（底部 KV 标签）：命名空间管理、键值读写删

> 兼容：iOS 15.0+，已在 **iOS 15.3.1 + TrollStore** 环境验证。新增功能仅使用 iOS 15 及以下的 API。

## 从零拿到 IPA（无需 Mac）

### 1. 建 GitHub 仓库

登录 GitHub → New repository → 起个名字（如 `cf-manager`）→ **不要勾选** README / .gitignore / license，直接创建空仓库。

### 2. 上传全部源码

必须用 git 命令行上传（GitHub 网页拖拽容易漏掉 `.github` 隐藏目录）：

```bash
cd CloudflareManager
git init
git add -A
git commit -m "init"
git branch -M main
git remote add origin https://github.com/你的用户名/cf-manager.git
git push -u origin main
```

> 如果不想装 git，也可以把本目录压缩后用 GitHub Desktop 拖入，务必确认 `.github/workflows/build-ipa.yml` 在仓库里。

### 3. 云端编译

打开仓库页面 → **Actions** 标签 → 左侧点 `Build TrollStore IPA` → 右上角 **Run workflow** → 绿色按钮。

等待约 3–8 分钟，跑完后进入该次运行详情页，页面最下方 **Artifacts** 里下载
`CloudflareManager-TrollStore-IPA`（zip 包）。

> 已验证可用：macOS 云端 runner 使用 `macos-latest`，构建约 1 分钟完成。

### 4. 安装到手机

解压 zip 得到 `CloudflareManager.ipa` → 传到 iPhone → 打开 **TrollStore** → 选择该 IPA 安装。

iOS 15.3 在巨魔支持范围内。安装后桌面出现 **CF Manager**。

### 5. 配置凭证

打开 App，推荐用 **API Token**：

- Cloudflare 控制台 → 我的个人资料 → API 令牌 → 创建令牌
- 建议权限：`Zone - Zone - Read`、`Zone - DNS - Edit`、`Zone - Cache Purge - Clear`
- 复制令牌粘贴进 App 保存即可

### 多账号用法

- 点左上角**人像图标**打开账号管理
- 点「添加账号」填写名称和凭证；给每个账号起个好记的名字（如「主账号」「公司账号」）
- 在列表中点某个账号即切换过去；左滑可编辑或删除
- 老版本保存的单账号凭证会在首次启动时自动迁移为「默认账号」，不会丢失

### Workers 用法

- 底部切到 **Workers** 标签，查看当前账户下的全部脚本；多账户时点顶部账户名切换
- 点脚本 → 「加载源码」查看完整代码，长按可复制
- **编辑源码**：源码下方点「编辑源码」→ 直接改代码 → 保存并部署
  - 保存时会自动读取并保留脚本现有的环境变量（bindings）和兼容性日期，不会清空
  - 支持 ES module（`export default`）脚本，自动用 `application/javascript+module` 格式上传
  - 部署后立即生效，建议改之前先复制备份原源码
- 点右上角 ➕ 新增路由：选域名 → 填匹配规则（如 `www.example.com/*`）→ 填脚本名 → 启用
- 在路由列表左滑即可「停用」（删除路由）；脚本详情页底部可删除脚本
- 如果账号下有多个 Cloudflare 账户，脚本列表顶部会显示账户切换入口

> 注意：Workers 脚本没有独立的"启用/禁用"开关，绑定路由即生效，删除路由即停用。

### 本次新增功能用法

**DNS 增强**（DNS 标签 → 进入某个域名）
- 顶部搜索框可按名称 / 内容 / 类型过滤记录
- 点左上角「选择」进入多选，全选后可批量删除
- 工具栏 ⬆⬇ 图标打开「批量导入 / 导出」：
  - 导入：粘贴 BIND / zone 文件文本，自动识别 `$ORIGIN`、`$TTL`、`@`、相对名称、MX/SRV 优先级，逐条创建并汇总结果
  - 导出：将当前全部记录生成 BIND 文本，可一键复制备份

**域名设置**（DNS 标签 → 进入域名 → 齿轮图标 ⚙）
- 暂停 / 恢复整个域名的 DNS 解析；切换开发模式、SSL 模式、Always Use HTTPS 等开关

**安全与规则**（DNS 标签 → 进入域名 → 盾牌图标 🛡）
- 近 7 天流量概览、防火墙规则新建/删除、Page Rules 新建/删除/点按切换启用状态
- 「按 URL 清除缓存」可精确清除指定资源

**Workers Secrets**（Workers → 点某个脚本 → 环境变量 / Secrets）
- 新增 / 修改 / 删除变量；变量值不会回显，同名保存即覆盖

**KV 存储**（底部 KV 标签）
- 新建 / 删除命名空间；进入命名空间后新增 / 修改 / 删除键值

### 新增功能所需 Token 权限

在原有权限基础上，按需追加（或在「我的个人资料 → API 令牌」创建专用 Token）：

| 功能 | 需要的权限 |
|---|---|
| 域名设置 | `Zone - Zone - Edit`、`Zone - Settings - Edit` |
| 防火墙规则 | `Zone - Firewall Rules - Edit` |
| Page Rules | `Zone - Page Rules - Edit` |
| 流量统计 | `Zone - Analytics - Read`（原 Zone Analytics） |
| 按 URL 清缓存 | `Zone - Cache Purge - Clear`（已包含） |
| Workers Secrets | `Workers Scripts - Edit` |
| KV 命名空间 | `Workers KV Storage - Edit` |

> 使用 Global API Key 时拥有全部权限，无需单独配置，但权限极高，公共设备上慎用。

## 常见问题

| 现象 | 处理 |
|---|---|
| Actions 页面没有构建按钮 | `.github/workflows/build-ipa.yml` 没上传成功，重新用 git 推一遍 |
| 构建失败 | 点进红色 run 看日志；多数是 workflow 文件缺失或 Xcode 版本问题 |
| 巨魔提示安装失败 | 确认 IPA 是解压后的 `.ipa` 文件，且巨魔本身已正确安装 |
| App 里没有域名 | 凭证权限不足，或 Token 所属账户下没有域名；点右上角盾牌图标检测 |
| 清缓存/改记录报错 | 检查 Token 是否包含 DNS 编辑和缓存清除权限 |
| Workers 页提示 10000 | Token 缺少 Workers Scripts Read / Workers Routes Read 权限 |
| Workers 源码加载失败 | 确认 Token 有 Workers Scripts Read 权限；脚本名含特殊字符时接口会做 URL 编码 |
| 保存源码报 10021 SyntaxError | 代码语法有误，Cloudflare 拒绝部署；检查括号、import 路径后再试 |
| 保存源码报 10000/10003 | Token 缺少 Workers Scripts Write 权限，需重新生成 Token |
| 域名设置/防火墙/Page Rules 报 10000 | Token 缺少对应 Edit 权限，见上方「新增功能所需 Token 权限」 |
| KV 标签为空或报错 | Token 缺少 Workers KV Storage 权限，或账户下无 KV 命名空间 |
| 流量统计显示「暂无数据」 | Token 缺少 Analytics 读取权限，或该域名流量过低 |

## 本地构建（有 Mac 时）

```bash
chmod +x build-local.sh
./build-local.sh
```

输出：`build/CloudflareManager.ipa`

## 安全说明

所有账号凭证存在 App 沙箱的 UserDefaults 中（旧版单账号数据会自动迁移），不会发送到任何第三方服务器，
仅用于直连 `api.cloudflare.com`。Global API Key 权限极高，公共设备上慎用。

## 源码结构与二次开发

项目为 SwiftUI + MVVM，用 XcodeGen 生成工程（`project.yml` 的 `sources` 指向整个 `CloudflareManager` 目录，**新增 .swift 文件会自动纳入，无需改工程配置**）。

```
CloudflareManager/
├── Models/
│   ├── AccountModels.swift        # 账号、凭证存储
│   ├── CloudflareModels.swift     # Zone / DNS / API 信封
│   ├── WorkerModels.swift         # Workers / 路由 / 上传 metadata
│   └── EnhancedModels.swift       # 新增：设置值/BIND解析/防火墙/PageRules/统计/Secrets/KV
├── Services/
│   ├── CloudflareAPI.swift        # 核心请求构造与基础接口
│   └── CloudflareAPI+Enhanced.swift # 新增：DNS批量/设置/安全/Secrets/KV 接口
├── ViewModels/
│   ├── ViewModels.swift           # Zone / DNS 列表逻辑
│   ├── WorkersViewModel.swift     # Workers 逻辑
│   └── EnhancedViewModels.swift   # 新增：设置/安全/Secrets/KV 逻辑
└── Views/                         # 全部界面（新增 *ImportView / *SettingsView / SecurityView / KVView / SecretsView）
```

扩展一个新功能的标准做法：
1. 在 `Models/` 加数据结构（`Codable` + `Identifiable`）
2. 在 `CloudflareAPI*.swift` 加接口，复用 `makeRequest` / `perform` / `decodeFull` / `validateOnly`
3. 在 `ViewModels/` 加 `@MainActor ObservableObject`
4. 在 `Views/` 加界面并接到 `RootView` 或对应详情页的入口

### 授权说明

原仓库未附带 LICENSE 文件。本项目为个人自用 / 学习改造；如需公开发布或商用，请先与原作者确认授权。
