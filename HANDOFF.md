# 工作交接文档

本文件用于会话/模型切换后的接手。阅读本文件即可掌握项目现状、关键决策和下一步，无需回溯聊天记录。

## 一、项目目标与边界

- 目标：iPhone 舞台魔术测试 App。摄像头拍竖向弹洗，识别连续闪过的扑克牌字角，按出现顺序记录整副牌，供人工对比。
- 明确不做：隐藏激活入口、账号系统、服务器下发、赌博输赢/报牌计算、隐蔽作弊功能。
- 来源背景：模型从第三方 App「星空秀」IPA 中提取，仅用于本地研究和经授权的舞台道具测试，不随公开仓库分发。

## 二、仓库与环境

- GitHub（公开）：https://github.com/ccqipaigame/xingkonghuangjing
- 分支：`main`
- 本地（Windows 开发机）：`D:\XHS\StarShowStage`
- 用户真机构建环境：macOS + Xcode + 真实 iPhone
- 关键限制：Windows 不能编译 iOS App，所有真机验证在用户的 Mac 上进行。
- Git 提交身份（本机通过环境变量设置，非全局）：
  - name `ccqipaigame`
  - email `370191546+ccqipaigame@users.noreply.github.com`

## 三、模型资源

- 原始提取物（10 个模型，仅本地，不入库）：`D:\XHS\starshow_models`
  - `manifest.json`：输入/输出/层统计/精度/权重哈希
  - `candidate_class_map.json`：54 张牌候选映射
  - `README.md`：已确认信息与限制
- App 当前只用 `ALLM.mlmodelc`。
- 公开仓库通过 `.gitignore` 排除所有 `*.mlmodelc/`（任意位置）。
- Mac 构建前需手动放置模型到：`Resources/ALLM.mlmodelc`。`project.yml` 用 `type: folder`
  把它作为文件夹引用整包打进 App（否则 `.mlmodelc` 会被拆散导致运行时 `resourceMissing`）。
  代码同时兼容 `Resources/Models/ALLM.mlmodelc`，但工程资源引用指向 `Resources/ALLM.mlmodelc`。

### ALLM 模型接口（已核对）

- 输入名：`x_3`，RGB 图像 `192×192`
- 输出名：`p_1`（`1×255×12×12`）、`p_2`（`1×255×6×6`）
- Int8 权重存储 / Float16 计算；PyTorch 1.11 + coremltools 5.2 转换
- 结构接近 YOLOv4-tiny/CSP-tiny；255 = `3 anchors × (5 + 80 classes)`
- 注意：元数据里的类别标签仍是 COCO 80 类模板（转换残留），真实类别靠 App 内 54 牌映射。

## 四、代码结构（`StarShowStage/`）

- `StarShowStageApp.swift`：入口
- `CameraService.swift`：AVCaptureSession，后置广角，`1280×720`，portrait，BGRA 帧回调
- `CameraPreview.swift`：`AVCaptureVideoPreviewLayer` 预览
- `CoreMLCardModel.swift`：加载 `ALLM.mlmodelc`；中心正方形裁剪→缩放 `192×192`→推理；返回张量摘要 + 解码检测
- `YOLODecoder.swift` / `YOLODecoder+Math.swift`：双尺度 YOLO 解码、sigmoid、box 还原、strides 取值
- `DetectionNMS.swift`：同类别 NMS
- `CardDetection.swift`：检测结构 + `candidate_class_map.json` 加载
- `DecoderSettings.swift`：运行时可调解码参数结构
- `SequenceTracker.swift`：连续帧确认 + 整副牌去重
- `RecognitionViewModel.swift`：帧节流（每 4 帧推理一次）、串联推理与牌序、暂停/清空/撤销/反转
- `ContentView.swift`：预览、黄色 ROI、检测框叠加、牌序条、控制按钮、张量状态
- `project.yml`：XcodeGen 配置（iOS 15.6+，bundle id `com.local.StarShowStage`，相机权限文案）
- `Resources/candidate_class_map.json`：54 牌映射（已入库）

## 五、当前关键参数

