# CF Manager — Cloudflare 管理 App（巨魔 / TrollStore）

iOS 15.0+ 原生 SwiftUI App，未签名 IPA，专为巨魔（TrollStore）安装设计。当前版本 **v2.0.0 (6)**，Bundle ID `com.cloudflare.manager`，覆盖安装保留原账号与设置。

> 兼容基线：iPhone XS Max、iOS 15.3.1、414pt 宽度、深色/浅色模式。代码只使用 iOS 15 及以下 API；v2.0.0 的完整真机回归清单见文末，未逐项真机确认前不要把 CI 通过等同于真机全部通过。

## 功能总览

### 账号、安全与工具

- **多账号**：添加、切换、编辑、删除多个 Cloudflare 账号；支持 API Token 与 Global API Key。
- **钥匙串存储**：Token / Global API Key 存 iOS 钥匙串；旧版 UserDefaults 凭证首次启动自动迁移，验证成功后清除明文，失败时保留旧凭证并提示。
- **应用锁**：Face ID / Touch ID / 设备密码，默认关闭；可设置立即、1 分钟、5 分钟后锁定，切后台遮挡内容。
- **完整分页**：Zone、DNS、账号、规则、证书、生态资源等取完所有页；KV 键用游标继续加载，分页循环有上限和重复游标保护。
- **全局搜索**（更多 → 工具 → 全局搜索）：跨全部已保存账号搜索域名、DNS、Worker、KV、Pages、R2、Queues、D1、Tunnel、Access、Turnstile、Email 规则等；单账号失败不拖垮全部。
- **操作历史与 DNS 快照**（更多 → 工具 → 操作历史与 DNS 快照）：DNS 变更前自动快照，可查看对比、安全恢复或完整恢复；清缓存、删 Worker/KV 等不可恢复操作明确标注。历史只存本机，不记录 Secret 值。
- **健康总览**（更多 → 健康总览）：域名状态、DNS 指向、HTTPS 探活、证书到期、Workers 请求/错误、KV/R2 数量与可得用量、Tunnel 在线、Email 状态、域名到期与免费额度提示；异常置顶，单项失败不拖垮整页。
- **Token 权限自检**（更多 → 设置、安全与远程日志 → Token 权限自检）：只读探测各接口权限，并列出全部写操作所需权限名。
- **版本检查**：设置页显示当前版本，检查 GitHub Release 新版并打开下载页。
- **中文系统菜单**：App 带 `zh-Hans` 本地化，长按文字的复制、全选、粘贴等系统菜单显示中文。
- **外观**：跟随系统 / 浅色 / 深色。

### DNS 与域名

- Zone 列表、搜索、下拉刷新、凭证连通性检测。
- DNS 记录新增、编辑、删除、类型/TTL/优先级/代理开关；按名称、内容、类型搜索。
- 多选批量删除；BIND 格式批量导入与导出备份。
- 一键清除全部缓存、按 URL 精确清缓存。
- 域名设置：暂停/恢复解析、开发模式、SSL 模式、Always Use HTTPS、自动 HTTPS 重写、IPv6 等。
- **域名工具**（更多 → 域名工具，或域名详情菜单）：DDNS 公网 IPv4/IPv6 获取、选已有 A/AAAA 一键更新与常用收藏、批量切换 IP、VPS/GitHub Pages/邮箱记录模板（冲突预览，不静默覆盖）、邮箱体检（MX/SPF/DKIM/DMARC）、多解析器 DNS 传播检测、域名资产与 Registrar 到期只读。

### 安全、SSL 与规则

- 安全与应急：Under Attack、安全级别、IP 访问规则、Zone Lockdown。
- SSL 与证书：DNSSEC 与 DS 记录、通用 SSL、证书包状态、Origin CA 查看/吊销、CAA 记录。
- 缓存与性能：缓存级别、浏览器 TTL、Brotli/HTTP3/0-RTT/Early Hints/Rocket Loader、Polish/Mirage、Cache Rules。
- **现代规则**（更多 → 现代规则）：WAF 自定义、限流、Redirect、Transform URL/请求头/响应头；表达式、动作、启停、排序、保存回读与原规则集备份。
- 旧 Firewall Rules / Page Rules 保留兼容，界面明确标注「旧式」；新规则优先用现代规则。
- **IP 列表**：账号级列表与条目批量增删。
- **Turnstile**：站点增删改、轮换 secret；secret 只显示一次，不进远程日志或操作历史。

