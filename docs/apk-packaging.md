# Guise Reborn 项目分析与 APK 打包说明

本文档基于仓库当前提交（`8421097`，`app/version.properties` = `2.1.4` / versionCode `33`）对项目做完整梳理，并给出可复现的 APK 打包链路。

---

## 0. 先说结论：为什么这里没有直接产出 APK 文件

打包一个 Android 应用需要四类资源，本沙箱**一个都不具备**，且外网仅放通了 `github.com`、`api.github.com`、`codeload.github.com`、`pypi.org`、`registry.npmjs.org`：

| 依赖 | 实测结果 | 说明 |
| --- | --- | --- |
| JDK 17 | 不存在 | `java` / `javac` 均未安装，`/usr/lib/jvm` 为空 |
| Android SDK（platform 37、build-tools 37.0.0） | 不存在 | `ANDROID_HOME` 为空；`dl.google.com` 返回 `000` |
| Gradle 9.6.1 发行包 | 不可下载 | `services.gradle.org` 返回 `000` |
| Maven 依赖（AGP 9.3.1、Kotlin 2.4.10、Compose BOM、androidx…） | 不可下载 | `repo1.maven.org` / `maven.google.com` 返回 `000` |
| 系统包管理器 | 不可用 | `deb.debian.org` 连接失败，无法 `apt-get install openjdk-17-jdk` |
| GitHub Actions 代打包 | 已关闭且无法开启 | 该 fork 的 workflow 列表为空、runs 为 0；`PUT /actions/permissions` 返回 403 |
| 直接下载官方已签名 APK（v2.1.4） | 不可下载 | 发布附件会 302 到 `objects.githubusercontent.com`，该域名返回 `000` |

也就是说：**不是构建脚本写不出来，而是这台机器上既无法获得编译工具链，也无法获得二进制产物**。因此本次交付的是「一条可立即执行出包的流水线」+「完整工程分析」，而不是一个我在这里编译出来的 `.apk`。

拿到 APK 的两条最短路径见第 8、9 节：GitHub Actions 一键出包（推荐），或在本机执行一条命令。

---

## 1. 项目定位

Guise Reborn 是 LSPosed / Modern Xposed 的**运行时环境伪装模块**，不是普通 App：

- 面向**用户明确勾选的目标应用**，修改该进程内设备、系统、标识符、网络、SIM、Wi-Fi、定位、基站、语言、时区、电池、截图与隐私相关 API 的返回值。
- 管理端（Compose 界面）负责配置与作用域；真正干活的是注入到目标进程的 Xposed 代码。
- 上游：`Houvven/Guise` → `shenghuang147/Guise` → `AlliotTech/Guise` → 本仓库 `daxiaamu/Guise_Reborn`。

## 2. 技术基线

| 项 | 值 |
| --- | --- |
| 语言 | Kotlin 2.4.10，Java 17 字节码 |
| 构建 | Gradle 9.6.1、AGP 9.3.1、KSP 2.3.6 |
| SDK | minSdk 29 / targetSdk 37 / compileSdk 37、buildTools 37.0.0 |
| UI | Jetpack Compose（BOM 2026.06.01）、Material 3、Navigation Compose、edge-to-edge |
| Xposed | libxposed `api:102.0.0`（compileOnly）、`service:102.0.0`；`module.prop` 声明 `minApiVersion=102`、`targetApiVersion=102`、`staticScope=false`、`autoHotReload=true` |
| 存储 | MMKV 2.4.1（配置）、Room 2.8.4（日志 / 模板） |
| 异步与序列化 | coroutines 1.11.0、kotlinx.serialization 1.11.0 |
| 图像 | CameraX 1.6.1 + ZXing 3.5.4（模板二维码扫描） |
| ABI | 仅 `arm64-v8a`（MMKV 2 原生库只提供 64 位） |

## 3. 代码构成

三个 Gradle 模块，124 个 Kotlin 文件、约 1.37 万行：

