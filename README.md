# CF Manager — Cloudflare 管理 App（巨魔 / TrollStore）

iOS 15.0+ 原生 SwiftUI App，未签名 IPA，专为巨魔（TrollStore）安装设计。

## 功能

- **多账号管理**：添加 / 切换 / 编辑 / 删除多个 Cloudflare 账号，凭证互相隔离
- API Token / Global API Key 双认证（v1.1.0 起凭证存 iOS 钥匙串，旧版自动迁移）
- 域名（Zone）列表、搜索、下拉刷新、凭证连通性检测
- DNS 记录新增、编辑、删除、类型/TTL/优先级/代理开关
- **DNS 增强**：按名称/内容/类型搜索、全选批量删除、BIND 格式批量导入与导出备份
- 一键清除指定域名的全部缓存，以及**按 URL 精确清缓存**
- **域名设置**：暂停/恢复解析、开发模式、SSL 加密模式、Always Use HTTPS、自动 HTTPS 重写、IPv6 开关
- **安全与规则**：近 7 天流量概览（请求/缓存/带宽/威胁）、防火墙规则增删改、Page Rules 管理
- **安全与应急**（域名设置 → 更多管理）：Under Attack 模式一键开关、安全级别、IP 访问规则（拦截/挑战/放行）、Zone Lockdown
- **SSL 与证书**（域名设置 → 更多管理）：DNSSEC 开关与 DS 记录、通用 SSL 开关、证书包状态、Origin CA 证书查看/吊销、CAA 记录管理
- **缓存与性能**（域名设置 → 更多管理）：缓存级别、浏览器缓存 TTL、Brotli/HTTP3/0-RTT/Early Hints/Rocket Loader、Polish/Mirage、Cache Rules 增删
- **Workers 管理**（底部 Workers 标签）：脚本列表、**源码在线编辑与部署**、路由绑定/停用/删除、脚本删除、Cron 定时触发管理
- **Workers 增强**：环境变量 / Secrets 管理（增改删）
- **KV 存储**（底部 KV 标签）：命名空间管理、键值读写删
- **更多**（底部更多标签）：Pages / R2 / Queues / D1、域名工具、Email Routing、现代规则、Tunnel/Zero Trust、IP 列表、Turnstile、分析与审计
- **深色模式**：跟随系统 / 浅色 / 深色（更多 → 设置、安全与远程日志）
- **Token 权限自检**：逐一探测凭证对各接口的权限，定位「功能不可用」原因
- **v1.1.0 安全底座**：钥匙串存储、Face ID/设备密码应用锁（默认关）、完整分页、KV 键游标加载
- **操作历史与 DNS 快照**（更多 → 操作历史）：DNS 变更前自动快照，可对比、安全恢复或完整恢复；清缓存、删 Worker/KV 明确标注不可恢复
- **全局搜索**（更多 → 全局搜索）：跨全部已保存账号搜索域名、DNS、Worker、KV 命名空间
- **远程日志**（更多 → 设置）：自动上报启动、页面、操作结果、Cloudflare 错误码和耗时到独立域名 `cflogs.susu888.us.ci`；endpoint 可改、设备号可复制、断网排队补发。只报事件和错误码，不报 Token、DNS 记录值、Worker 源码、KV 值或 Secrets
- **版本检查**：设置页显示当前版本并检查 GitHub Release 新版
- **v1.2.0 健康总览**（更多 → 健康总览）：域名状态、DNS 指向、HTTPS 探活、证书到期、Workers 近 24 小时请求/错误、KV/R2 数量与可得用量、免费额度提示；异常域名置顶，单项失败不拖垮整页
- **资源清理向导**（Worker 详情）：列出路由、自定义域名、Cron、Secrets、Bindings 与 KV/R2/D1/Queue 独立资源，逐项勾选、预览、按安全顺序清理；独立资源默认不删，Zone 和普通 DNS 永不删除
- **Workers 运维补全**：Bindings 查看/新增/编辑/删除（保留未知字段与 Secrets）、自定义域名增删、版本与部署记录、回滚、Tail 实时日志、调用指标、新建 Worker 模板、在线测试请求
- **v1.3.0 Pages 管理**（更多 → Pages 项目 → 项目详情）：部署列表、重试部署、生产回滚、自定义域名增删与验证状态、Production/Preview 环境变量与 Secrets（只写不回显）、生产分支与构建配置编辑
- **v1.3.0 R2 管理**（更多 → R2 存储桶）：新建/删除桶（非空接口拒绝）、r2.dev 公开开关、自定义域名、CORS/生命周期规则 JSON 编辑、事件通知只读；对象浏览/上传/下载/删除走 S3 兼容接口，需在桶详情里填 R2 S3 凭证（存钥匙串）
- **v1.3.0 Queues 管理**（更多 → Queues 队列）：新建/删除、积压指标、清空消息、暂停/恢复投递、延迟与保留期、Worker 消费者增删
- **v1.3.0 D1 数据库**（更多 → D1 数据库）：新建/删除（输入名称确认）、大小与实时表结构、SQL 控制台（参数、多语句、危险 SQL 二次确认、结果表格横滑、查询历史本机保存）、导入 SQL 文件
- **v1.4.0 域名工具**（更多 → 域名工具，或域名详情右上角菜单）：DDNS 公网 IP 获取与一键更新/常用收藏、批量切换 IP、VPS/GitHub Pages/邮箱记录模板（冲突预览不静默覆盖）、邮箱体检（MX/SPF/DKIM/DMARC）、多解析器 DNS 传播检测、域名资产与 Registrar 到期只读
- **v1.4.0 Email Routing**（更多 → Email Routing）：启用/停用、所需 MX/TXT 检查与一键补齐、目标地址增删与验证状态、转发规则增删改与启停、Catch-all 修改；邮箱地址不进远程日志
- **v1.4.0 Tunnel / Zero Trust**（更多 → Tunnel / Zero Trust）：Tunnel 列表/新建/删除、连接器、公开主机名 ingress 编辑（预览+原配置备份）、私有路由、Access 应用与策略增删改、Gateway/设备/组织只读概览逐项降级
- **v1.4.0 现代规则**（更多 → 现代规则）：WAF 自定义、限流、Redirect、Transform URL/请求头/响应头，表达式/动作/启停/排序、保存回读与原规则集备份；旧 Firewall/Page Rules 保留并标注旧式
- **v1.4.0 IP 列表与 Turnstile**（更多）：账号级列表与条目批量增删；Turnstile 站点增删改、轮换 secret（只显示一次，不进日志/历史）
- **v1.4.0 分析与审计**：Zone 分析 24h/7d/30d（请求/带宽/缓存命中/状态码/国家/热门路径，自绘图表）、账号审计日志分页与筛选；全局搜索扩展 Tunnel/Access/Turnstile/Email 规则，健康总览补 Tunnel 在线、Email 状态与域名到期，Token 自检补本批权限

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