### Workers 与 KV

- Workers 脚本列表、源码查看/在线编辑部署、路由、自定义域名、删除脚本。
- Bindings 查看/新增/编辑/删除，保存时保留未知字段与 Secrets；环境变量 / Secrets 只写不回显。
- Cron 定时触发、版本与部署记录、回滚、Tail 实时日志、调用指标。
- 新建 Worker 模板、部署前检查、在线发送测试请求。
- **资源清理向导**（Worker 详情）：列出路由、自定义域名、Cron、Secrets、Bindings 与 KV/R2/D1/Queue 独立资源，逐项勾选、预览、按安全顺序清理；独立资源默认不删，Zone 和普通 DNS 永不删除。
- KV 命名空间与键值增删改查；键列表游标分页。

### Pages / R2 / Queues / D1

- **Pages**：项目详情、部署列表、重试部署、生产回滚、自定义域名与验证状态、Production/Preview 环境变量与 Secrets、生产分支与构建配置。
- **R2**：桶新建/删除、r2.dev 公开开关、自定义域名、CORS/生命周期规则、事件通知只读。
- **R2 对象**：浏览、上传、下载、删除、复制链接。Cloudflare 管理 API 不能直接操作对象，必须另填 R2 S3 凭证，见下文。
- **Queues**：新建/删除、积压指标、清空消息、暂停/恢复投递、延迟与保留期、Worker 消费者增删。
- **D1**：新建/删除（输入名称确认）、大小与表结构、SQL 控制台（参数、多语句、危险 SQL 二次确认、结果横滑、查询历史本机保存）、导入 SQL 文件。

### Email、Zero Trust、分析与审计

- **Email Routing**：启用/停用、所需 MX/TXT 检查与一键补齐、目标地址增删与验证状态、转发规则增删改与启停、Catch-all 修改。
- **Tunnel / Zero Trust**：Tunnel 列表/新建/删除、连接器、公开主机名 ingress 编辑（预览与原配置备份）、私有路由、Access 应用与策略增删改、Gateway/设备/组织只读概览逐项降级。
- **Zone 分析**：24 小时 / 7 天 / 30 天请求、带宽、缓存命中、状态码、国家、热门路径，自绘图表。
- **账号审计日志**：分页、按操作者邮箱和动作类型筛选。

## 安装

1. 打开仓库 **Releases**，下载最新版 `CF-Manager-v2.0.0.ipa`（以后版本文件名同样带版本号）。
2. 把 IPA 传到 iPhone，用 **TrollStore** 覆盖安装。Bundle ID 不变，原账号、钥匙串凭证和设置会保留。
3. 首次打开如提示钥匙串迁移或凭证读取不到，先不要删除 App；到账号管理查看提示，必要时重新编辑保存该账号。

推送到 `main` 后，GitHub Actions 会自动构建未签名 IPA、上传 Artifact，并创建或更新对应版本 Release。Actions 的 Artifacts 里也有同名 IPA，保留 30 天。

## 配置凭证

推荐使用 **API Token**，按实际用到的功能给最小权限；只读使用就只给 Read，需要修改再给对应 Edit。

- Cloudflare 控制台 → 我的个人资料 → API 令牌 → 创建令牌。
- 复制令牌粘贴进 App 保存；不要把 Token、Global API Key、R2 Secret 发到聊天或写进仓库。
- Global API Key 权限极高，只建议在自己的设备上临时使用；能用 Token 就不用 Global Key。
- 点左上角人像图标管理账号；点账号切换，左滑编辑或删除。删除本机账号只删手机上的保存信息和钥匙串凭证，不删 Cloudflare 账号本身。

## 权限矩阵

下表是 Cloudflare API Token 的权限名。App 内 Token 自检会只读探测 Read 类接口；写权限无法靠只读接口证明，写操作报 `10000` 时按表补 Edit。

