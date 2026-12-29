# SideStore 登录修复完整方案与使用指南（dev-local）

日期：2026-12-29。状态：方案已批准，7567 本地构建进行中；只本地提交，不推送 fork、不给上游提 PR（另行批准）。

## 一、问题全景（已核实，2026-12-29 GitHub 实查）

SideStore 现在登录/刷新会连环撞四关，来源各不相同：

| 关 | 现象 | 根因 | 修法归属 |
|---|---|---|---|
| 1 | -20970「账号信息不正确」 | 苹果 2026-12-25 起 GrandSlam 登录须声明来源 App 身份，未声明在验密码前拒绝。不是密码错 | 代码修复（sidesign dev-local） |
| 2 | -29004「环境不匹配」 | 约 2026-12-20 起苹果筛 anisette 身份，无序列号的约 11/12 被拒且被拒身份永不接受（SideInstaller v2.7.1 发布说明 + README） | 序列号覆盖（手动，默认步骤）+ 代码兜底（辅助）+ 换身份重试（最后手段）；fei 选 B 不加代码重试循环 |
| 3 | HTTP 503 | X-MMe-Client-Info 含 `macOS;`，须为 `Mac OS X;`（issue #1790） | 代码规范化（sidesign dev-local） |
| 4 | DeviceEndpointNotInitialized | LocalDevVPN 1.3.0+ 子网默认值 + remotepairingd 端口漂移（issue #1790） | 手动配置（指南第四节） |

上游现状：SideSign PR #13 被 SternXD 关闭并锁定（#14 原样重提亦被关闭锁定，维护者称与 #13 相同代码；不影响本地自用，但上游大概率不走 #13 路线，退役时按上游实际修法对齐），PR #15 仍开放（自称真机验证 + swift test 9/9）；SideStore develop（a6cb0e7b）子模块钉 SideSign 752d1ef（2026-10-13），日构建无修复。iloader v2.4.8（https://github.com/nab138/iloader/releases/tag/v2.4.8）、SideInstaller 2.7.1+（https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.1）、BariStore 1.7.1+（https://github.com/barismd/BariStore/releases/tag/v1.7.1，a-Shell 安装；发布说明未明写修 -20970，未核实），不在安装方案内，仅备选。

**红线**：-20970 不是密码错。不要反复试密码、不要改密码，试多了锁账号。

## 二、修复方案（dev-local 双仓）

7567 仓库：`/Users/delphia/Documents/data/workspace/github/sidestore` 与 `.../sidesign`，cloud=上游、origin=wtfdelphia fork。两仓统一本地分支 `dev-local`，本地提交不推送。

### 2.1 sidesign dev-local（基底 main 752d1ef）

以 SideSign PR #13 为基底（与 isideload 已验证修法同源，iloader 2.4.8 即此路），改动：

1. `Constants.swift`：新增 `clientAppName = "Xcode"`、`clientBundleID = "com.apple.dt.Xcode"`、`fallbackSerialNumber = "C02000000000"`。
2. `SideSignHeaders.swift`：GrandSlam 头结构加 clientAppName/clientBundleID 字段，Codable 向后兼容解码（旧存档缺字段时用默认值）。
3. `Authentication.swift`：
   - 请求头加 `X-Apple-Client-App-Name`、`X-Apple-I-Client-Bundle-Id`、`X-Apple-App-Info`、`X-Xcode-Version`（#13 自带四头）；
   - cpd 字典加 `"capp": clientAppName`（PR #15 缺此项，故不选 #15 为基底）；
   - `X-Apple-I-SRL-NO` 用 resolvedSerialNumber：anisette 序列号为空**或为 "0"** 时填兜底序列号（远端 anisette 常回 "0"，关键），辅助治 -29004，与生成身份时带序列号是否等价待验证，主修法见 4.3 第 3 步；
   - **X-MMe-Client-Info 规范化**（#13 自带，与 #1790 手动修法等价）：GrandSlam auth 请求发送前把 `<macOS;` 替换为 `<Mac OS X;`，治 503。注意范围仅 GrandSlam auth；刷新/开发者服务请求若仍带 `macOS;`，保留 #1790 手动 Override 作备份（4.3）；
   - sendAuthenticationRequest 带 xcodeVersion 参数。