| 模块 | 角色 |
| --- | --- |
| `:app` | 主体：Compose 管理端 + Xposed 运行层 + 数据/日志/更新 |
| `:ktx-xposed` | Xposed 辅助库：`LoadPackageHookAdapter`、方法/字段 Hook、调用与查找封装、`ModernXposedRuntime`、日志协议 |
| `:guise-test` | 独立靶应用（`com.daxiaamu.guise.test`），用于验证 Hook 是否真的生效，不随主包发布 |

`:app` 的包结构：

```
com.houvven.guise
├─ ui/            MainActivity(edge-to-edge)、主题、导航
│   ├─ routing/launcher/   DeployScreen、LogScreen、SettingScreen、TemplateScreen、
│   │                      二维码扫描、开源许可、模板传输弹窗
│   ├─ routing/editor/     配置编辑器（设备预设、单项编辑、模板新增/编辑）
│   ├─ routing/template/   模板启用
│   └─ components/         通用组件（精简 Dialog/Menu/Icon 等）
├─ xposed/        注入侧：HookInit、HookPlan、PackageConfig、ProcessControl、ScopeReconciliation
│   ├─ config/     ModuleConfig / ModuleConfigState / ModuleConfigManager / HooksValue
│   ├─ hook/       BuildConfig、OsBuild、UniquelyId、DisplayDensity、Screenshots、
│   │              Battery、Local(语言)、TimeZone、Window
│   │   ├─ netowork/ Network、Sim、Wifi（目录名保留上游拼写）
│   │   └─ location/ Location、CellLocation、LocationOffset
│   └─ other/      BlankPass（相册/联系人/音视频置空）、ApplicationListPass
├─ log/            RuntimeLog、Room 数据库、接收器、存储与去重
├─ db/             模板 Room 数据库、内置模板目录、导入导出、二维码编解码
├─ device/         devices.json 目录仓库（26 品牌 / 8533 机型）
├─ module/preset/  运营商、时区、通用预设仓库（配 res/raw/presets.json）
├─ update/         更新检测、下载、安装引导
└─ util/          Randoms（一键随机）等
```

## 4. 运行期架构（最关键的部分）

### 4.1 注入入口

`app/src/main/resources/META-INF/xposed/java_init.list` 唯一一行：

```
com.houvven.guise.xposed.HookInit
```

`HookInit : XposedModule()` 实现 `onModuleLoaded` / `onPackageReady` / `onHotReloading`：

1. 记录进程名；跳过自身包与非首个包；
2. 初始化 `ModernXposedRuntime` 与 `LoadPackageContext`（包名、进程名、classLoader）；
3. 读取 RemotePreferences，**失败即打日志并放弃**，避免"界面已配置、实际全静默失效"；
4. `PackageConfig.doRefresh(包名)`：未勾选则直接返回；
5. `PackageConfig.activeHookFeatures()` 生成最小 Hook 计划，逐个构造并执行 `onHook()`；
6. 每个 Hook 组用 `runXposedCatching` 隔离，单组失败不拖垮目标进程；
7. 只有"详细日志"开启或存在待投递事件时才去获取 `Application` 上下文（不 Hook `Application.attach` / `Activity.onCreate`）。

### 4.2 最小 Hook 计划（`HookPlan.kt`）

13 个 `HookFeature` 枚举按配置是否非默认值按需构造：`BATTERY`、`LOCALE`、`TIME_ZONE`、`LOCATION`、`CELL_LOCATION`、`NETWORK`、`OS_BUILD`、`DISPLAY_DENSITY`、`SCREENSHOTS`、`UNIQUE_ID`、`BLANK_PASS`、`APPLICATION_LIST`、`APP_VERSION`。这带来两点收益：目标进程只承担真正启用的 Hook；固定 API（DPI、版本、唯一标识、窗口标志）可用精确方法签名，避免误伤无关重载。

### 4.3 配置与作用域

- 配置持久化在 Guise 私有存储（MMKV），并镜像为 Xposed Remote Preferences 供目标进程**只读**读取，`ModuleConfig` 用 kotlinx.serialization 编码（`ignoreUnknownKeys`，兼容旧配置）。
- 应用列表的勾选是唯一启用节点：勾选 → 写启用位 + 加入 LSPosed 作用域；取消 → 停止 Hook + 移出作用域。
- `ScopeReconciliation` 在框架服务重连时按勾选状态校准作用域，解决"界面已勾选但实际未加载"的分叉。
- 空配置会自动取消勾选，避免作用域残留。