等待约 3–8 分钟。推送到 `main` 后 CI 会自动创建/更新 GitHub Release，
在仓库 **Releases** 里下载带版本号的 `CF-Manager-v<版本>.ipa`；Actions 的 Artifacts 里也有同名 IPA。

> 已验证可用：macOS 云端 runner 使用 `macos-latest`，构建约 1 分钟完成。

### 4. 安装到手机

把 `CF-Manager-v<版本>.ipa` 传到 iPhone → 打开 **TrollStore** → 选择该 IPA 覆盖安装（保留原账号与设置）。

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
| 安全与应急（Under Attack / 安全级别） | `Zone - Zone Settings - Edit` |
| IP 访问规则 / Zone Lockdown | `Zone - Firewall Services - Edit` |
| DNSSEC | `Zone - DNSSEC - Edit` |
| 通用 SSL / 证书包 | `Zone - SSL and Certificates - Read`（修改需 Edit） |
| Origin CA 证书 | `Origin CA - Read`（吊销需 Edit，无权限不影响其他功能） |
| 缓存规则 Cache Rules | `Zone - Cache Rules - Edit`（或 `Zone - Zone - Edit`） |
| 缓存级别 / TTL / 压缩等 | `Zone - Settings - Edit` |
| Pages 项目 | `Cloudflare Pages - Read`（部署/域名/变量修改需 Edit） |
| R2 存储桶 | `Workers R2 Storage - Read`（建/删桶、域名、CORS、生命周期需 Edit；对象操作另需 R2 S3 令牌 Object Read & Write） |
| Queues 队列 | `Queues - Read`（新建/清空/消费者/暂停需 Edit） |
| D1 数据库 | `D1 - Read`（新建/删除/导入/SQL 写入需 Edit） |
| Cron 定时触发 | `Workers Scripts - Edit` |
| Workers 自定义域名 / 版本 / 部署 / Bindings | `Workers Scripts - Read`（修改与回滚需 Edit） |
| Workers Tail 实时日志 | `Workers Tail - Read`（或 Workers Scripts Edit） |
| Workers 调用指标 / R2 用量 | `Account Analytics - Read` |
| Token 权限自检 | 无需额外权限（仅只读探测） |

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
| 安全与应急 / SSL / 缓存页面部分为空 | 多为对应权限未授予；可到「更多 → 外观与 Token 自检」查看具体哪项失败 |
| Cache Rules 保存报错 | Token 缺少 Cache Rules 编辑权限；或表达式语法不被接受（可先用简单表达式测试） |
| Pages / R2 / Queues / D1 读取失败 | Token 未授予对应 Read 权限，或该账户未开通该产品 |
| R2 对象页提示需要 S3 凭证 | 管理 API 不能直接操作对象；到 Cloudflare 控制台 R2 → 管理 R2 API 令牌创建 Object Read & Write 令牌，把 Access Key ID 与 Secret 填进桶详情 → 对象页（存钥匙串，不要发聊天） |
| 删除 R2 桶失败 | 桶必须为空；先在对象页删完对象，或检查 Workers R2 Storage Edit 权限 |
| CAA 自动添加失败 | 少数账户禁止通过 API 写入 CAA，可在 DNS 页面手动新增 CAA 记录 |