4. `AuthDevices.swift`：调用点同步新参数。
5. 测试：#13 作者明说新测试从未跑过 `swift test`（CI 只跑 build）；本地 `swift test` 跑通是本次新验证项，不是已知结论。

身份声明选 Xcode 而非 SideStore：理由是与 isideload/iloader 同源、与现有 authApp=`com.apple.gs.xcode.auth` 及 User-Agent 一致。注：#15 不带 capp 自称真机已过，capp 不是必要条件，不以此贬 #15。

### 2.2 sidestore dev-local（基底 develop a6cb0e7b）

1. `Dependencies/SideSign` 子模块指向本地 sidesign dev-local 提交；构建报告写明 path 覆盖写在哪个文件、对应 commit hash，保证可复现与回滚不漏。**基底差异风险**：#13 真机验证在 xcode-27 分支 SideStore 0.7.0，非 develop a6cb0e7b；`sendAuthenticationRequest` 签名变更须确认 develop 侧所有调用点编过且行为一致，构建报告写明。
2. `Dependencies/minimuxer` 按 .gitmodules 拉取（develop 分支），依赖走 7567 Clash 127.0.0.1:7897。
3. 只 bump 版本号/build 号真机区分新旧；**Bundle ID、App Group、Team 相关 entitlements 一律不动**，否则覆盖安装变新装、数据丢失。
4. 7567 Xcode 26.3 构建 adhoc IPA（appex 先签、entitlements 嵌入，与 Hamster 同路子）。
5. 指南文档入仓：`docs/dev-local-20970-fix.md`，与本文件同源。

### 2.3 不做的事

- 不推送 origin、不给上游提 PR（fei 另行批准）。
- 不改 LocalDevVPN 代码（不在仓库范围，只写配置指南）。
- 不动 anisette 默认服务器/自动轮换的默认值（不确定收益，只写指南推荐配置）。
- 不登录 fei 账号做测试，登录验收由 fei 真机完成。

## 三、安装指南

修复版 SideStore 本身要用已修复工具安装（鸡生蛋），二选一：

- **iloader 2.4.8**（7567 是 macOS，直接跑；README 明示 Import any IPA）：连接 iPhone，导入修复版 IPA，用**与现装 SideStore 相同的 Apple ID** 覆盖安装。
- **SideInstaller 2.7.3 及以上**（手机端，当前最新 2.7.4）：同 Apple ID 覆盖安装；v2.7.3 发布说明（https://github.com/FrizzleM/SideInstaller/releases/tag/v2.7.3）写明新装 SideStore 会带同一序列号（未独立验证）。

**不丢数据原则**（#1790）：不要卸载 SideStore 或已装 App；同 Apple ID 覆盖重装保留已装 App 与数据。提示 Resign SideStore 时选 **Keep App Extensions (Use Main Profile)**，不额外消耗 App ID。

IPA 下载：7567 HTTP 服务 `http://100.105.79.77:18080/<IPA文件名>`（构建完成后给出确切文件名与 SHA-256，下载后先校验再装），下载完关服务。

## 四、配置指南（#1790 纳入，手动项）

代码修复覆盖第 1–3 关后，仍需手动配置第 4 关与 anisette 选型：

### 4.1 LocalDevVPN（1.3.0+）

**不要删掉 LocalDevVPN**：已于 2026 年 12 月从 App Store 下架，已装的还能用，删了装不回来（SideInstaller README）。备选（未验证）：WireGuard（App Store 免费）导入 Loopback.conf（即 SideStore.conf 隧道，sideinstaller.net/loopback 也有），SideStore 设置开 **EMProxy (WireGuard) Server**；仅 Wi-Fi、同时只能一个 VPN，#1790 有人反馈 WireGuard 不兼容，只作备选。

