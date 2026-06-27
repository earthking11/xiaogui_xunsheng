# 更新日志

## 1.0.3

### 修复

- 查找声音界面恢复到 v1.0.1 的深色声场雷达、中心状态反馈和底部指标面板。
- 保留产品名“小龟寻声”，并使用对话 `019eeeb7-3dbe-71e1-beae-addf5f8b3921` 生成的小龟监听图标资源。
- 输出文件继续使用 `xiaogui-xunsheng` 命名，避免旧命名再次混入交付文件。

### 已验证

- `flutter analyze` 通过。
- `flutter test` 通过。
- arm64 release APK 构建通过：`outputs/xiaogui-xunsheng-v1.0.3-arm64-release.apk`。
- APK 内版本为 `versionName='1.0.3'`、`versionCode='4'`，应用显示名为“小龟寻声”，native ABI 仅包含 `arm64-v8a`。

## 1.0.2

### 优化

- 仅重做查找声音界面，进一步贴近参考图的 Apple Find My 视觉结构。
- 黑色查找态改为极简顶部标题、中央粒子环和底部大号信号反馈，去掉上一版的卡片式指标面板。
- 在支持多通道且出现明确偏向时，显示方向环和箭头；单通道或偏向不可靠时只显示粒子环，不伪装成精确方向。
- 强信号状态切换为绿色近距离界面，使用大圆视觉表达“nearby”状态。

### 已验证

- `flutter analyze` 通过。
- `flutter test` 通过。
- arm64 release APK 构建通过：`outputs/xiaogui-xunsheng-v1.0.2-arm64-release.apk`。
- APK 内版本为 `versionName='1.0.2'`、`versionCode='3'`，native ABI 仅包含 `arm64-v8a`。

## 1.0.1

### 优化

- 重新设计频谱界面：加入浅色声场背景、实时状态胶囊、沉浸式深色频谱画布和更明确的“追踪推荐频率”主按钮。
- 重新设计查找界面：改为深色沉浸声场，中心雷达更接近查找设备的空间反馈，状态文字更大、更适合移动中一眼判断。
- 优化推荐频率卡片和底部指标面板，让候选目标、目标能量、信噪比和麦克风能力边界更容易扫读。

### 已验证

- `flutter analyze` 通过。
- `flutter test` 通过。
- arm64 release APK 构建通过：`outputs/xiaogui-xunsheng-v1.0.1-arm64-release.apk`。
- APK 内版本为 `versionName='1.0.1'`、`versionCode='2'`，native ABI 仅包含 `arm64-v8a`。

## 1.0.0

### 新增

- 建立 Android-only Flutter 工程。
- 增加实时频谱首页，支持推荐稳定突出的窄带频率峰。
- 增加寻声雷达界面，按目标频段能量趋势显示“更近了”“远了点”“基本不变”“暂时丢失”。
- 增加 Android 原生 `AudioRecord` 采样、FFT、目标频段能量积分、信噪比和趋势判断。
- 增加输入设备、物理麦克风信息和实际采样通道数探测；双通道输入时提供实验性能量差，单通道时明确降级为冷热趋势。
- 只申请麦克风权限，V1 不保存原始录音、不上传声音、不需要 API Key。

### 已验证

- `flutter analyze` 通过。
- `flutter test` 通过。
- `:app:compileDebugKotlin` 离线编译通过。
- arm64 release APK 构建通过：`outputs/xiaogui-xunsheng-v1.0.0-arm64-release.apk`。
- APK 内版本为 `versionName='1.0.0'`、`versionCode='1'`，native ABI 仅包含 `arm64-v8a`。

### 已知限制

- 当前未连接 Android 设备，尚未完成真机安装、麦克风权限和实时频谱烟测。
- 当前图标仍是 Flutter 默认图标，正式发布前需要制作小龟系列专属图标。
- 当前构建仍使用测试签名，不是应用商店正式签名。
- 当前本地 Flutter/AGP 工具链暂时需要保留显式 Kotlin 插件兼容配置；迁到 AGP 内置 Kotlin 会触发 Flutter Gradle 插件配置期空指针。