### 4.4 伪装参数（`ModuleConfig`，README 口径 40 项）

| 分组 | 参数 |
| --- | --- |
| 设备/系统 | brand、manufacturer、model、product、device、board、hardware、buildId、fingerPrint、androidVersion、sdkInt |
| 显示 | densityDpi、screenshotsFlag（禁用/允许截图） |
| 网络 | networkType（2G/3G/4G/5G/Wi-Fi）、wifiSSID、wifiBSSID、wifiMacAddress |
| SIM | simOperator、simOperatorName、simCountry |
| 标识符 | imei、androidId、phoneNum |
| 定位 | longitude、latitude、randomOffset + randomOffsetMeters（默认 5 m，上限 100 km）、makeWifiLocationFail、makeCellLocationFail |
| 基站 | lac、cid |
| 语言/时区 | language、timeZone |
| 版本 | versionName、versionCode |
| 电池 | batteryLevel |
| 隐私脱敏 | passContacts、passPhoto、passVideo、passAudio、passApplications |
| 开关 | enabled（是否启用 Hook） |

### 4.5 日志链路

目标进程只保留每进程最近 12 条待投递记录 → 通过**显式组件广播**批量投递 → 管理端 `RuntimeLogReceiver` 校验发送 UID → Room 去重归档（上限 2000 条）。不采集页面内容、账号、输入、照片、位置或网络内容，日志库不参与系统备份，并提供诊断导出。

### 4.6 内置数据

| 数据 | 规模 | 文件 |
| --- | ---: | --- |
| 品牌 | 26 | `assets/devices.json`（1.9 MB） |
| 可选机型 | 8,533 | 同上，单一层级化 JSON |
| 运营商记录 | 1,597 | `assets/carriers.json`（131 KB），覆盖 226 国家/地区、233 MCC |
| 预设 | — | `res/raw/presets.json`（系统版本、SDK、DPI、网络、语言等） |

## 5. 打包链路解析

1. `./gradlew :app:assembleDebug` → `app/build/outputs/apk/debug/app-debug.apk`（**debug 密钥已自动签名，可直接安装**）。
2. `./gradlew :app:assembleRelease` → `app/build/outputs/apk/release/app-release-unsigned.apk`。仓库**没有配置 `signingConfigs`**，所以 release 产物默认是**未签名**的，必须自行 `zipalign` + `apksigner` 才能安装。
3. release 变体启用 R8（`isMinifyEnabled`、`isShrinkResources`），并自动触发 `verifyReleaseXposedEntries`（依赖 `mergeReleaseComposeMapping`），校验三件事：
   - `java_init.list` 中的入口类**没有被改名或删除**；
   - 私有实现方法（`attachLogContextWhenReady`、`createHook`、`currentApplication`、`scheduleProcessExit`）**没有被意外保留原名**；
   - 目标进程可见的配置类（`ModuleConfig`、`ModuleConfigState`、`ModuleConfigManager`、`HooksValue`）**没有被保留原名**。
   这一步失败即 `packageRelease` 失败——这是有意的保护，别关掉。
4. 打包时合并 `META-INF/xposed/*`（模块元数据必须进 APK），排除 `/kotlin/**`、`/*.txt`、`/*.bin`。
5. `abiFilters += "arm64-v8a"` 固定单 ABI；`lint` 关闭 `ChromeOsAbiSupport`。
6. `versionCode` / `versionName` 来自 `app/version.properties`，可用 `-PversionCodeOverride` / `-PversionNameOverride` 覆盖（发布流水线用）。

## 6. 打包方式 A：GitHub Actions 一键出包（推荐）

仓库新增了 `.github/workflows/build-apk.yml`，它做完整链路：单元测试 → debug APK → release APK → zipalign + apksigner 签名 → `aapt2`/SHA-256 校验 → 上传 artifact；打 `v*` tag 时还会自动把 APK 挂到 Release。