1. Wi-Fi 开且已连接（纯蜂窝不行）；iOS 设置 → Apps → SideStore → Local Network 开。
2. LocalDevVPN → Settings：Tunnel IP 改 `10.7.0.2/30`，Device IP `10.7.0.1/32`（ping 仍失败试 `10.7.0.0/24`）。
3. Done → Save & Apply → 断开 VPN → **重启 iPhone**（清 configd 旧路由、remotepairingd 回 49152 端口）→ 开 LocalDevVPN 连接。
4. 其他 VPN/代理的 Connect On Demand 可能抢路由，冲突时先关。

### 4.2 SideStore 连接与配对

1. Settings → Connection Config：Use Local VPN 开，Device IP 与 RemotePair Port **留空**，Confirm。
2. 配对文件用 Remote Pairing（rppairing，idevice_pair/iloader 生成），不要旧 Lockdown（jitterbugpair；且 iOS 26.4 起经 VPN 用 lockdown 配对会被断开，SideInstaller README）；两者都有时长按 Remote Pairing → Set as Preferred，强退重开。
3. Settings → Health Check：Wi-Fi、VPN Tunnel、Device Reachability (Ping)、Pairing File 全绿。
4. Ping 仍红：Settings → Experimental Features → Network Discovery → Local，找 `_remotepairing._tcp.` 绿勾项的实际端口，填回 Connection Config 的 RemotePair Port。

### 4.3 Anisette（登录前必做）

1. Settings → User Customizations → On-Device Anisette 关，强退重开（on-device 当前 -45063/401 failing）。
2. Settings → Anisette Servers：选 Mac 系服务器 `https://mac-ani.jkcoxson.com` 或 `https://new.ani.sidestore.io`（Android-ADI 服务器报 -29003，#1790）；底部 Enable Auto Rotation 关。
3. **登录前默认步骤（序列号覆盖 + Client Info 一次改好）**：Settings → User Customizations → Anisette Client Configuration：顺序：Remote Server Sync **Fetch** → **Save as Overrides** → 填序列号 `C02000000000` 并把 Client Info 改成 `<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>` → **Save Overrides** → Reset adi.pb（勾 **Keep header customizations**）→ 强退重开确认两个字段还在 → 登录（苹果会再要一次验证码）。依据 SideInstaller README：身份生成时带序列号苹果接受第一个；dev-local 代码只在 GrandSlam 请求头兜底 X-Apple-I-SRL-NO，是否等价于生成时带序列号是推断，故手动覆盖作默认、代码兜底作辅助。**登录成功后不要再 Reset adi.pb**——被苹果接受的身份会被保留给后续登录，重置等于重新抽身份。

## 五、登录验收

1. Wi-Fi 开 + LocalDevVPN 已连接，SideStore 内登录 Apple ID。
2. 预期：-20970 不再出现。停手规则拆两条（fei 2026-12-29 选 B，不改代码加重试循环）：
   - **-20970 / 密码类错误**：连续 3 次即停，隔天再试，不要刷密码。若修复版仍报 -20970，先抓请求头日志确认身份头真的发出去了，再判断修法本身。
   - **-29004**：先按 4.3 第 3 步做好序列号覆盖，预期一次过（SideInstaller 2.7.3 与 iLoader 2.4.7 起两个来源互证带序列号可过）。仍报 -29004 时先检查覆盖是否保存（强退后复看），再 Reset adi.pb（勾 Keep）换身份；高上限手动重试（两台 Mac 系服务器切换、每台参考 20 次）只作最后手段。
   - 推断标注：-29004 在验密码之前被拒，重试大概率不算密码错误次数（依据 SideInstaller 自动重试多达 40 次；苹果官方未确认）。
3. 登录成功后不要 Reset adi.pb（保留已接受身份）。My Apps → Refresh All，确认 Hamster 等已装 App 刷新成功；顺带完成 7 天重签待测（键盘/纠正表/备引擎资产都在）。
4. 核对 SideStore 显示的新 build 号，确认跑的是修复版。

未验证项（真机验收前如实标注）：修复版登录是否一次过、序列号覆盖后是否一次过、覆盖安装数据保留、7 天刷新全流程、develop 基底与 #13 验证基底（xcode-27/0.7.0）不同带来的行为差异、LocalDevVPN 备选方案（WireGuard + EMProxy）未验证。

