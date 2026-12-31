# 实拍计数样本

以下短片仅随测试工程提供。卧推、深蹲和俯卧撑素材来自 DVIDS 的 Public Domain 作品，高位下拉素材来自 wger。出处和改编情况见下表。[DVIDS 使用说明](https://www.dvidshub.net/about/copyright)

| 样本 | 原片与制作方 | 取段和编辑 | 本项目人工复核 |
| --- | --- | --- | --- |
| pushup-observed.mp4 | [Pushups，DVIDS 638236](https://www.dvidshub.net/video/638236/pushups)，CPT Matthew Holfinger | 取原片 4.00–15.47 秒，裁取上方侧机位，静音并转为 24 fps H.264。 | 完整下放后撑回 3 次，原片回位约为 7.40、11.12、14.50 秒。 |
| squat-session.webm、squat-opening.webm、squat-unfinished.webm | 同下方 DVIDS 517475，Cpl. Amber Jennings 摄制 | 用同一公开样片驱动模拟摄像头，来自[安卓第 81 版测试](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/50786490508)。这 3 份静音录像位于 android/app/src/androidTest/assets，仅放入测试包。 | 单段约 5、8、11 秒回位。连续录制首段约 4.65、7.65 秒回位。首次测试的截断录像仅在约 4.75 秒回位一次，第二次尚未站稳，须提示核对。 |
| squat-first-rise.webm | 同下方 DVIDS 517475，Cpl. Amber Jennings 摄制。位于 web/tests/fixtures，仅供桌面回放。用同一段公开样片驱动安卓模拟摄像头，取自[v144 模拟器测试](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52971457892)首次运行的 review 组。 | 保留 VP8 静音原包。模拟器在第 4.48 秒停止计次，对应源样片约 2.125 秒。按像素对照原片的 3 个站起时刻，录制版参考位置约为 5.60、8.60、11.60 秒。 |
| squat-recorded.webm | 同下方 DVIDS 517475，Cpl. Amber Jennings 摄制 | 用深蹲原片模拟摄像头，保留 Android 15 在[连续录制测试](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/50778001532)中写出的第二段 VP8 文件。仅测试包使用，无音频。 | 原测试在 3.69 秒中断。以 66 毫秒为近似起点，电脑回看约 4.7、7.7、10.7 秒站起，共 3 次。 |
| squat-observed.mp4 | [Barbell Back Squat，DVIDS 517475](https://www.dvidshub.net/video/517475/barbell-back-squat)，Cpl. Amber Jennings 摄制，Capt. Joshua Pena 发布 | 取原片 26.00 至 36.00 秒，保留原构图，缩小、静音、转为 24 fps H.264 | 完整下蹲后站起 3 次。站起约在原片 29.25、32.25、35.25 秒。 |
| squat-crossing.mp4 | 本表的 DVIDS 深蹲和俯卧撑片段（均为 Public Domain） | 取深蹲片段前 8 秒，3.625 秒起让俯卧撑画面从左边移入，遮住深蹲者躯干，6.375 秒后移除遮挡。 | 遮挡前约 3.25 秒完成 1 次深蹲。要求跟踪在遮挡时中止，原训练者重新出现后也须重新选择。 |
| bench-observed.mp4 | [Barbell Bench Press，DVIDS 639911](https://www.dvidshub.net/video/639911/barbell-bench-press)，Capt. Matthew Holfinger | 取 9.05 至 16.05 秒，裁出分屏上方的斜侧机位，静音并转为 24 fps H.264 | 逐帧复核仓库中的 167 帧短片（24 fps），共 3 次完整下放后推起。三次低位约在片内 1.50、3.38、5.25 秒，回位约在 2.38、4.25、6.12 秒。 |
| bench-occluded.mp4 | 同上两段实拍的合成干扰样本 | 将深蹲训练者的画面置于卧推训练者左侧，2.75 秒开始横移，3.5 秒覆盖其躯干。 | 遮挡前可确认卧推 1 次，遮挡后应中断，旁人的动作不计入。 |
| bench-front-view.mp4 | [Close Grip Bench Press，DVIDS 679638](https://www.dvidshub.net/video/679638/close-grip-bench-press)，Capt. Matthew Holfinger；页面标为 Public Domain | 取原片 3.60–10.30 秒，保留凳尾正面全画幅，静音并转为 24 fps。 | 4 次回位约在片内 1.50、3.33、5.00、6.67 秒。躯干与肩肘容易相互遮挡，此角度允许明确提示复核。所有显示的自动回位均须与真实推起对应。 |
| pulldown-observed.mp4 | Goulart，[Lat Pull Down (Straight Back)，wger 录像 104](https://wger.de/api/v2/video/104/) | 取原片 2.00 至 10.10 秒，保持全画幅，静音、缩放至宽 640 像素并转为 24 fps H.264。原片与本改编均依 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 提供。 | 前景坐姿训练者完整下拉、上放两次。片内第一次回位在 3.90–4.55 秒，第二次在 7.35–7.95 秒。 |
| pulldown-occluded.mp4 | 同上 Goulart 的 wger 动作示范，合成前景为上表 DVIDS 深蹲录像 | 从第 4.75 秒起叠入另一名训练者，使其从右侧经过坐姿训练者。改编短片采用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。 | 遮挡前可确认一次完整往返。后续跟踪应在遮挡时中止。 |
| legpress-observed.mp4 | 심으뜸의 마이너스 라이프，[How to leg press，Wikimedia Commons](https://commons.wikimedia.org/wiki/File:뒷벅지와_힙라인을_한번에!_레그프레스_운동법_How_to_leg_press.webm)，[原发布](https://www.youtube.com/watch?v=Ry_qhN5vx6I) | 取 412.90–418.10 秒，连续斜轨腿举侧拍。静音、缩至宽 720 像素、24 fps H.264，按 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) 提供。 | 从已推出的位置开始，完整下放再推回 1 次，片内回位约 4.45–4.95 秒。 |
| legpress-earlier.mp4 | 同一教学录像中较早的一次侧拍，来源与 legpress-observed 相同，按 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) 提供。 | 取 404.25–408.90 秒，静音、宽 720 像素、24 fps H.264。 | 同一位训练者在另一时段的 1 次完整往返。片内约 3.60–4.40 秒回位。并非另一位受试者。近景裁掉头顶，若准备阶段四个候选画面均不能选人，必须拒绝恢复任务并转为手动核对，不计为成功识别。 |
| legpress-following.mp4 | 同一教学录像中下一次往返，来源与 legpress-observed 相同，按 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) 提供。 | 取 418.15–422.47 秒，静音、宽 720 像素、24 fps H.264。 | 与第一段时间不重叠，1 次完整往返，片内 3.66–4.25 秒到达高位。 |
| legpress-oblique.mp4 | 同上 심으뜸의 마이너스 라이프 原片 | 取 142.00–151.25 秒，斜侧机位。静音、缩至宽 720 像素、24 fps H.264，按 [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) 提供。 | 开头已经在推回途中，此后有 3 次完整的下放后推回，片内回位约在 3.30–4.12、6.10–7.10、8.72–9.23 秒。膝盖在斜侧角度下容易相互遮挡，发生不一致可明确提示复核。 |

次数和时刻来自本项目对连续画面的复核。测试从人工指定的训练者位置进入与 App 相同的读帧、跟踪和计数代码，将结果、采样帧数和处理用时写入 XCTest 附件。这些样本可验证特定录像中的表现，更多机位、训练者和实际 iPhone 的处理速度仍需分别测试。

斜轨腿举的 Windows 交叉检查使用 MediaPipe Pose Landmarker Full，每秒采八帧。连续侧拍的可见侧覆盖 42/42 帧，在 4.375 秒观察到一次完整往返。斜侧样本的两侧膝角分别观察到两次和三次往返。原生测试由 Apple Vision 定位用户选中的训练者。卧推、高位下拉和斜轨腿举在固定取景范围内用 Core ML 估计关节位置，并检查遮挡和人员变化。斜轨腿举用例从预览检查开始，保存选择后重新打开录像、复核训练者。斜侧机位允许在选人时明确拒绝。App 要求用户先人工确认侧拍方向，计数后仍须核对。真机表现待测。
camera-import.mp4 是本项目生成的 1 秒彩条和测试音，带 90 度显示旋转。它用于验证工位录像交接、去除声音和保留旋转。
两段 frame-gap 测试录像取自同目录下相应的 observed 样本，沿用其来源与许可。深蹲移除 4.00 至 5.50 秒、卧推移除 2.75 至 4.25 秒之间的画面，保留原时间轴，用于核对中断前的一次往返。
legpress-occluded.mp4 为合成遮挡样本。底片沿用 legpress-observed 的来源与许可，从第 1.5 秒叠加同目录 squat-observed 中另一名训练者的裁切画面，遮住原训练者座位。
phone-interrupted.mov 由本项目生成，画面是 96 × 160 的静音测试图。使用每秒一个关键帧的 H.264 分片 MOV，保留前两个完整分片和第三个分片的一半媒体数据，模拟写入被中止。

squat-two-lanes.mp4 为同源双人合成测试。取上表公有领域 squat-observed 从横坐标 236 开始的 360 × 406 区域，左右并排。左侧使用前 168 帧，右侧先保持首帧 48 帧后再播放，合计 7 秒、24 fps。按原片的人工标注，左侧在约 3.25 和 6.25 秒回位，右侧只在约 5.25 秒回位。两人外观相同，用于验证点选及队列恢复后不会混计。该测试不代表真实健身房多人场景的准确率。

Android 测试目录中的 squat-terminal.webm 和 squat-one-top.webm 是公有领域 squat-observed.mp4 经模拟相机和 Android 15 录制的静音 VP8 样本，取自构建 50792398859 两次运行，未再剪辑。第一段最后两帧分别位于 7.864 和 7.994 秒，末帧与容器时长相同，有两次完整回位。第二段在 8.583 秒只拍到一次清楚的末次站直，故只确认前一次回位，保留 7.98 秒附近的人工复核入口。两段只打入测试包。

Android 专用测试样本 squat-held.webm、squat-sparse.webm、squat-regular.webm 取自构建 50807229951 的三轮模拟摄像头录制。均来自前述公有领域的 squat-observed，保留原始 VP8 画面与时间轴，无音频。第一段为连续训练中的第一组，两个回位约在 5.0 和 7.9 秒。第二、三段各有 3 次回位，约在 5.2、8.4、11.4 秒和 5.0、8.0、11.1 秒。帧间最大间隔分别为 331、379、124 毫秒。测试检查较长显示时段不会被计作多次观察，同时检查匀速录制的情况。样本不随用户安装包发布。

Android 测试目录中的 squat-thigh.webm 来自上文公有领域的 squat-observed.mp4。用桌面浏览器驱动安卓测试摄像头，开录约 1.69 秒后播放原片前 6.72 秒，再保留末帧 1 秒。原始 VP8 静音录制未剪辑。两次回位约在 4.94、7.94 秒。3.796 秒处识别器在大腿上重复检测到横向躯干。回归测试使用模拟的开录选人位置，在 46、85、111 毫秒处开始分析，不代表现场锁定表现。

Android 测试目录中的 squat-turn.webm 来自 [v135 训练中回看测试](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52764495596)第一轮。安卓模拟器只使用上文公有领域的 squat-observed.mp4 驱动虚拟摄像头。原始 VP8 录像无声、未剪辑。三次回位约在 5.61、8.74、11.74 秒。原测试在 4.61 秒暂停核对本人。回放用模拟的 115 毫秒开录位置，检查同一份编码在不同解码器上的计次与中断处理。

## 模拟器连拍使用的关节点

`squat-vision.json` 由[样片关节点任务](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52581636155)在 macOS 26 Intel 上运行 [Vision 导出程序](../../scripts/export_squat_observations.swift)生成。输入为上表的 `squat-observed.mp4`。保留全部 239 帧的显示时间、框内所有人的关节点位置与置信度、模型版本及原片摘要。按帧换行，数值保持不变。没有预选人物、标记次数或写入动作结论。

部分 iOS 模拟器缺少人体姿态模型。仅在 Debug 模拟器连拍测试会话中，固定短片的路径和内容都吻合时，才按解码帧的实际时间读取这些观测值。换位反例单独平移第二次核对的躯干中心，保留衣着，要求停止自动选人。真机仍通过 Vision 分析，发布包检查会拒绝包含这份文件的应用。

### 反向取景测试

`bench-opposite.mp4`、`pulldown-opposite.mp4`、`legpress-opposite.mp4` 各由上表同名前缀的 `-observed.mp4` 水平翻转并重新编码为无声 H.264，保留完整时间轴和原始画幅。原作者及出处见对应原片。卧推来自 DVIDS 639911 的 Public Domain 作品，高位下拉的改编沿用 CC BY-SA 4.0，腿举沿用 CC BY 3.0。只放入测试资源，检查换边后的选人、计次及回看位置。这是同一批素材的对照实验，不能视作新场馆或新训练者。
