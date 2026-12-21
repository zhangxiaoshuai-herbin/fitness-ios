# 训练报告怎样指出动作问题

先说哪一次、哪个阶段看到了什么。只给一个下组能做到的提示，点「回看第几次」就能检查那一刻。先征求本人确认，再分析所选片段。训练者决定是否保存。录像和关节点都不发给教练或大模型。

## 已接入侧面录像的动作

| 动作与教学来源 | 什么时候提醒 | 下组试什么 |
| --- | --- | --- |
| [徒手深蹲 · ACE](https://www.acefitness.org/resources/everyone/exercise-library/135/bodyweight-squat/) | 从屈膝最深处起身，臀部已明显上移，肩膀还没跟上 | 脚掌踩稳，胸口和臀部一起上升 |
| [杠铃背蹲 · Squat University](https://squatuniversity.com/2016/06/03/the-technique-continuum/) | 观察起身时肩髋的相对变化。正常的躯干前倾本身不触发提醒 | 稳住躯干，让肩上的杠和臀部一起升起 |
| [俯卧撑 · ACE](https://www.acefitness.org/resources/everyone/exercise-library/41/push-up/) | 髋部在肩踝连线下方持续下沉，或明显高于连线 | 下沉时收紧腹部和臀部，让胸髋一起升起。抬得太高时，先让肩髋踝大致排到一条线上 |

报告优先定位上述现象。没有捕捉到这些现象时，比较组内屈膝或屈肘幅度，再看用时。主动停顿、不同练法和机位变化都会影响比较。只确认一次时不比较。绝不据此打合格分、推断肌肉薄弱或诊断损伤。

## 只提示用户自己检查的动作

这五项在手动记组的报告里展开查看，当前没有视频判定。即使其他动作名称相近，也不会套用。

| 动作 | 回看哪个瞬间 | 下组操作 |
| --- | --- | --- |
| [杠铃卧推 · StrongLifts](https://stronglifts.com/bench-press/) | 推起时臀部有没有离凳 | 双脚踩稳，臀部贴凳 |
| [传统硬拉 · StrongLifts](https://stronglifts.com/deadlift/) | 杠离地时是否向前绕开小腿 | 杠从脚中部上方沿腿拉起 |
| [杠铃俯身划船 · ACE](https://www.acefitness.org/resources/everyone/exercise-library/12/bent-over-row/) | 拉到最后有没有突然抬胸 | 维持躯干角度，杠拉向腹部 |
| [高位下拉 · ACE](https://www.acefitness.org/resources/everyone/exercise-library/158/seated-lat-pulldown/) | 下拉时有没有大幅后仰 | 坐稳，肩膀远离耳朵，杆拉向上胸 |
| [坐姿哑铃推举 · ACE](https://www.acefitness.org/resources/everyone/exercise-library/45/seated-overhead-press/) | 推到头顶时腰是否明显拱起 | 脚踩稳，收紧腹部再推 |

## 证据与局限

教学资料提供动作线索。代码使用的阈值是产品试验值，尚未在健身房做教练盲评。算法以显示像素计算，优先要求双侧都清晰、两侧投影接近、至少两次连续有效采样。深蹲用屈膝最深一帧作参照，检查脚踝位置和躯干投影长度是否稳定。俯卧撑看两侧髋部相对肩踝连线的垂距，按各自肩踝距离归一化。两侧不一致、只出现一次或追踪中断时，不输出这些姿势判断。单侧仍有可能用于计次。侧面画面不能可靠确认膝盖内扣、足底受力、腰椎状态或杠铃路径。

保存的分析记录只增加现象代码和对应毫秒位置，不存关节坐标。原片由用户自行管理。修改次数使分析失效时，原来的反馈不再展示。

本地运行 `node --test web/tests/rep_cycles.js web/tests/coaching.js` 可核对人工构造的动作、镜像、单帧噪声、遮挡和历史数据。运行 `python web/tests/coach_report.py` 可在隔离页面中注入已知反馈，验证跳转、保存、重开、更正和手动自查。公开样片用于核对计数、回放和人员中断，详见 [样片来源](Tests/Fixtures/SOURCES.md)。验证真实纠错效果，还需要取得同意的训练者录像和教练分别标注的异常及正常样本。