## 本地构建（有 Mac 时）

```bash
chmod +x build-local.sh
./build-local.sh
```

输出：`build/CloudflareManager.ipa`

## 安全说明

账号 Token / Global API Key 存在 iOS 钥匙串中，账号名称等元数据存在本机；旧版 UserDefaults 凭证会在首次启动时自动迁移到钥匙串，迁移验证成功后清除明文，失败时保留旧凭证并在账号管理页提示。凭证只用于直连 `api.cloudflare.com`。Global API Key 权限极高，公共设备上慎用。

远程日志默认开启，只发送启动、页面、操作结果、Cloudflare 错误码、耗时、数量、App/iOS 版本和设备型号到独立域名 `cflogs.susu888.us.ci`，用于 Muse 自己排查问题；不发送 Token、Global Key、DNS 记录值、Worker 源码、KV 值、Secrets 或完整请求体。设置页可关闭、修改 endpoint、复制设备号和发送测试。

## 源码结构与二次开发

项目为 SwiftUI + MVVM，用 XcodeGen 生成工程（`project.yml` 的 `sources` 指向整个 `CloudflareManager` 目录，**新增 .swift 文件会自动纳入，无需改工程配置**）。

```
CloudflareManager/
├── Models/
│   ├── AccountModels.swift        # 账号、凭证存储
│   ├── CloudflareModels.swift     # Zone / DNS / API 信封
│   ├── WorkerModels.swift         # Workers / 路由 / 上传 metadata
│   ├── EnhancedModels.swift       # 设置值/BIND解析/防火墙/PageRules/统计/Secrets/KV
│   └── AdvancedModels.swift       # 新增：IP规则/Lockdown/DNSSEC/证书/缓存规则/Pages/R2/Queues/Cron
├── Services/
│   ├── CloudflareAPI.swift        # 核心请求构造与基础接口
│   ├── CloudflareAPI+Enhanced.swift # DNS批量/设置/安全/Secrets/KV 接口
│   └── CloudflareAPI+Advanced.swift # 新增：应急/SSL/缓存规则/生态/Token 接口
├── ViewModels/
│   ├── ViewModels.swift           # Zone / DNS 列表逻辑
│   ├── WorkersViewModel.swift     # Workers 逻辑
│   ├── EnhancedViewModels.swift   # 设置/安全/Secrets/KV 逻辑
│   └── AdvancedViewModels.swift   # 新增：安全应急/SSL/缓存/生态/Cron/Token自检逻辑
└── Views/                         # 全部界面（含 SecurityEmergencyView / SSLCertificatesView / CachePerformanceView / MoreView / SettingsView / WorkerCronView）
```

扩展一个新功能的标准做法：
1. 在 `Models/` 加数据结构（`Codable` + `Identifiable`）
2. 在 `CloudflareAPI*.swift` 加接口，复用 `makeRequest` / `perform` / `decodeFull` / `validateOnly`
3. 在 `ViewModels/` 加 `@MainActor ObservableObject`
4. 在 `Views/` 加界面并接到 `RootView` 或对应详情页的入口

### 授权说明

原仓库未附带 LICENSE 文件。本项目为个人自用 / 学习改造；如需公开发布或商用，请先与原作者确认授权。
