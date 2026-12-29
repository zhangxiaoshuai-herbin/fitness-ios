"""Turn a Fitness-xcresult.zip from Actions into an offline iPhone screenshot viewer.

Support the current Xcode result layout. No files are extracted or uploaded. Only
named, keep-always screenshots from TrainingFlowTests are eligible for display.
"""
import argparse
import base64
import html
import io
from pathlib import Path
import re
import struct
from zipfile import ZipFile

# Names are XCTAttachment values, not inferred from file sizes or timestamps.
PAGES = [
    ("首页", "第一次打开", "安排第一周", "按可用时间排课，或带着自己习惯的计划开始。"),
    ("首页", "首页 · 还没有计划", "第一次来", "先排一周看看，也可以直接开练。右上角是拍摄入口。"),
    ("首页", "首页 · 计划日", "今天练什么", "点动作名看整堂课的组次。今天有事，可以把这节顺延。"),
    ("首页", "首页 · 训练中", "上次记到哪儿", "重新打开应用，当前动作和已记组数还在。"),
    ("首页", "首页 · 已完成", "练完了", "从首页回看刚练完的那一场，或再开始一场自由训练。"),
    ("首页", "首页 · 休息日", "休息日", "把今天的训练顺延后，重启应用仍能看到调整后的日程。"),
    ("手记", "示例手记详情", "训练手记", "照片下方可以读全文、查看摄影来源。自己的手记单独保存。"),
    ("训练", "推荐训练周", "一周安排", "采用计划前，点进某个训练日就能修改动作和组次。"),
    ("训练", "按历史记录再练", "照上次再练", "带入上次的次数和重量，记录一组后才计入本次训练。"),
    ("训练", "下一次练前提醒", "给下次的自己", "回看时留给自己的话，重新打开 App 后仍出现在同动作的记组页。提醒不上训练分享卡。"),
    ("训练", "记组与休息", "记组与休息", "可以临时延长、缩短或跳过这次休息。"),
    ("饮食", "早餐搭配", "今天这顿怎么吃", "点餐前核对示例分量和主要食材。换一份可以看其他搭配。吃过后再记录实际用餐。"),
    ("饮食", "常点店铺管理", "两座城，分开存", "这里是模拟器示例店铺。改了忌口，关联的菜仍可管理，不再显示进店点餐按钮。"),
    ("报告", "练后报告", "这次练得怎么样", "记录跨度包含休息和中途离开的时间。达到目标、未达目标、缺重量和没记的组分开显示。"),
    ("报告", "报告用时", "练完要等多久", "这是模拟器中一次仅录像训练的用时。摘要就绪记录到页面准备显示的时刻，不能代替真机耗时。"),
    ("报告", "自动计数待核对", "上组深蹲数了 3 次", "筛出待处理的片段，先看自动次数。核对后再决定记到哪一组。此处为模拟器测试数据。"),
    ("报告", "录像记组", "核对过的 7 次", "先核对次数，再决定是否记到训练。可以新增一组，也能更新已有的一组并保留原来的重量。"),
    ("报告", "未记组预览", "看看没记的组", "核对后再决定要不要单独开练。只带入目标，从零组开始，原报告不变。"),
    ("训练", "动作负重趋势", "动作历史", "看同一动作最近几次的负重和组次。"),
    ("录像", "确认训练照", "先拍一张", "相机倒计时 5 秒。让肩膀和膝盖都入镜，确认框里是自己。此处用模拟器样片代替实拍。"),
    ("录像", "训练前锁定本人", "这次训练，记住穿着", "确认照片后，可以重拍或解除。原图不存盘，匹配只在本次训练生效。"),
    ("录像", "耳机语音教练", "戴耳机再开练", "未连接耳机时保持静音。仍然可以录像、选人、复盘。"),
    ("录像", "按训练照选人", "找到了，核对绿框", "模拟器用预标关节和真实像素展示选人流程。穿着相近可能误选，点编号可取消，确认后再分析。"),
    ("录像", "连拍第二组", "再拍一组，重新核对", "再次拍摄时重新匹配本次训练照。模拟器重复使用同一段样片，仍要本人点击才能分析。"),
    ("录像", "停止即分析第1组", "拍完第一组，直接分析", "训练照和录像开头匹配后进入分析。模拟器用样片演示，不能据此判断实际计数速度。"),
    ("录像", "停止即分析第2组", "下一组也会重新核对", "点「再拍一组」后重新检查这段的开头，不沿用上一段的选人位置。"),
    ("录像", "换位后重新点选", "看清楚再点自己", "模拟器在第二次检测时注入横向位置变化。应用保留原画面，不预选任何人。点自己的编号后，才会出现分析按钮。"),
    ("录像", "解锁后第三组", "解除后，由你点选", "解除锁定后再拍，相同的画面也不会默认选人，分析按钮要等手动选择才出现。"),
    ("录像", "工位录像入口", "健身房工位", "扫码连接或导入已有文件。画面展示连接入口。"),
    ("录像", "录像归入训练", "先拍再练", "从本机录像开始一场训练。只关联原片，核对后再记组。"),
    ("录像", "徒手深蹲仅回看", "徒手深蹲，原名保存", "这里特意选了「仅录像」来检查保存和回看。正常选择按次记录的徒手深蹲时，支持分析计次。"),
    ("录像", "录像保存后选人", "保存后，点选自己", "使用模拟器导入实拍样片，展示保存后的预览。模拟器不支持的姿态识别由 Mac 单独测试。点稍后再选可保留原片。"),
    ("录像", "按位置找人", "我在这里", "画面中只有旁人的编号时，点一下自己的上半身。虚线框标明查找范围。此处是合成的双人测试画面。"),
    ("录像", "换帧后确认本人", "你来选，才开始", "测试人员点选了 2 号。点回到原处能恢复先前的起点。模拟器用预设人物框检查交互，真实模型在 Mac 另测。"),
    ("录像", "腿举侧拍确认", "先看机位", "只有正侧面、靠背在左的斜轨腿举才尝试计次。先看原片，再选人。这张图展示机位确认，计次另由 Mac 在实拍片段上测试。"),
    ("录像", "中断后重新选人", "有人经过时", "这是界面测试模拟的中断。找一帧重新点选自己，之前数到的完整动作保留，中间看不清的部分留给你核对。"),
    ("录像", "选段与片尾预览", "选段回看", "按四分之一秒微调终点，不会裁掉原片。"),
    ("报告", "多段录像的动作重点", "先看一处", "四段演示录像中，第 1 段和第 3 段设置了相同的模拟提示。可以直接回看对应的一次，不用翻录像列表。"),
    ("报告", "回放存为下次提醒", "给下次的自己留句话", "回看后可编辑再保存，下次练这个动作时显示。示例来自模拟器预设，不是对出镜者的评价。"),
    ("报告", "Coach in the workout report", "先看下一组怎么改", "这是模拟器里的演示提示。点「回看第 2 次」可以直接打开对应的录像位置。"),
    ("报告", "Second repetition at 5.50 seconds", "回到第 2 次动作", "播放器跳到预设的 5.50 秒，建议留在画面下方，方便核对。这里演示跳转，样片中的训练者未被判定为动作有误。"),
    ("报告", "报告直接回看", "练完就能看", "从同一段录像直接打开逐次慢放或两次对照。自动计数仍需自己核对。"),
    ("录像", "训练中一键记组", "还在训练时就能记组", "先核对次数，需要时再填重量。"),
    ("报告", "一键记组前", "核对后再记组", "报告显示尚未记组的录像。确认次数后，这一组才会写入训练记录。"),
    ("报告", "重开已记训练", "重新打开训练报告", "查看已记录的次数，避免同一段录像重复记组。"),
    ("录像", "逐次节奏与循环慢放", "逐次节奏", "点选一次深蹲，按原速、半速或四分之一速循环回看。"),
    ("录像", "慢放超时恢复入口", "慢放卡住怎么办", "模拟器故意让慢放超时，检查重试和打开原片的入口。"),
    ("录像", "重试后恢复第一遍", "从第一遍重新看", "重试成功，检查第一遍动作能否正常回看。"),
    ("录像", "慢放超时后打开原片", "直接看原片", "慢放没有加载成功时，也能回到完整录像。"),
    ("录像", "分段慢放", "只看站起这一段", "按实拍录像中的弯曲定格分段。可以单独循环定格前或回位时的画面，用时为采样估计。"),
    ("录像", "两次动作对照", "第一遍和最后一遍", "拖动同一根进度条，看两次深蹲各自用时相同比例的画面。点画面可以单独慢放。"),
    ("录像", "两次弯曲定格", "弯曲时的两帧", "模拟器按 Mac 实测时间取回原片，在对应帧标出膝夹角。角度受机位影响，不用来给动作打分。"),
]
NAME_REF = re.compile(
    rb"keepAlways\]K4:name\[S6:StringK2:_vV\d+:([^\]]{1,128})\]K10:payloadRef\["
    rb"(?:T\[K2:_nV9:Reference\]|S9:Reference)K2:id\[S6:StringK2:_vV\d+:([A-Za-z0-9_~=-]{8,160})\]"
)
PNG = b"\x89PNG\r\n\x1a\n"
MAX_IMAGE = 16 * 1024 * 1024


