# vocal-pitch-detector

唱歌用的音调仪。对着麦克风清唱，屏幕上实时画出音调曲线：横轴是时间，纵轴是音名，每一格是一个半音。可以看音准、气息是否稳住，以及颤音的起伏。

音高算法共用一份 C 核心，iOS 用 SwiftUI，Android 用 Compose。

## 现在能做的

- 录音时实时绘制音调曲线
- 左侧用轻拟物的微琴键标出音高，白键铺满音高轴，黑键压在相邻白键中间；键面够大时每个键都标出音名，缩到字会看不清时只保留 C 的音名，按下的键仍显示当前音名；琴键从屏幕最上铺到最下，键面较平，只保留浅分缝和黑白键层次；默认较窄，双指缩放时琴键会一起放大缩小，也可在设置里调小、中、大
- 琴键可以点按和上下滑奏，每换一个键都会发声、震动并亮起
- 显示当前音名、频率、音分和本次音域
- 停止后播放回看，曲线上有播放位置
- 左右上下拖动，双指缩放；可以锁定纵向滚动。缩小后底部时间刻度会按间距合并，避免秒数叠在一起
- 曲线滤波会去掉短促的跳音和八度误判
- 节拍器，以及横轴上的节拍刻度
- 导入音频文件并识别音高，也可以导出当前录音
- iOS 和 Android 都可以把当前音高曲线导出成 MIDI，方便放进编曲或打谱软件里改谱。颤音会收成一个音，太短的跳音会丢掉。导出按当前节拍速度写入速度信息，文件仍留在本机
- 每日练声引导到 VocalFit。已安装时直接打开，否则前往应用商店
- 保存录音记录，可以重命名、删除，也可以重新打开。同一段录音重复保存时会提示已保存，历史记录共用的音频在最后一条记录删除后才会移除
- 监视器铺满全屏，顶部和底部使用系统工具栏
- 主题在设置里切换，可选跟随系统、浅色或深色
- 底部只用图标：中间录制或暂停，旁边是新建、播放、结束和保存
- iOS 26 及以上，系统工具栏使用液态玻璃；更早的系统使用系统默认工具栏

## 音准

- 实时指示条的中点是最近的半音，向左偏低，向右偏高。绿色范围是 ±10 音分。
- 实时检测免费。音频与 MIDI 导出需要买断。

## 工程结构

```text
core/       共用音高检测
ios/        SwiftUI App
android/    Jetpack Compose App
web/        官网、用户协议、隐私协议和联系我们
```

## 共用核心

```bash
cmake -S core -B core/build
cmake --build core/build
ctest --test-dir core/build --output-on-failure
```

## iOS

用 Xcode 打开 `ios/PitchDetector.xcodeproj`。最低系统 iOS 18。顶部和底部使用系统工具栏，液态玻璃交给系统绘制。iOS 26 及以上显示系统玻璃，更早的系统使用系统默认工具栏。

## Android

```bash
cd android
./gradlew :app:testDebugUnitTest :app:assembleDebug
```

需要 Android SDK 35、Build Tools 35.0.0、NDK 和 CMake。最低系统 Android 8.0（API 26）。

## 官网

```bash
cd web
pnpm install
pnpm dev
```

官网包含介绍、用户协议、隐私协议和联系我们。部署到 Cloudflare 时，在 `web` 目录执行 `pnpm deploy`。

## 一次买断与 RevenueCat

唱歌音调仪-音准检测（Vocal Pitch Detector）免费下载，无广告。实时检测、录音、导入及最近 3 条录音的回放免费。保存新记录会把超过限额的旧记录移入本机历史，关闭付费墙不会撤销保存。删除近期记录不会使已归档的历史重新进入免费列表。买断后可访问全部本机历史并导出音频和 MIDI。恢复购买不会恢复已删除或丢失的录音文件。

### 上线配置

1. 在 App Store Connect 和 Google Play Console 核对非消耗型买断商品 `vocal_pitch_detector_pro`。应用标识均为 `com.ethantam.vocalpitchdetector`。中国区目标价 ¥15，美国区目标价 $1.99，按对应商店支持的地区设置。
2. RevenueCat 项目 `proj17c2ef65` 已登记 iOS、Android、Test Store 的商品并关联权益 `pro`。需分别验证商店凭据及实际商品可售状态。当前 Offering 只放一个标准 Lifetime 包 `$rc_lifetime`，分别绑定对应平台商品。不要添加订阅包。
3. 已发布的 [RevenueCat 付费墙](https://app.revenuecat.com/projects/17c2ef65/paywalls/pwefb1b7121d514a69/builder) 绑定到当前 `default` Offering。修改后检查购买按钮的商店价格变量、关闭、恢复购买、协议和隐私链接。
4. 已内置两端公开 SDK Key。如需覆盖，iOS 在目标的自定义 Build Setting `REVENUECAT_IOS_KEY` 填写 `appl_` 开头的公开 SDK Key，或通过构建参数传入。Android 在本机 `~/.gradle/gradle.properties` 中设置 `REVENUECAT_ANDROID_KEY=goog_...`。仅 Debug 接受 `test_` 前缀。不要配置 RevenueCat 私密 API Key。
5. 缺少 Key 时保留免费模式，触发付费操作只显示暂未开放。发版前需验证两端正式公开 Key 和对应商店沙盒。应用使用 RevenueCat 匿名身份，恢复购买需使用原商店账号，不提供跨商店账号绑定。

### 语言和测试

商店买断商品有 50 个本地化版本。托管付费墙覆盖其中 40 个（含斯洛文尼亚语基础语言匹配）。孟加拉语、古吉拉特语、卡纳达语、马拉雅拉姆语、马拉地语、奥里亚语、旁遮普语、泰米尔语、泰卢固语和乌尔都语使用 `shared/paywall/Lifetime.json` 和原生购买界面。这 10 种语言共用 RevenueCat 的商品、动态价格、恢复购买和权益验证，更改其界面需更新客户端。iOS 和 Android 的界面及购买提示覆盖商店的 50 个语言地区，部分地区共用同一语言的译文。使用 `python3 tools/check_localizations.py` 校验语言资源，可追加编译出的 .app 路径校验打包结果。

在 Debug 下临时覆盖公开 Key，使用 Test Store 测试。测试商店价格为 USD 1.99。正式构建前取消覆盖，检查 iOS 和 Android 分别使用 `appl_` 与 `goog_`。Test Store 测试不能证明生产商品可售。

### 沙盒验收

- 冷启动、实时检测、暂停和回放不弹付费墙。前三条保存免费，重复保存不触发。
- 保存第 4 条后关闭付费墙，确认仍能回放最新 3 条。点击更早记录或导出才再次展示。取消购买不分享文件。
- 检查两个地区的本地价格、一次性付款说明和恢复入口。成功购买后确认历史可见、导出可用，再次启动不弹墙。
- 测试原商店账号恢复、无购买记录、网络失败、错误 Offering、退款后权益失效。验证历史记录没有被误删。
