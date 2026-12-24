# vocal-pitch-detector

跨平台音调仪。音高算法共用一份 C 核心，iOS 和 Android 各自做原生界面。

## 工程结构

```text
core/       共用音高检测：YIN、平滑、Hz → 音名/音分
ios/        SwiftUI App，系统控件交给系统处理
android/    Jetpack Compose App
```

数据流：

```text
麦克风 → 各端采音 → core 算出频率/音名/音分 → 各端界面显示
```

## 共用核心

```bash
cmake -S core -B core/build
cmake --build core/build
./core/build/pitch_detector_tests
```

## iOS

用 Xcode 打开 `ios/PitchDetector.xcodeproj`，或：

```bash
cd ios
xcodegen generate
xcodebuild -scheme PitchDetector -destination 'platform=iOS Simulator,name=iPhone 27.2' build
```

最低系统 iOS 18。导航栏和按钮使用系统控件，不手绘液态玻璃。

## Android

```bash
cd android
./gradlew :app:assembleDebug
```

需要 Android SDK、NDK 和 CMake。最低系统 Android 8.0（API 26）。