**前置条件（重要）**：本 fork 目前 **Actions 处于关闭状态**（workflow 列表为空、历史 run 数为 0），需要你手动开一次：

1. 打开 `https://github.com/979859675/Guise_Reborn/actions`，点 "I understand my workflows, go ahead and enable them"；
   或 Repo → Settings → Actions → General → 选择 "Allow all actions and reusable workflows" → Save。
2. 打开 Actions → **Build APK** → Run workflow → 选择 `both` / `debug` / `release` → Run。
3. 跑完后在该 run 页面底部下载 artifact `Guise-2.1.4-apk`（30 天保留）。

**可选：固定签名**（否则 release 包会用一次性 CI 密钥签名，无法覆盖升级已有安装）：

| Secret | 内容 |
| --- | --- |
| `GUISE_KEYSTORE_BASE64` | `base64 -w0 your.jks` |
| `GUISE_KEYSTORE_PASSWORD` | keystore 口令 |
| `GUISE_KEY_ALIAS` | 别名 |
| `GUISE_KEY_PASSWORD` | key 口令（未设置时复用 keystore 口令） |

## 7. 打包方式 B：本机打包

需要 JDK 17+ 与 Android SDK（platform 37、build-tools 37.0.0），然后：

```bash
# 一键脚本：自动生成/复用签名密钥、zipalign、签名并校验
./tools/build-apk.sh            # 仅 debug APK（最快，可直接安装）
./tools/build-apk.sh both       # debug + release 一起出

# 或手动执行 Gradle
./gradlew :app:assembleDebug
./gradlew :app:assembleRelease   # 产出未签名 release APK

# 手动签名（build-tools 目录按实际版本调整）
BT=$ANDROID_HOME/build-tools/37.0.0
$BT/zipalign -p -f 4 app/build/outputs/apk/release/app-release-unsigned.apk aligned.apk
$BT/apksigner sign --ks my.jks --ks-key-alias guise --out Guise-2.1.4-release.apk aligned.apk
$BT/apksigner verify --print-certs Guise-2.1.4-release.apk
```

脚本支持通过 `GUISE_KEYSTORE` / `GUISE_KEYSTORE_PASSWORD` / `GUISE_KEY_ALIAS` / `GUISE_KEY_PASSWORD` 指定正式密钥；不指定时会在 `build/ci-signing/` 生成一次性密钥，产物名带 `unsigned-ci` 后缀。

## 8. 产物校验

```bash
BT=$ANDROID_HOME/build-tools/37.0.0
$BT/aapt2 dump badging Guise-2.1.4-release.apk | head -3   # package/versionSdk/abi
$BT/apksigner verify --print-certs -v Guise-2.1.4-release.apk
unzip -l Guise-2.1.4-release.apk | grep -E 'META-INF/xposed|lib/arm64-v8a'
sha256sum Guise-2.1.4-release.apk
```

预期关键点：包名 `com.houvven.guise`、`minSdkVersion 29`、`targetSdkVersion 37`、`native-code: 'arm64-v8a'`、存在 `META-INF/xposed/java_init.list` 与 `META-INF/xposed/module.prop`、至少 v2 签名通过。

## 9. 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| 安装报 `INSTALL_FAILED_NO_MATCHING_ABIS` | 只出 `arm64-v8a`，32 位设备/仅 32 位用户空间不支持 |
| 装到 Android 9 及以下 | 不支持，minSdk 29 |
| 覆盖升级失败 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | 签名不同。官方包与自签包互不兼容，需先卸载；想长期升级就固定自己的 keystore |
| release 构建在 `verifyReleaseXposedEntries` 失败 | R8 改动了 LSPosed 入口或意外保留了内部类名，检查 `proguard-rules.pro`，不要跳过该任务 |
| 模块已进作用域但 Hook 不生效 | 查看日志页：远程配置不可用、应用未勾选、或目标为 32 位进程。勾选状态是唯一启用节点 |
| 目标应用闪退 | 打开"详细日志"定位是哪个 Hook 类别失败；单组 Hook 已隔离，通常可临时关闭对应配置项 |
