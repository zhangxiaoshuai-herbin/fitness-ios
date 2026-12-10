# 实拍计数样本

以下短片用于开发测试。App 的安装包不包含测试资源。原片由美国海军陆战队训练与教育司令部发布，DVIDS 将两项作品标记为 Public Domain。公开视频及人物不代表对本产品的认可。[DVIDS 使用说明](https://www.dvidshub.net/about/copyright)

| 样本 | 原片与制作方 | 取段和编辑 | 本项目人工复核 |
| --- | --- | --- | --- |
| squat-observed.mp4 | [Barbell Back Squat，DVIDS 517475](https://www.dvidshub.net/video/517475/barbell-back-squat)，Cpl. Amber Jennings 摄制，Capt. Joshua Pena 发布 | 取原片 26.00 至 36.00 秒，保留原构图，缩小、静音、转为 24 fps H.264 | 完整下蹲后站起 3 次。站起约在原片 29.25、32.25、35.25 秒。 |
| bench-observed.mp4 | [Barbell Bench Press，DVIDS 639911](https://www.dvidshub.net/video/639911/barbell-bench-press)，Capt. Matthew Holfinger | 取 9.05 至 16.05 秒，裁出分屏上方的斜侧机位，静音并转为 24 fps H.264 | 逐帧复核仓库中的 167 帧短片（24 fps），共 3 次完整下放后推起。三次低位约在片内 1.50、3.38、5.25 秒，回位约在 2.38、4.25、6.12 秒。 |
| bench-occluded.mp4 | 同上两段实拍的合成干扰样本 | 将深蹲训练者的画面置于卧推训练者左侧，2.75 秒开始横移，3.5 秒覆盖其躯干。 | 遮挡前可确认卧推 1 次，遮挡后应中断，旁人的动作不计入。 |
| bench-front-view.mp4 | [Close Grip Bench Press，DVIDS 679638](https://www.dvidshub.net/video/679638/close-grip-bench-press)，Capt. Matthew Holfinger；页面标为 Public Domain | 取原片 3.60–10.30 秒，保留凳尾正面全画幅，静音并转为 24 fps。 | 4 次回位约在片内 1.50、3.33、5.00、6.67 秒。躯干与肩肘容易相互遮挡，此角度允许明确提示复核。所有显示的自动回位均须与真实推起对应。 |

次数和时刻由本项目检查连续画面得出。原发布者没有提供次数标注。测试从人工指定的训练者位置进入与 App 相同的 Vision 读帧、跟踪和计数代码，并将结果、采样帧数和处理用时写入 XCTest 附件。原片只能验证这两个动作实例。多人交叉、完全遮挡、手机热状态与器械型号需要另外评估。
