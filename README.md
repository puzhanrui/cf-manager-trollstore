# CF Manager — Cloudflare 管理 App（巨魔 / TrollStore）

iOS 15.0+ 原生 SwiftUI App，未签名 IPA，专为巨魔（TrollStore）安装设计。

## 功能

- **多账号管理**：添加 / 切换 / 编辑 / 删除多个 Cloudflare 账号，凭证互相隔离
- API Token / Global API Key 双认证（凭证仅保存在本机）
- 域名（Zone）列表、搜索、下拉刷新、凭证连通性检测
- DNS 记录新增、编辑、删除、类型/TTL/优先级/代理开关
- 一键清除指定域名的全部缓存
- **Workers 管理**（底部 Workers 标签）：脚本列表、**源码在线编辑与部署**、路由绑定/停用/删除、脚本删除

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

## 本地构建（有 Mac 时）

```bash
chmod +x build-local.sh
./build-local.sh
```

输出：`build/CloudflareManager.ipa`

## 安全说明

所有账号凭证存在 App 沙箱的 UserDefaults 中（旧版单账号数据会自动迁移），不会发送到任何第三方服务器，
仅用于直连 `api.cloudflare.com`。Global API Key 权限极高，公共设备上慎用。