## 六、回滚与退役

- **回滚**：用 iloader/SideInstaller 同 Apple ID 覆盖装回官方 SideStore（或等上游发修复版直接覆盖），已装 App 不受影响。
- **dev-local 退役**：上游合并 -20970 修复并发布后，sidestore 同步 cloud develop、sidesign 同步 cloud main，删除两仓 dev-local 分支，子模块指针恢复上游；本指南归档注明退役日期。若上游修法与 dev-local 不同（如走 #15 的 SideStore 身份），不要硬合，直接切上游。
- **上游跟进**：盯 SideSign PR #15 与 SideStore 新 release；上游修复发布即触发退役评估。

## 七、决策记录

- 2026-12-29 fei：本地统一分支 dev-local 修复 + 文档使用指南；#1790 方案纳入。
- 身份声明 Xcode（方案推荐）；子模块本地 path 接法；安装工具 iloader/SideInstaller 二选一由 fei 安装时定；推送 fork/提上游 PR 未批准。
- #13 被上游关闭锁定，dev-local 仅本地自用，不对外分发，不以此去上游提 issue。
- 2026-12-29 fei 选 B：-29004 序列号覆盖为默认步骤，换身份高上限重试仅作最后手段；仍不加代码重试循环。密码类错误连续 3 次停。

## 八、本地构建记录（2026-12-29，7567）

- sidesign dev-local：`c0680b7`（cherry-pick PR #13，出处见提交信息）、`a6c017f`（测试补 `import Foundation`，原测试目标缺导入）、`859ba47`（2FA 请求同样规范化 Client Info 与序列号兜底）。`swift test` 6/6 通过（#13 作者未跑过，本次新验证）。
- sidestore dev-local：`e9db63da`（子模块 path 覆盖 + 版本 bump）、`95a090a3`、`31706df2`（子模块指针更新至 sidesign `859ba47`）、本文档提交。
- 子模块 path 覆盖写在 sidestore `.gitmodules`：`Dependencies/SideSign` url = `/Users/delphia/Documents/data/workspace/github/sidesign`，指针 commit `859ba47`；首次初始化需 `git -c protocol.file.allow=always submodule update --init`。minimuxer 钉 f7799c4。
- 版本：MARKETING_VERSION `0.7.0-devlocal1`、build `0701`；Bundle ID/App Group/Team entitlements 未动。
- 构建：Xcode 26.3，`xcodebuild archive -archivePath ./SideStore.xcarchive -scheme SideStore -sdk iphoneos -configuration Release CODE_SIGNING_ALLOWED=NO ...`（Makefile 的 `-archivePath ./SideStore` 在本机因同名源码目录 SideStore/ 在归档收尾报错，改显式 .xcarchive 路径；其余参数与 Makefile COMMON_BUILD_SETTINGS 一致）。依赖走 Clash 127.0.0.1:7897，Rust 在 ~/.cargo/bin。
- 签名打包：7567 无 ldid（上游 CI 用 ldid fakesign），改 codesign adhoc 嵌 entitlements（appex 先签、主 App 后签，与 Hamster 同路子）；SideBackup 未做 ldid fakesign，靠 SideStore 重签生成 entitlements，未验证。
- 基底差异：本构建基底 develop a6cb0e7b，#13 真机验证基底 xcode-27/0.7.0；develop 侧 sendAuthenticationRequest 全部调用点编译通过。
- 跟踪 issue：wtfdelphia/SideSign#1、wtfdelphia/SideStore#1。
- IPA：`SideStore-devlocal1.ipa`（30M，sidestore 仓根目录），版本 0.7.0-devlocal1 (0701)，Bundle ID com.SideStore.SideStore，SHA-256 `f5760f79fe2ebe0049479b07a468d4216114c30caabe7808f30c07a44f4d62e1`。下载：http://100.105.79.77:18080/SideStore-devlocal1.ipa（7567 HTTP 服务，下载后关）。
