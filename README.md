# vocal-pitch-detector

唱歌用的音调仪。对着麦克风清唱，屏幕上实时画出音调曲线：横轴是时间，纵轴是音名，每一格是一个半音。可以看音准、气息是否稳住，以及颤音的起伏。

音高算法共用一份 C 核心，iOS 用 SwiftUI，Android 用 Compose。

## 现在能做的

- 录音时实时绘制音调曲线
- 左侧用轻拟物的微琴键标出音高，琴键从屏幕最上铺到最下，键面较平，只保留浅分缝和黑白键层次；默认较窄，双指缩放时琴键会一起放大缩小，也可在设置里调小、中、大
- 琴键可以点按和上下滑奏，每换一个键都会发声、震动并亮起
- 显示当前音名、频率、音分和本次音域
- 停止后播放回看，曲线上有播放位置
- 左右上下拖动，双指缩放；可以锁定纵向滚动
- 曲线滤波会去掉短促的跳音和八度误判
- 节拍器，以及横轴上的节拍刻度
- 导入音频文件并识别音高，也可以导出当前录音
- 练声模式：音型、上行下行、半音模进，并显示参考音高
- 自编练声曲可以导入和导出
- 保存练声记录并重新打开
- 监视器铺满全屏，顶部和底部使用系统工具栏
- 主题在设置里切换，可选跟随系统、浅色或深色
- 底部只用图标：中间录制或暂停，旁边是新建、播放、结束和保存
- iOS 26 及以上，系统工具栏使用液态玻璃；更早的系统使用系统默认工具栏

声谱图没有做。

## 工程结构

```text
core/       共用音高检测
ios/        SwiftUI App
android/    Jetpack Compose App
```

## 共用核心

```bash
cmake -S core -B core/build
cmake --build core/build
./core/build/pitch_detector_tests
```

## iOS

用 Xcode 打开 `ios/PitchDetector.xcodeproj`。最低系统 iOS 18。顶部和底部使用系统工具栏，液态玻璃交给系统绘制。iOS 26 及以上显示系统玻璃，更早的系统使用系统默认工具栏。

## Android

```bash
cd android
./gradlew :app:assembleDebug
```

需要 Android SDK、NDK 和 CMake。最低系统 Android 8.0（API 26）。