def metadata(blob):
    if not blob.startswith(b"\x28\xb5\x2f\xfd"):
        return blob
    try:
        from compression.zstd import ZstdFile
        reader = ZstdFile(io.BytesIO(blob))
    except ImportError:
        try:
            from zstandard import ZstdDecompressor
        except ImportError:
            raise SystemExit("请使用 Python 3.14 或运行 python -m pip install zstandard") from None
        reader = ZstdDecompressor(max_window_size=64 * 1024 * 1024).stream_reader(blob)
    with reader:
        return reader.read(12 * 1024 * 1024)


def screenshots(path):
    refs = {}
    # Both photo tests capture the same three setup steps. Prefer the dedicated
    # photo flow for those labels, but keep direct-only runs independently usable.
    direct_setup = {}
    names = {entry[1] for entry in PAGES}
    with ZipFile(path) as archive:
        files = {item.filename: item for item in archive.infolist()
                 if ".xcresult/Data/data." in item.filename and 0 < item.file_size <= MAX_IMAGE}
        if sum(item.file_size for item in files.values()) > 512 * 1024 * 1024:
            raise ValueError("测试包过大，请使用单次 iPhone 测试产物。")
        for filename, info in files.items():
            if info.file_size > 3 * 1024 * 1024:
                continue
            blob = archive.read(info)
            if blob.startswith(PNG):
                continue
            record = metadata(blob)
            # A retry can attach a second image under the same label. Use
            # XCTest's result for that attempt, never the order in the zip.
            if record.startswith(b"[T[K2:_nV17:ActionTestSummaryK") and not record.endswith(
                    b"K10:testStatus[S6:StringK2:_vV7:Success]]"):
                continue
            direct = re.search(
                rb"K10:identifier\[S6:StringK2:_vV\d+:TrainingFlowTests/"
                rb"testFinishAndAnalyzeStartsEachLockedPhoneSetWithoutPickingAgain\(\)\]", record
            )
            for label, key in NAME_REF.findall(record):
                name = label.decode("utf8", "replace")
                if name in names:
                    source = filename.rsplit("data.", 1)[0] + "data." + key.decode("ascii")
                    bucket = direct_setup if direct and name in {"确认训练照", "训练前锁定本人", "耳机语音教练"} else refs
                    if name in bucket and bucket[name] != source:
                        raise ValueError(f"存在多个「{name}」截图，请使用单次 iPhone 测试结果。")
                    bucket[name] = source
        for name, source in direct_setup.items():
            refs.setdefault(name, source)
        images = {}
        for name, filename in refs.items():
            if filename not in files:
                continue
            data = archive.read(files[filename])
            if not data.startswith(PNG + b"\x00\x00\x00\rIHDR") or len(data) < 24:
                continue
            w, h = struct.unpack(">II", data[16:24])
            if 300 <= w <= 4096 and w < h <= 8192:
                images[name] = data
    return images