运行时可调（App 内右上角滑块面板，见 `DecoderSettings`，默认值如下）：
- 置信度阈值：`0.30`
- NMS IoU：`0.45`
- `scaleXY`：`1.05`
- 细格 `12×12` anchor mask：开关控制 `[1,2,3]`（默认）或 `[0,1,2]`
- 推理帧间隔：每 `1` 帧一次（正常速度弹洗必须逐帧；每张牌只出现几十毫秒）
- 确认帧数：`2`（低置信度检测需连续命中 2 帧才记录，用于过滤背景误检）
- 直接记录置信度：`0.70`（单帧达到该分数立即记录，保证正常速度不漏；`0.70` 是未经实测的初值）
  - 历史教训：曾把确认帧数设为 1 且门槛 0.30，结果不对着牌也会乱记，故改为这套折中规则。
- 高速快门：`开`（限制最长曝光，减少运动拖影）
- 弹洗方向：`竖向0° / 横向90° / 180° / 横向270°`（见 `InputRotation`）
- 面板可一键“恢复默认值”；真机即调即看，无需重编译。

相机：`CameraService` 优先选 720p 60fps 格式并限制最长曝光（`fastShutterDuration` 1/250s）。
`SequenceTracker` 现在记录每帧所有检测到的牌（不止置信度最高那张），用 hits/misses 计数去重，
适配正常速度弹洗中一帧出现多张字角的情况。

弹洗方向实现：`CoreMLCardModel.resizedCenterCrop` 用 `CIImage.oriented` 旋转 ROI 后送模型；
`ContentView.displayRect` 做逆旋转把检测框映射回正立 ROI。横向弹洗时若识别正确但框朝向不对，
说明旋转符号需对调（在 `displayRect` 的 `.cw90`/`.cw270` 分支互换），这是已知的待真机确认点。

代码内固定（改动需重新构建）：
- anchors：YOLOv4-tiny 标准 6 组（`10,14 / 23,27 / 37,58 / 81,82 / 135,169 / 344,319`）
- 粗格 `6×6` anchor mask：`[3,4,5]`
- anchor 归一化基准：`/416.0`
- 牌序确认：同一牌连续 `requiredHits=2` 帧写入；`resetAfterMissingFrames=2`；整副牌内同牌面只记一次

## 六、已验证 / 未决

已验证（用户真机确认“能依次识别出来”）：
- 提取模型可在独立 App 加载推理
- 摄像头输入、预处理、`p_1/p_2` 解码链路基本可用
- 候选 anchor 能产生有效检测，54 类映射基本可用

未决 / 需真机校准（按优先级）：
1. anchor mask：细格默认 `[1,2,3]`，YOLOv3/v4-tiny 惯例常为 `[0,1,2]`；若小字角漏检/框偏，用面板开关现场切换对比。
2. 整副牌弹洗的漏牌率、重复率、顺序正确率尚未量化。
3. 牌序目前只取每帧置信度最高的 1 张；快速弹洗同一帧多张牌时可能丢牌。
4. 预览 ROI（`0.62` 宽、`0.42` 高）与模型“整帧中心正方形裁剪”并非严格几何对齐，检测框位置是近似。
5. 可能存在 CIImage origin（左下）导致的竖直翻转风险；当前能识别，暂不动，若牌序方向异常再查。
6. 原 App 真实 anchor/阈值未能从裁剪后的 Swift 二进制可靠提取，故用标准值替代。

未实现：视频导入离线识别、历史保存、语音播报、ROI 手动调节、多模型投票。
横向弹洗已加入（方向选择器），但横向场景的识别率与框对齐仍需真机确认。

## 七、Mac 构建与测试

```bash
git pull origin main          # 已克隆则更新；本地模型被 gitignore，不会被删
# 放置模型到 Resources/Models/ALLM.mlmodelc
brew install xcodegen
xcodegen generate
open StarShowStage.xcodeproj
```

Xcode 内：选 Target → Signing 选 Team（bundle id 冲突就改 `com.<你的名字>.StarShowStage`）→ 连 iPhone → 开开发者模式 → `Command + R` → 允许相机权限。

测试建议：先用固定顺序 10~20 张牌慢速过牌，对比 App 牌序与真实顺序，记录漏/重/错与框大小，再据此调上面第五节参数。

## 八、协作约定

- 公开仓库不得提交第三方模型权重。
- 不扫码激活、不请求第三方未公开服务器接口、不复制原 App 的赌博/报牌逻辑。
- 改动模型推理参数属高风险（可能破坏现有可用识别），优先在真机上基于实测数据调整，而非盲改。