| 功能 | 读取 | 修改 |
|---|---|---|
| 域名列表、域名详情 | `Zone - Zone - Read` | 暂停/恢复解析需 `Zone - Zone - Edit` |
| DNS 记录、DDNS、批量切换、模板 | `Zone - DNS - Read` | `Zone - DNS - Edit` |
| 清缓存 | — | `Zone - Cache Purge - Clear` |
| 域名设置、SSL 模式、性能开关 | `Zone - Zone Settings - Read` | `Zone - Zone Settings - Edit` |
| 旧防火墙、IP 访问规则、Zone Lockdown | `Zone - Firewall Services - Read` | `Zone - Firewall Services - Edit` |
| 旧 Page Rules | `Zone - Page Rules - Read` | `Zone - Page Rules - Edit` |
| DNSSEC | `Zone - DNSSEC - Read` | `Zone - DNSSEC - Edit` |
| 通用 SSL、证书包、CAA 相关设置 | `Zone - SSL and Certificates - Read` | `Zone - SSL and Certificates - Edit` |
| Origin CA 证书 | `Origin CA - Read` | 吊销需 `Origin CA - Edit` |
| Cache Rules | `Zone - Cache Rules - Read` | `Zone - Cache Rules - Edit` |
| 现代 WAF 自定义规则 | `Zone - Zone WAF - Read` | `Zone - Zone WAF - Edit` |
| 限流规则 | `Zone - Rate Limiting - Read` | `Zone - Rate Limiting - Edit` |
| Redirect / Transform Rules | `Zone - Transform Rules - Read` | `Zone - Transform Rules - Edit` |
| Email Routing 与目标地址 | `Zone - Email Routing - Read` | `Zone - Email Routing - Edit` |
| Zone 分析、流量统计 | `Zone - Analytics - Read` | — |
| Workers 脚本、源码、Bindings、Secrets、Cron、自定义域名、版本/部署 | `Account - Workers Scripts - Read` | `Account - Workers Scripts - Edit` |
| Workers 路由 | `Zone - Workers Routes - Read` | `Zone - Workers Routes - Edit` |
| Workers Tail 实时日志 | `Account - Workers Tail - Read` | 创建 Tail 会话按接口要求，权限不足时页面会提示 |
| Workers / R2 用量指标 | `Account - Account Analytics - Read` | — |
| KV 命名空间与键值 | `Account - Workers KV Storage - Read` | `Account - Workers KV Storage - Edit` |
| Pages 项目、部署、域名、变量 | `Account - Cloudflare Pages - Read` | `Account - Cloudflare Pages - Edit` |
| R2 桶、域名、CORS、生命周期 | `Account - Workers R2 Storage - Read` | `Account - Workers R2 Storage - Edit` |
| R2 对象浏览/上传/下载/删除 | 单独 R2 S3 令牌 Object Read | 单独 R2 S3 令牌 Object Read & Write |
| Queues、消费者、指标 | `Account - Queues - Read` | `Account - Queues - Edit` |
| D1 数据库、表结构、SQL 查询 | `Account - D1 - Read` | 新建/删除/导入/写入 SQL 需 `Account - D1 - Edit` |
| Tunnel、连接器、ingress、私有路由 | `Account - Cloudflare Tunnel - Read` | `Account - Cloudflare Tunnel - Edit` |
| Access 应用与策略 | `Account - Access: Apps and Policies - Read` | `Account - Access: Apps and Policies - Edit` |
| Gateway / 设备 / 组织概览 | `Account - Zero Trust - Read`（按套餐与接口逐项降级） | 本 App 只读 |
| IP 列表与条目 | `Account - Account Filter Lists - Read` | `Account - Account Filter Lists - Edit` |
| Turnstile 站点 | `Account - Account Turnstile - Read` | `Account - Account Turnstile - Edit` |
| Registrar 域名与到期 | `Account - Registrar - Read` | 本 App 只读 |
| 账号审计日志 | `Account - Account Audit Logs - Read` | — |
| Token 自检 | 无需额外权限，只读探测 | — |

## R2 对象令牌说明