def build(source, output, require_all=False):
    images = screenshots(source)
    if not images:
        raise ValueError("未识别到命名截图。请确认下载的是 iPhone 界面测试结果，并检查 Xcode 格式。")
    missing = [name for _, name, _, _ in PAGES if name not in images]
    if missing and require_all:
        raise ValueError("缺少截图 " + "、".join(missing))
    pages = []
    for section, name, title, caption in PAGES:
        if name not in images:
            continue
        png = base64.b64encode(images[name]).decode("ascii")
        pages.append(f'<figure data-section="{html.escape(section)}">'
                     f'<button class="shot" aria-label="放大{title}"><img alt="{title}" '
                     f'src="data:image/png;base64,{png}"></button>'
                     f'<figcaption><strong>{title}</strong><span>{caption}</span></figcaption></figure>')
    template = Path(__file__).with_suffix(".html").read_text(encoding="utf8")
    output.write_text(template.replace("<!--SCREENS-->", "\n".join(pages)), encoding="utf8")
    print(output.name, len(pages), "张界面截图")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Fitness-xcresult.zip")
    parser.add_argument("output", type=Path, help="生成的 .html 文件")
    parser.add_argument("--require-all", action="store_true")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".html" or args.output.resolve() == Path(__file__).with_suffix(".html").resolve():
        parser.error("请为生成的预览指定单独的 HTML 文件名。")
    build(args.source, args.output, args.require_all)