R2 桶管理走 Cloudflare 管理 API，但对象列表、上传、下载、删除走 S3 兼容接口，需要单独的 R2 API 令牌：

1. Cloudflare 控制台 → R2 → 管理 R2 API 令牌 → 创建令牌，权限选 **Object Read & Write**，范围尽量只选需要的桶。
2. 在 App 里打开「更多 → R2 存储桶 → 桶详情 → 对象」，填 Access Key ID 与 Secret Access Key。
3. 凭证存 iOS 钥匙串，不进远程日志和操作历史；不要把 Secret 发到聊天。
4. 当前单文件上传上限 500MB。删除桶前必须先清空对象，非空桶会被 Cloudflare 拒绝。

## 远程日志与隐私

远程日志默认开启，上报到独立域名 **`cflogs.susu888.us.ci`**，与 CatFlix 日志、MuseBridge 中继分开。用途是出问题时 Muse 能按设备号自己查，不用你发日志文件。

- 只上报：启动、页面、操作成功/失败、Cloudflare HTTP 状态与错误码、耗时、数量、App 版本、iOS 版本、设备型号。
- 不上报：Token、Global API Key、R2 Secret、DNS 记录值、Worker 源码、KV 值、Secrets、邮箱地址、SQL、搜索词、R2 对象键、完整请求体。
- 接口路径在日志里会脱敏，资源 ID、名称等未知路径段统一变成 `:id`，查询参数不记录。
- 断网时在本机队列排队，恢复后补发；队列有上限，旧日志会先丢。
- 设置页可关闭自动上报、修改 endpoint、复制设备号、看待发数量与最近成功/失败、发送测试日志。
- 上报令牌只经 GitHub Actions Secret 注入构建，不在公开仓库源码里。自己 fork 构建时如未设置 Secret，App 仍可运行，日志只留在本机队列并在设置页提示未注入。

## 危险操作保护

- 左滑删除、吊销、停用等操作统一先弹二次确认，不会一滑就执行。
- DNS 单条/批量删除、导入、DDNS、批量切换 IP、模板应用前保存快照；完整恢复会删除快照外记录，必须确认。
- 资源清理向导逐项勾选并预览；独立 KV/R2/D1/Queue 默认不删。
- D1 删除需输入名称确认，危险 SQL 二次确认；Queues 清空、R2 删桶、Tunnel 删除、Turnstile 轮换 secret 等都有明确确认文案。
- 权限不足、套餐不支持或接口未开通时，页面逐项提示，不应整页空白或拖垮其他功能。

## 已知限制

- 本地管理（locally-managed）Tunnel 不能通过 API 远程编辑 ingress，页面会提示；远程管理 Tunnel 才可编辑。
- Access 复杂 include/exclude/require 条件用 JSON 编辑；Gateway、设备、组织为只读概览，套餐或权限不足时逐项降级。
- 免费版 Zone 分析明细时间窗口有限，超出时降级为最近 24 小时并在页面注明。
- Registrar 只读；无权限或域名不在 Cloudflare Registrar 时显示降级提示。
- Turnstile secret、Tunnel token 只显示一次，App 不保存；请当场复制到安全位置。
- R2 对象单文件上限 500MB；D1 导入上限 100MB；CORS/生命周期为 JSON 整体替换，保存前请核对。
- Queues 消费者只支持 Worker 类型；健康总览的 Queues 积压汇总前 20 个队列。
- Workers 没有独立启停开关，绑定路由即生效，删除路由即停用。
- 远程日志 endpoint 改到自建服务时，需要服务端实现相同 ingest 接口并接受构建注入的上报令牌；普通用户不要改。

## 常见问题

| 现象 | 处理 |
|---|---|
| 巨魔提示安装失败 | 确认下载的是 Release 里的 `.ipa` 文件，不是源码 zip；最低 iOS 15.0 |
| App 里没有域名 | Token 缺 `Zone:Read`、资源范围没选对，或账号下没有域名；到设置页跑 Token 自检 |
| 某页为空或报 10000 | 多为权限不足或产品未开通；按权限矩阵补 Read/Edit，再跑 Token 自检 |
| Workers 源码加载/保存失败 | 检查 Workers Scripts Read/Edit；保存报 SyntaxError 是代码语法被 Cloudflare 拒绝 |
| KV 键很多加载慢 | 键列表游标分页，点「加载更多键」继续；搜索只搜已加载键 |
| R2 对象页提示需要 S3 凭证 | 按上文创建 R2 Object Read & Write 令牌，填进桶详情对象页 |
| 删除 R2 桶失败 | 桶必须为空；先删完对象，或检查 Workers R2 Storage Edit |
| 远程日志待发不降 | 看设置页最近失败；检查网络、endpoint 是否被改、构建是否注入上报令牌 |
| 长按菜单还是英文 | 确认装的是 v1.1.0 以后版本；v2.0.0 带 zh-Hans，菜单应为复制/全选 |
| CAA 自动添加失败 | 少数账号禁止 API 写 CAA，可在 DNS 页面手动新增 CAA 记录 |

## 本地构建（有 Mac 时）

```bash
chmod +x build-local.sh
./build-local.sh
```

输出：`build/CF-Manager-v<版本>.ipa`。本地构建不注入远程日志上报令牌，日志会留在本机队列。

## 源码结构

项目为 SwiftUI + MVVM，用 XcodeGen 生成工程；`project.yml` 的 `sources` 指向整个 `CloudflareManager` 目录，新增 `.swift` 文件自动纳入。

```
CloudflareManager/
├── Models/       # 账号、Zone/DNS、Workers、生态、数据平台、Batch4 模型
├── Services/     # Cloudflare API 分文件、钥匙串、应用锁、历史快照、远程日志、R2 S3
├── ViewModels/   # Zone/DNS、Workers、增强、高级与生态逻辑
├── Views/        # 全部界面：DNS、Workers、KV、更多、健康、搜索、历史、设置等
└── zh-Hans.lproj # 中文系统菜单本地化
```

## v2.0.0 真机回归清单

覆盖安装后逐项确认；发现问题时说清页面和现象，Muse 先查远程日志。

- [ ] 覆盖安装后原账号还在，能切换账号；冷启动不丢凭证。
- [ ] 应用锁开启/关闭、立即/1 分钟/5 分钟锁定、切后台遮挡、Face ID/密码解锁。
- [ ] 深色与浅色各看一遍主要页面，414pt 宽度无裁切、文字不重叠。
- [ ] 长按 Worker 源码、DNS 导出文本，菜单是中文「复制/全选」。
- [ ] DNS 列表、搜索、新增/编辑/单删确认、批量删除、导入导出、清缓存。
- [ ] 操作历史能看快照对比，安全恢复与完整恢复确认文案正确。
- [ ] 全局搜索跨账号有结果，单账号无权限时不拖垮全部。
- [ ] 健康总览能加载，异常项有提示，单项失败不空白。
- [ ] Workers 源码、Bindings、Secrets、Cron、路由停用确认、自定义域名、版本回滚、Tail、指标、新建、在线测试、清理向导预览。
- [ ] KV 命名空间删除确认、键分页加载、键删除确认、键值读写。
- [ ] Pages 部署/重试/回滚/域名/变量；R2 桶/域名/CORS/生命周期/对象；Queues 指标/清空/消费者；D1 表结构/SQL/导入。
- [ ] 域名工具 DDNS/批量 IP/模板冲突预览/邮箱体检/传播检测/到期信息。
- [ ] Email Routing 状态、目标地址、规则、Catch-all；邮箱不进远程日志。
- [ ] Tunnel/Access/IP 列表/Turnstile/现代规则/分析/审计各打开一遍，无权限时提示清楚。
- [ ] 旧 Firewall/Page Rules 标注旧式，删除有二次确认。
- [ ] 断网打开与操作有错误提示，恢复网络后远程日志待发下降；设置页发送测试成功。
- [ ] Token 自检能跑完，失败项能对上权限矩阵；检查新版显示 v2.0.0。
- [ ] 空数据账号、超长列表、切账号后页面刷新正常，返回路径正常。

### 授权说明

原仓库未附带 LICENSE 文件。本项目为个人自用 / 学习改造；如需公开发布或商用，请先与原作者确认授权。
