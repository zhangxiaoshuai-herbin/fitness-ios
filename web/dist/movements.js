'use strict';
const MovementLibrary = [
 {
  "name": "杠铃卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "barbell bench press 平板卧推",
  "cue": "肩胛贴凳，前臂在杠铃下方，推起后控制下放。",
  "unit": "次"
 },
 {
  "name": "上斜杠铃卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "incline barbell bench press 上胸 胸上沿 上胸肌 upper chest",
  "cue": "调好上斜凳，双脚站稳，沿可控轨迹推起。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "下斜杠铃卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "decline barbell bench press",
  "cue": "用凳垫固定双腿，有保护架或搭档时再上杠。",
  "unit": "次"
 },
 {
  "name": "哑铃卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "dumbbell bench press 平板哑铃推胸",
  "cue": "两只哑铃各自保持稳定，在胸部两侧推起。",
  "unit": "次"
 },
 {
  "name": "上斜哑铃卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "incline dumbbell press 上胸 胸上沿 上胸肌 upper chest",
  "cue": "背部贴稳上斜凳，双手从胸前上推。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "哑铃地板卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "dumbbell floor press",
  "cue": "上臂轻触地面后再推起，不靠撞地反弹。",
  "unit": "次"
 },
 {
  "name": "哑铃飞鸟",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "dumbbell fly 平板飞鸟",
  "cue": "肘部保持微屈，沿弧线收拢双臂。",
  "unit": "次"
 },
 {
  "name": "上斜哑铃飞鸟",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "incline dumbbell fly 上胸 胸上沿 上胸肌 upper chest",
  "cue": "背靠上斜凳，两臂对称打开再合拢。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "器械推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "machine chest press 坐姿推胸 坐姿推胸机 坐姿胸推",
  "cue": "调座高使手柄靠近胸部中段，背部贴垫。",
  "unit": "次"
 },
 {
  "name": "蝴蝶机夹胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "pec deck 蝴蝶夹胸 蝴蝶机飞鸟 夹胸机 蝶机夹胸",
  "cue": "肘部保持舒适角度，两侧把手在身前会合。",
  "unit": "次"
 },
 {
  "name": "绳索夹胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "cable crossover 龙门架夹胸 十字夹胸",
  "cue": "分腿站稳，把手沿弧线在胸前靠近。",
  "unit": "次"
 },
 {
  "name": "低位绳索夹胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "low to high cable fly 上胸 胸上沿 上胸肌 upper chest",
  "cue": "从低位滑轮起步，沿斜上方把双手向胸前合拢。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "史密斯卧推",
  "area": "胸部",
  "gear": "史密斯机",
  "aliases": "smith machine bench press",
  "cue": "先用空杆对好凳子位置，再设好安全挡位。",
  "unit": "次"
 },
 {
  "name": "俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "push up pushup",
  "cue": "身体保持一线，胸部与髋部一起升降。",
  "unit": "次"
 },
 {
  "name": "斜面俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "incline push up 上斜俯卧撑",
  "cue": "双手支撑在固定台面，整条躯干同步靠近台边。",
  "unit": "次"
 },
 {
  "name": "跪姿俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "kneeling push up",
  "cue": "从膝到肩保持一线，屈肘下放。",
  "unit": "次"
 },
 {
  "name": "双杠臂屈伸",
  "area": "胸部",
  "gear": "单双杠",
  "aliases": "parallel bar dip 双杠撑",
  "cue": "肩部保持稳定，用可控制的幅度屈伸手臂。",
  "unit": "次"
 },
 {
  "name": "弹力带站姿推胸",
  "area": "胸部",
  "gear": "弹力带",
  "aliases": "band chest press 站姿推胸",
  "cue": "确认胸高的固定点牢靠，前后脚站稳，将双手向前推出并慢慢收回。",
  "unit": "次"
 },
 {
  "name": "悬挂推胸",
  "area": "胸部",
  "gear": "悬挂训练带",
  "aliases": "TRX chest press 悬吊俯卧撑",
  "cue": "面朝固定点的反方向，身体保持直线，屈肘让胸靠近握把，再推起。",
  "unit": "次"
 },
 {
  "name": "下斜俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "decline push up 脚抬高俯卧撑",
  "cue": "脚尖放稳在低台上，手掌撑地，让肩、髋和脚跟一同升降。",
  "unit": "次"
 },
 {
  "name": "高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "lat pulldown lat pull down 宽握下拉 背阔肌下拉 高位拉背 背阔 背宽 lats latissimus dorsi",
  "cue": "调好压腿垫，将肘拉向身体两侧，再控制还原。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "窄握下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "close grip pulldown V把下拉 三角把下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "握住窄把，肘部沿躯干附近向下移动。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "反握高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "underhand lat pulldown 背阔 背宽 lats latissimus dorsi",
  "cue": "掌心朝向自己，向上胸拉回，不后仰猛拽。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "单臂高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "single arm pulldown 背阔 背宽 lats latissimus dorsi",
  "cue": "单手握高位把手，稳定躯干，把肘拉向同侧髋部。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "直臂下压",
  "area": "背部",
  "gear": "绳索",
  "aliases": "straight arm pulldown 直臂下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "肘角基本不变，肩带动把手向大腿移动。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "坐姿绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "seated cable row 坐姿划船 低位划船 低位划船 龙门架坐姿划船",
  "cue": "脚踩稳踏板，肘向后带，把手拉向腹部。",
  "unit": "次"
 },
 {
  "name": "单臂绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "single arm cable row",
  "cue": "躯干朝前，避免用扭腰代替拉动。",
  "unit": "次"
 },
 {
  "name": "杠铃俯身划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "barbell row 杠铃划船",
  "cue": "保持髋部后移的俯身姿势，将杠铃拉向腹部。",
  "unit": "次"
 },
 {
  "name": "潘德雷划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "pendlay row",
  "cue": "每次从静止杠铃开始，保持俯身角度。",
  "unit": "次"
 },
 {
  "name": "单臂哑铃划船",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "one arm dumbbell row 单手划船",
  "cue": "一手支撑凳面，另一侧肘向后拉，不转动躯干。",
  "unit": "次"
 },
 {
  "name": "哑铃划船",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "bent over dumbbell row 双臂划船",
  "cue": "俯身持两只哑铃，两肘向髋部方向拉。",
  "unit": "次"
 },
 {
  "name": "上斜凳胸托划船",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "chest supported dumbbell row",
  "cue": "胸贴凳面，保持颈部自然，向后拉肘。",
  "unit": "次"
 },
 {
  "name": "T杆划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "t bar row T杠划船",
  "cue": "髋部后移，沿杆端弧线向躯干拉近。",
  "unit": "次"
 },
 {
  "name": "器械划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "machine row 胸托划船机",
  "cue": "调好胸垫位置，肘向后走，胸部保持贴垫。",
  "unit": "次"
 },
 {
  "name": "正握引体向上",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "pull up 引体向上 背阔 背宽 lats latissimus dorsi",
  "cue": "掌心向前，从稳定悬垂开始，向下拉肘。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "反握引体向上",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "chin up 反手引体 背阔 背宽 lats latissimus dorsi",
  "cue": "掌心朝向自己，减少身体摆动。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "辅助引体向上",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "assisted pull up 背阔 背宽 lats latissimus dorsi",
  "cue": "选择能控制全程的辅助配重，膝部稳定放在垫上。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "反向划船",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "inverted row 澳式引体",
  "cue": "身体成一线，胸口拉向固定横杆。",
  "unit": "次"
 },
 {
  "name": "弹力带划船",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "resistance band row",
  "cue": "先固定弹力带，保持躯干稳定，再向后拉肘。",
  "unit": "次"
 },
 {
  "name": "俯卧Y提拉",
  "area": "背部",
  "gear": "徒手",
  "aliases": "prone y raise 俯卧 Y 提拉",
  "cue": "手臂摆成 Y 形轻轻抬离地面，颈部保持放松。",
  "unit": "次"
 },
 {
  "name": "悬挂划船",
  "area": "背部",
  "gear": "悬挂训练带",
  "aliases": "TRX row suspension row 悬吊划船",
  "cue": "面对固定点握稳把手，脚踩实，屈肘把胸拉向把手，再缓慢伸臂。",
  "unit": "次"
 },
 {
  "name": "肩胛引体",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "scapular pull up 肩胛下沉引体",
  "cue": "悬垂握稳，保持肘伸直，用肩胛的小幅下沉带起身体，再控制回落。",
  "unit": "次"
 },
 {
  "name": "器械上拉",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "machine pullover 鹦鹉螺上拉",
  "cue": "按器械调好座高，手臂贴紧垫面，沿弧线向下压，再缓慢回位。",
  "unit": "次"
 },
 {
  "name": "站姿杠铃推举",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "overhead press OHP 军事推举 肩前束 前肩 front delts anterior deltoid",
  "cue": "双脚站稳，从肩前把杠推向头顶。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "坐姿哑铃推举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "seated dumbbell shoulder press 哑铃肩推 肩前束 前肩 front delts anterior deltoid",
  "cue": "背部贴稳凳面，推举过程中手腕保持中立。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "阿诺德推举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "arnold press",
  "cue": "从胸前起始，随推举平缓转动前臂。",
  "unit": "次"
 },
 {
  "name": "器械肩推",
  "area": "肩部",
  "gear": "固定器械",
  "aliases": "machine shoulder press 坐姿推肩机 推肩机 肩前束 前肩 front delts anterior deltoid",
  "cue": "调好座椅，使起始手柄位于舒适肩高位置。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "地雷管推举",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "landmine press 炮筒推举",
  "cue": "面对固定杆端，沿斜上方推，不扭腰借力。",
  "unit": "次"
 },
 {
  "name": "哑铃侧平举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "lateral raise 侧平举 肩中束 侧肩 lateral delts side delts",
  "cue": "肘部微屈，手臂向身体两侧抬起后慢放。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "绳索侧平举",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable lateral raise 肩中束 侧肩 lateral delts side delts",
  "cue": "侧对低位滑轮，在绳索持续张力下外展手臂。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "器械侧平举",
  "area": "肩部",
  "gear": "固定器械",
  "aliases": "machine lateral raise 肩中束 侧肩 lateral delts side delts",
  "cue": "调好座高，让上臂与垫子保持接触。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "哑铃前平举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "front raise 肩前束 前肩 front delts anterior deltoid",
  "cue": "从大腿前方抬起手臂，避免身体前后摆。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "俯身反向飞鸟",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "rear delt fly 后束飞鸟 肩后束 后肩 rear delts posterior deltoid",
  "cue": "髋部后移，双臂沿两侧打开。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "反向蝴蝶机",
  "area": "肩部",
  "gear": "固定器械",
  "aliases": "reverse pec deck 反向飞鸟机 蝴蝶机反向飞鸟 俯身飞鸟机 反向蝶机 后束飞鸟机 肩后束 后肩 rear delts posterior deltoid",
  "cue": "面朝胸垫坐稳，将把手向两侧打开。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "绳索面拉",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "face pull 面拉 龙门架面拉 肩后束 后肩 rear delts posterior deltoid",
  "cue": "把绳索向面部两侧拉开，避免耸肩。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "弹力带拉开",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "band pull apart 肩后束 后肩 rear delts posterior deltoid",
  "cue": "双手在胸前握带，两臂向外拉开。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "弹力带外旋",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "band external rotation",
  "cue": "肘贴身体，在肘部位置稳定时向外转动前臂。",
  "unit": "次"
 },
 {
  "name": "哑铃耸肩",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "dumbbell shrug 斜方肌上束 upper traps upper trapezius",
  "cue": "双臂自然垂下，双肩向上提起再放回。",
  "unit": "次",
  "focus": "上斜方肌"
 },
 {
  "name": "折刀俯卧撑",
  "area": "肩部",
  "gear": "徒手",
  "aliases": "pike push up 屈体俯卧撑 派克俯卧撑",
  "cue": "髋抬高形成倒V，双手撑稳，屈肘让头朝两手之间的前方下降，再推起。",
  "unit": "次"
 },
 {
  "name": "绳索肩外旋",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable external rotation 肩袖外旋",
  "cue": "侧对低滑轮，肘弯曲贴近躯干，前臂向外转，保持躯干朝前。",
  "unit": "次"
 },
 {
  "name": "侧卧肩外旋",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "side lying external rotation 侧卧外旋",
  "cue": "侧卧，上臂贴身屈肘，托起轻哑铃转动前臂，控制回落。",
  "unit": "次"
 },
 {
  "name": "杠铃弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "barbell curl 二头弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "上臂贴近身体，屈肘举起杠铃。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "曲杆弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "ez bar curl EZ杠弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "握住弯折处，使手腕处于舒适角度。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "哑铃交替弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "alternating dumbbell curl 二头 二头肌 手臂前侧 biceps",
  "cue": "双手交替屈肘，身体保持稳定。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "锤式弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "hammer curl 锤举",
  "cue": "掌心相对，保持中立握法完成屈伸。",
  "unit": "次"
 },
 {
  "name": "上斜哑铃弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "incline dumbbell curl 二头 二头肌 手臂前侧 biceps",
  "cue": "背靠斜凳，让上臂自然垂落再屈肘。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "牧师凳弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "preacher curl 传教士弯举 斜托弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "上臂贴靠托板，缓慢还原。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "集中弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "concentration curl 二头 二头肌 手臂前侧 biceps",
  "cue": "把上臂靠在大腿内侧，保持肘的位置。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "绳索弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "cable curl 二头 二头肌 手臂前侧 biceps",
  "cue": "面对低位滑轮，屈肘把手柄拉向肩前。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "反握弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "reverse curl 反手弯举",
  "cue": "手背朝上握杆，保持手腕稳定。",
  "unit": "次"
 },
 {
  "name": "直杆下压",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "triceps pushdown 肱三头下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "肘留在身体两侧，伸肘将直杆压下。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "绳索下压",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "rope pushdown 绳索臂屈伸 龙门架三头下压 三头绳下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "向下伸肘，末端让两条绳尾自然分开。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "绳索过顶臂屈伸",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "overhead cable extension 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "背对滑轮，在头顶方向缓慢伸肘。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "哑铃过顶臂屈伸",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "overhead dumbbell extension 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "固定上臂位置，在头后屈肘、向上伸展。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "仰卧臂屈伸",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "skull crusher 法式臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "躺稳凳面，上臂稳定，控制杠铃下放。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "窄握卧推",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "close grip bench press 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "使用舒适窄握距，肘部靠近躯干。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "哑铃后踢",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "triceps kickback 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "俯身并固定上臂，向后伸肘。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "腕弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "wrist curl",
  "cue": "前臂有支撑，仅让手腕屈伸。",
  "unit": "次"
 },
 {
  "name": "反向腕弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "reverse wrist curl 腕伸",
  "cue": "前臂稳放在支撑面，手背朝上，手腕缓慢抬起并回落。",
  "unit": "次"
 },
 {
  "name": "弹力带弯举",
  "area": "手臂",
  "gear": "弹力带",
  "aliases": "resistance band biceps curl 脚踩弹力带弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "踩牢带子中段，肘靠近身侧，双手向肩弯举并控制还原。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "悬挂臂屈伸",
  "area": "手臂",
  "gear": "悬挂训练带",
  "aliases": "TRX triceps extension 悬吊臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "背对固定点，双手握紧，弯肘让把手靠近额头，再伸肘推回。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "杠铃背蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "barbell back squat 杠铃深蹲 后蹲 杠铃后蹲",
  "cue": "确认保护杠高度，脚掌压稳再下蹲和站起。",
  "unit": "次"
 },
 {
  "name": "杠铃前蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "front squat 杠铃前深蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "杠铃稳在肩前，保持躯干稳定。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "徒手深蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "bodyweight squat 空蹲",
  "cue": "双脚踩稳，髋和膝一起屈曲再伸直。",
  "unit": "次"
 },
 {
  "name": "哑铃杯式深蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "goblet squat 高脚杯深蹲",
  "cue": "把哑铃靠近胸前，保持脚掌贴地。",
  "unit": "次"
 },
 {
  "name": "史密斯深蹲",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith squat",
  "cue": "先用空杆确认脚位，设好安全挡位。",
  "unit": "次"
 },
 {
  "name": "哈克深蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "hack squat 哈克机 哈克蹲 斜轨哈克 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "背部贴靠滑架，沿轨道屈膝下放。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "腰带深蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "belt squat 负重腰带深蹲 腰挂深蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "系稳负重腰带，在平台上保持脚底稳定。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "腿举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "leg press 倒蹬 腿推 倒蹬机 蹬腿机 45度腿举 45°腿举 45度倒蹬 倾斜腿推 斜轨腿举 incline leg press angled leg press 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "调整靠背，脚掌踩实踏板，控制滑架还原。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "单腿腿举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg press 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "单脚踩稳踏板，骨盆保持贴靠坐垫。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "坐姿腿屈伸",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "leg extension 腿伸展 踢腿机 大腿伸展机 坐姿伸腿机 腿伸机 股四头肌伸腿 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "让膝部对准器械转轴，伸膝再缓慢回落。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "俯卧腿弯举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "lying leg curl 趴姿腿弯举 俯卧勾腿 俯卧腿屈 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "膝对准转轴，脚跟向臀部方向弯曲。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "坐姿腿弯举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "seated leg curl 坐姿勾腿 坐姿腿屈 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "固定大腿压垫，屈膝向后拉。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "保加利亚分腿蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "bulgarian split squat 保加利亚蹲 保蹲",
  "cue": "后脚轻放在凳面，前脚稳定承重。",
  "unit": "次"
 },
 {
  "name": "原地分腿蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "split squat 剪蹲",
  "cue": "前后站立，双脚保持原位，竖直下降。",
  "unit": "次"
 },
 {
  "name": "反向箭步蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "reverse lunge 后撤弓步",
  "cue": "单脚后撤，前脚踩稳后回到站姿。",
  "unit": "次"
 },
 {
  "name": "行走箭步蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "walking lunge 行进弓步",
  "cue": "每次迈步后先稳住身体，再向下屈膝。",
  "unit": "次"
 },
 {
  "name": "侧弓步",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "lateral lunge 侧向箭步蹲",
  "cue": "向一侧迈步，髋部坐向承重腿。",
  "unit": "次"
 },
 {
  "name": "登阶",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "step up 踏箱",
  "cue": "整只前脚踩在稳固平台上，再站直。",
  "unit": "次"
 },
 {
  "name": "站姿提踵",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "standing calf raise 提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "保持平衡，踮起脚跟再缓慢落下。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "坐姿提踵",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "seated calf raise 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "前脚掌踩稳，膝盖压垫固定后抬起脚跟。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "靠墙静蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "wall sit 靠墙蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "背靠墙，双脚稳定，在舒适高度保持。",
  "unit": "秒",
  "focus": "股四头肌"
 },
 {
  "name": "胫骨前肌抬脚",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "tibialis raise",
  "cue": "脚跟着地，向上抬起脚尖。",
  "unit": "次"
 },
 {
  "name": "椅子坐站",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "chair sit to stand 椅子深蹲 坐站起立",
  "cue": "将稳固的椅子抵墙，双脚踩实，起身站直，再控制坐下。",
  "unit": "次"
 },
 {
  "name": "健身球腿弯举",
  "area": "腿部",
  "gear": "健身球",
  "aliases": "stability ball hamstring curl 瑞士球腿弯举 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "仰卧把脚跟搭在球上，抬髋，屈膝把球拉近，再控制滚回。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "台阶下蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "step down 单腿下台阶",
  "cue": "单脚站在低台边缘，缓慢屈膝，让另一侧脚跟轻触地面后起身。",
  "unit": "次"
 },
 {
  "name": "单腿提踵",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "single leg calf raise 单脚提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "单手轻扶固定物，单脚站稳，脚跟缓慢抬起再落下，左右分别记录。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "前向箭步蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "forward lunge 前弓步",
  "cue": "向前迈出一步，两膝弯曲，前脚踩实推回站姿，左右分别记录。",
  "unit": "次"
 },
 {
  "name": "传统硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "conventional deadlift 杠铃硬拉 常规硬拉 屈腿硬拉 deadlift conventional deadlift",
  "cue": "杠靠近小腿，髋和膝一起伸展使杠贴身上升。",
  "unit": "次"
 },
 {
  "name": "相扑硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "sumo deadlift",
  "cue": "宽站距、双手位于两腿之间，贴身起杠。",
  "unit": "次"
 },
 {
  "name": "陷阱杠硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "trap bar deadlift 六角杠硬拉 六边杠硬拉 六角杠硬拉 六边形杠铃硬拉 hex bar deadlift trap bar deadlift",
  "cue": "站在杠中央，均匀握住两侧把手后起身。",
  "unit": "次"
 },
 {
  "name": "杠铃罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "barbell romanian deadlift RDL 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "膝微屈，向后推髋，使杠沿腿部下移。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "哑铃罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "dumbbell RDL 罗马尼亚硬拉 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "哑铃贴近双腿，髋向后移动，随后站直。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "单腿罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "single leg RDL 单腿硬拉 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "支撑腿微屈，髋部保持朝前。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "杠铃臀推",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "barbell hip thrust 臀冲 伸髋 臀肌 glute max gluteus maximus",
  "cue": "上背靠稳凳沿，以髋部伸展带动杠铃。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "器械臀推",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "hip thrust machine 臀推机 伸髋 臀肌 glute max gluteus maximus",
  "cue": "固定腰带或压垫，双脚踩稳平台后抬髋。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "臀桥",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "glute bridge 伸髋 臀肌 glute max gluteus maximus",
  "cue": "仰卧屈膝，脚掌踩稳，伸髋再落下。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "单腿臀桥",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "single leg bridge 伸髋 臀肌 glute max gluteus maximus",
  "cue": "一侧脚踩地抬髋，骨盆保持水平。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "绳索髋拉",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "cable pull through 绳索拉胯",
  "cue": "背对低位滑轮，绳索从两腿间通过，向后推髋。",
  "unit": "次"
 },
 {
  "name": "绳索后踢腿",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "cable glute kickback 龙门架后踢腿 伸髋 臀肌 glute max gluteus maximus",
  "cue": "保持骨盆稳定，腿从髋部向后伸。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "坐姿髋外展",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "hip abduction 外展机 髋外展机 坐姿开腿 臀外展机 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "背部稳定，双腿向两侧推开压垫。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "坐姿髋内收",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "hip adduction 内收机 夹腿机 坐姿夹腿 大腿内侧 内收肌 adductors",
  "cue": "调到舒适的起始宽度，向内合拢双腿。",
  "unit": "次",
  "focus": "髋内收肌群"
 },
 {
  "name": "弹力带侧步",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "lateral band walk 螃蟹走 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "保持弹力带有张力，小步向侧面移动。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "蚌式开合",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "clamshell 蚌式 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "侧卧屈膝，脚跟保持接触，缓慢打开上侧膝盖。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "罗马椅背伸",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "back extension 山羊挺身 罗马椅挺身 45度背伸 45度山羊挺身",
  "cue": "压垫位于髋折处，从髋部折叠后回到一线。",
  "unit": "次"
 },
 {
  "name": "壶铃摆动",
  "area": "臀髋",
  "gear": "壶铃",
  "aliases": "kettlebell swing 壶铃摇摆",
  "cue": "以髋部后移和伸展带动壶铃摆动。",
  "unit": "次"
 },
 {
  "name": "侧卧抬腿",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "side lying hip abduction 侧卧髋外展 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "侧卧保持骨盆上下叠齐，上侧腿向侧上方抬起，再慢慢放下。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "四点跪姿后踢腿",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "quadruped hip extension donkey kick 驴踢 伸髋 臀肌 glute max gluteus maximus",
  "cue": "双手双膝支撑，保持屈膝，脚跟向后上方推，腰部保持平稳。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "臀桥交替抬脚",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "glute bridge march 行军臀桥 伸髋 臀肌 glute max gluteus maximus",
  "cue": "臀桥顶端保持髋稳定，两脚交替略微抬离地面，每次抬脚记一次。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "壶铃硬拉",
  "area": "臀髋",
  "gear": "壶铃",
  "aliases": "kettlebell deadlift",
  "cue": "壶铃放在双脚之间，屈髋握把，脚掌踩实后站直，再沿原路放回。",
  "unit": "次"
 },
 {
  "name": "平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "plank 前臂支撑",
  "cue": "肘在肩下，以前臂与脚尖支撑躯干。",
  "unit": "秒"
 },
 {
  "name": "侧平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "side plank 侧桥 侧腹 侧腰 obliques",
  "cue": "肩在肘上方，侧向抬起髋部并保持。",
  "unit": "秒",
  "focus": "腹斜肌"
 },
 {
  "name": "死虫式",
  "area": "核心",
  "gear": "徒手",
  "aliases": "dead bug",
  "cue": "仰卧，交替伸出对侧手脚，保持腰背稳定。",
  "unit": "次"
 },
 {
  "name": "鸟狗式",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bird dog",
  "cue": "四点支撑，伸出对侧手臂和腿，避免身体侧倾。",
  "unit": "次"
 },
 {
  "name": "卷腹",
  "area": "核心",
  "gear": "徒手",
  "aliases": "crunch 腹肌 rectus abdominis abs",
  "cue": "仰卧屈膝，轻抬肩背，避免用手拉颈部。",
  "unit": "次",
  "focus": "腹直肌"
 },
 {
  "name": "反向卷腹",
  "area": "核心",
  "gear": "徒手",
  "aliases": "reverse crunch 腹肌 rectus abdominis abs",
  "cue": "屈膝把骨盆轻轻卷离地面，再控制回落。",
  "unit": "次",
  "focus": "腹直肌"
 },
 {
  "name": "绳索卷腹",
  "area": "核心",
  "gear": "绳索",
  "aliases": "cable crunch 跪姿卷腹 腹肌 rectus abdominis abs",
  "cue": "稳住髋部，随躯干卷曲让绳索下移。",
  "unit": "次",
  "focus": "腹直肌"
 },
 {
  "name": "悬垂举膝",
  "area": "核心",
  "gear": "单双杠",
  "aliases": "hanging knee raise",
  "cue": "减少摆动，屈膝向腹部抬起。",
  "unit": "次"
 },
 {
  "name": "悬垂举腿",
  "area": "核心",
  "gear": "单双杠",
  "aliases": "hanging leg raise",
  "cue": "从稳定悬垂开始，在控制范围内抬起双腿。",
  "unit": "次"
 },
 {
  "name": "健腹轮跪姿前滚",
  "area": "核心",
  "gear": "健腹轮",
  "aliases": "ab wheel rollout 健腹轮",
  "cue": "双膝支撑，保持躯干稳定，缓慢推出和拉回。",
  "unit": "次"
 },
 {
  "name": "帕洛夫推",
  "area": "核心",
  "gear": "绳索",
  "aliases": "pallof press 抗旋转推 侧腹 侧腰 obliques",
  "cue": "侧对滑轮，将把手向前推出，抵抗躯干旋转。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "登山跑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "mountain climber 登山者",
  "cue": "高位支撑，交替把膝盖带向胸前。",
  "unit": "秒"
 },
 {
  "name": "中空支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "hollow hold 腹肌 rectus abdominis abs",
  "cue": "仰卧抬起肩与腿，按能保持腰背稳定的幅度停留。",
  "unit": "秒",
  "focus": "腹直肌"
 },
 {
  "name": "农夫行走",
  "area": "核心",
  "gear": "哑铃",
  "aliases": "farmer walk 农夫走",
  "cue": "双手提重物，步幅平稳，避免歪向一边。",
  "unit": "秒"
 },
 {
  "name": "单侧负重行走",
  "area": "核心",
  "gear": "壶铃",
  "aliases": "suitcase carry 手提箱行走",
  "cue": "单侧提壶铃行走，保持双肩和骨盆水平。",
  "unit": "秒"
 },
 {
  "name": "绳索伐木",
  "area": "核心",
  "gear": "绳索",
  "aliases": "cable wood chop 砍柴式 高位向下伐木 高到低伐木 high to low cable wood chop 侧腹 侧腰 obliques",
  "cue": "侧对高滑轮，双手握柄斜向对侧髋前下拉，脚与髋随转动，左右分别记录。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "平板支撑摸肩",
  "area": "核心",
  "gear": "徒手",
  "aliases": "plank shoulder tap 交替触肩",
  "cue": "高位支撑，双脚分开，一手触碰对侧肩膀再撑回，每次触肩记一次。",
  "unit": "次"
 },
 {
  "name": "仰卧交替触踝",
  "area": "核心",
  "gear": "徒手",
  "aliases": "alternating heel touch 侧向触踵",
  "cue": "屈膝仰卧，略抬肩胛，交替向两侧脚跟伸手，每次触及记一次。",
  "unit": "次"
 },
 {
  "name": "健身球前滚",
  "area": "核心",
  "gear": "健身球",
  "aliases": "stability ball rollout 瑞士球前滚",
  "cue": "跪姿将前臂放在球上，缓慢向前滚球，在能保持腰背稳定的位置收回。",
  "unit": "次"
 },
 {
  "name": "熊爬",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bear crawl 熊式爬行",
  "cue": "四点支撑，膝盖略离地，对侧手脚小步交替移动，保持背部平稳。",
  "unit": "秒"
 },
 {
  "name": "轻松步行",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "walking 散步 休闲步行 慢走",
  "cue": "选择平整路线，以能轻松交谈的速度步行。",
  "unit": "分钟"
 },
 {
  "name": "跑步机快走",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "treadmill walk 爬坡走",
  "cue": "先熟悉速度和坡度，保持自然步幅。",
  "unit": "分钟"
 },
 {
  "name": "跑步机慢跑",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "treadmill jog 跑步",
  "cue": "从步行过渡到慢跑，站在跑带中间。",
  "unit": "分钟"
 },
 {
  "name": "椭圆机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "elliptical 椭圆仪",
  "cue": "双脚贴稳踏板，顺着器械轨道运动。",
  "unit": "分钟"
 },
 {
  "name": "固定自行车",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "stationary bike 单车",
  "cue": "调座高使踩到底时膝仍微屈，保持平稳踏频。",
  "unit": "分钟"
 },
 {
  "name": "划船机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "rowing ergometer 室内划船",
  "cue": "先蹬腿、再伸髋、最后拉把，回程顺序反过来。",
  "unit": "分钟"
 },
 {
  "name": "楼梯机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "stair climber 登阶机",
  "cue": "按能控制的节奏换步，避免全身重量压在扶手。",
  "unit": "分钟"
 },
 {
  "name": "跳绳",
  "area": "全身与有氧",
  "gear": "跳绳",
  "aliases": "jump rope",
  "cue": "用手腕带绳，落地轻而稳。",
  "unit": "秒"
 },
 {
  "name": "开合跳",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "jumping jack",
  "cue": "两脚向侧面打开再合拢，落地时膝部微屈。",
  "unit": "次"
 },
 {
  "name": "波比跳",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "burpee",
  "cue": "按自己能控制的速度在站立和支撑间转换。",
  "unit": "次"
 },
 {
  "name": "战绳交替摆动",
  "area": "全身与有氧",
  "gear": "战绳",
  "aliases": "battle ropes",
  "cue": "双脚站稳，左右手交替带动绳浪。",
  "unit": "秒"
 },
 {
  "name": "壶铃提拉深蹲推举",
  "area": "全身与有氧",
  "gear": "壶铃",
  "aliases": "kettlebell clean squat press",
  "cue": "分清上架、下蹲和推举三个阶段，再连贯完成。",
  "unit": "次"
 },
 {
  "name": "上举练习",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "overhead reach 肩上举",
  "cue": "站稳后双臂向上伸展，控制肋骨位置。",
  "unit": "次"
 },
 {
  "name": "风阻单车",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "air bike assault bike 风扇车",
  "cue": "先调好座位，双脚持续踩踏，双手自然推拉，按运动时间记录。",
  "unit": "分钟"
 },
 {
  "name": "滑雪机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "ski erg skierg 滑雪测功仪",
  "cue": "面向机器握住两柄，屈髋把手柄拉向大腿两侧，再控制手柄回升。",
  "unit": "分钟"
 },
 {
  "name": "原地高抬腿",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "high knees 原地高抬膝",
  "cue": "躯干保持直立，左右膝交替抬起，按可以维持的节奏落脚。",
  "unit": "秒"
 },
 {
  "name": "踏步开合",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "step jack 低冲击开合步",
  "cue": "交替向侧方踏出一步，同时抬臂，再收脚回到中心。",
  "unit": "秒"
 },
 {
  "name": "户外跑步",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "outdoor running 路跑 户外慢跑",
  "cue": "选择平整路线，以能维持的节奏前进，按实际跑步时间记录。",
  "unit": "分钟"
 },
 {
  "name": "猫牛式",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "cat cow",
  "cue": "四点支撑，缓慢交替拱背与伸展背部。",
  "unit": "次"
 },
 {
  "name": "胸椎开书",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "open book 胸椎旋转",
  "cue": "侧卧屈膝，胸口随上侧手臂缓慢打开。",
  "unit": "次"
 },
 {
  "name": "墙面滑手",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wall slide 靠墙滑臂",
  "cue": "背靠墙，把手臂在舒适范围内向上滑动。",
  "unit": "次"
 },
 {
  "name": "踝关节触墙",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "knee to wall 踝背屈",
  "cue": "脚跟保持着地，让膝盖沿脚尖方向接近墙面。",
  "unit": "次"
 },
 {
  "name": "半跪髋屈肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "hip flexor stretch",
  "cue": "一膝跪地，保持骨盆稳定，轻轻前移。",
  "unit": "秒"
 },
 {
  "name": "坐姿90/90转髋",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "90 90 hip switch",
  "cue": "双膝弯曲坐稳，缓慢改变双腿朝向。",
  "unit": "次"
 },
 {
  "name": "肩胛俯卧撑",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "scapular push up",
  "cue": "保持肘部伸直，通过肩胛移动推远地面。",
  "unit": "次"
 },
 {
  "name": "小腿靠墙拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wall calf stretch",
  "cue": "双手扶墙，后脚跟贴地，保持轻微牵拉感。",
  "unit": "秒"
 },
 {
  "name": "四点跪姿穿针",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "thread the needle 穿针引线 胸椎旋转",
  "cue": "四点支撑，一手从另一臂下方穿过，缓慢转动上背，再回到中央。",
  "unit": "次"
 },
 {
  "name": "仰卧四字拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "supine figure four stretch 梨状肌拉伸",
  "cue": "仰卧将脚踝搭在另一侧大腿上，轻轻拉近支撑腿，左右分别计时。",
  "unit": "秒"
 },
 {
  "name": "跪姿内收肌后坐",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "adductor rock back 大腿内侧后坐",
  "cue": "一侧腿伸向侧方，双手支撑，髋缓慢后移再回到起点，左右分别记录。",
  "unit": "次"
 },
 {
  "name": "站姿股四头肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "standing quadriceps stretch 站姿大腿前侧拉伸",
  "cue": "扶稳固定物，屈膝轻握脚踝，让两膝接近，在大腿前侧有轻微拉伸感处停留。",
  "unit": "秒"
 },
 {
  "name": "墙壁俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "wall push up 靠墙俯卧撑",
  "cue": "双手抵墙，身体保持一条直线，屈肘靠近墙面后推回。",
  "unit": "次"
 },
 {
  "name": "哑铃挤压卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "hex press squeeze press 对握挤压推胸",
  "cue": "在平凳上让两只哑铃轻轻相贴，从胸前上推并缓慢回落。",
  "unit": "次"
 },
 {
  "name": "单臂绳索推胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "single arm cable chest press 龙门架单手推胸",
  "cue": "前后脚站稳，胸口朝前，将把手向正前方推出，再控制收回。",
  "unit": "次"
 },
 {
  "name": "弹力带辅助引体向上",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "band assisted pull up 弹力带引体 背阔 背宽 lats latissimus dorsi",
  "cue": "检查带体与单杠的固定处，利用弹力辅助上拉，下降时避免摆动。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "半跪单臂绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "half kneeling cable row 半跪姿划船",
  "cue": "面向滑轮半跪，骨盆保持朝前，屈肘把把手拉向肋侧。",
  "unit": "次"
 },
 {
  "name": "哑铃仰卧上拉",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "dumbbell pullover 仰卧直臂上拉",
  "cue": "双手托稳哑铃，肘部微屈，从胸口上方缓慢移向头后再收回。",
  "unit": "次"
 },
 {
  "name": "哑铃俯卧T举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "prone T raise 俯卧T字平举",
  "cue": "胸口俯靠斜凳，用轻重量将双臂向两侧打开，避免耸肩。",
  "unit": "次"
 },
 {
  "name": "单臂壶铃推举",
  "area": "肩部",
  "gear": "壶铃",
  "aliases": "single arm kettlebell press 壶铃肩推",
  "cue": "壶铃靠在前臂外侧，从肩旁向上推起，身体保持直立。",
  "unit": "次"
 },
 {
  "name": "杠铃耸肩",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "barbell shrug 斜方肌耸肩 斜方肌上束 upper traps upper trapezius",
  "cue": "两手持杠置于身前，肩膀竖直提起再下降，手肘维持伸展。",
  "unit": "次",
  "focus": "上斜方肌"
 },
 {
  "name": "蜘蛛弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "spider curl 俯卧上斜凳弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "胸靠斜凳，让上臂自然下垂，屈肘提起哑铃后缓慢放下。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "佐特曼弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "zottman curl 翻腕弯举",
  "cue": "掌心朝上弯举，到顶后缓慢转为掌心朝下，再控制下降。",
  "unit": "次"
 },
 {
  "name": "单臂绳索下压",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "single arm cable pushdown 龙门架单手下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "上臂贴近体侧，伸肘向下推，再控制把手回到起点。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "箱式深蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "box squat 箱蹲",
  "cue": "将稳固训练箱放在架内，向后下蹲轻触箱面，保持张力后起身。",
  "unit": "次"
 },
 {
  "name": "地雷管深蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "landmine squat 地雷杆深蹲",
  "cue": "固定杠的一端，双手将另一端托在胸前，屈髋屈膝下蹲后起身。",
  "unit": "次"
 },
 {
  "name": "滑盘腿弯举",
  "area": "腿部",
  "gear": "滑盘",
  "aliases": "slider leg curl 滑垫屈膝 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "仰卧，双脚跟踩滑盘，抬髋后将脚跟拉近臀部，再缓慢滑出。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "侧向登阶",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "lateral step up 侧上台阶",
  "cue": "侧面对稳固踏台，靠近踏台的脚踩稳后站起，再原路控制下降。",
  "unit": "次"
 },
 {
  "name": "支撑脚罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "B stance RDL kickstand 短距交错站姿硬拉 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "前脚承重，后脚点地辅助平衡，髋向后移，哑铃贴近前腿。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "蛙式臀桥",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "frog pump 青蛙泵 伸髋 臀肌 glute max gluteus maximus",
  "cue": "仰卧脚底相对、膝自然外展，从髋部抬起臀部再放下。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "弹力带站姿髋外展",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "standing band hip abduction 站姿弹力带侧抬腿 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "扶稳支撑物，保持骨盆水平，将一侧腿向外打开再收回。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "健身球搅锅",
  "area": "核心",
  "gear": "健身球",
  "aliases": "stir the pot 健身球画圈",
  "cue": "前臂撑球，保持身体稳定，用双肘在球面缓慢画小圈。",
  "unit": "秒"
 },
 {
  "name": "侧桥提髋",
  "area": "核心",
  "gear": "徒手",
  "aliases": "side plank hip lift 侧支撑提髋 侧腹 侧腰 obliques",
  "cue": "侧卧以前臂支撑，沿身体侧面抬高骨盆，再控制下降。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "船式静止",
  "area": "核心",
  "gear": "徒手",
  "aliases": "boat pose 船式保持",
  "cue": "屈膝坐稳后稍向后倾，保持胸口展开，找到能稳定呼吸的位置。",
  "unit": "秒"
 },
 {
  "name": "健身球收膝",
  "area": "核心",
  "gear": "健身球",
  "aliases": "stability ball knee tuck 瑞士球收膝",
  "cue": "双手撑地、小腿放球上，慢慢收膝带动球向前，再伸回。",
  "unit": "次"
 },
 {
  "name": "雪橇推行",
  "area": "全身与有氧",
  "gear": "雪橇",
  "aliases": "sled push 推雪橇",
  "cue": "双手扶稳推杆，躯干保持稳定，小步连续推动雪橇，按工作时间记录。",
  "unit": "秒"
 },
 {
  "name": "倒退拖雪橇",
  "area": "全身与有氧",
  "gear": "雪橇",
  "aliases": "backward sled drag 倒拉雪橇",
  "cue": "面向雪橇握住拉带，确认身后通道空旷，再用均匀小步后退。",
  "unit": "秒"
 },
 {
  "name": "药球砸地",
  "area": "全身与有氧",
  "gear": "药球",
  "aliases": "medicine ball slam 砸球",
  "cue": "选用能砸地的低回弹球，双手举起后砸向身前，待球停稳再捡起。",
  "unit": "次"
 },
 {
  "name": "侧向滑步",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "lateral shuffle 横向滑步",
  "cue": "屈髋微屈膝，脚尖朝前，两脚依次向侧方移动，换向前减速。",
  "unit": "秒"
 },
 {
  "name": "门框胸肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "doorway chest stretch 门框开胸",
  "cue": "前臂轻靠固定门框，小步向前，停在胸前有轻微牵伸感的位置。",
  "unit": "秒"
 },
 {
  "name": "仰卧腿后侧拉伸",
  "area": "活动度",
  "gear": "弹力带",
  "aliases": "supine hamstring stretch 腘绳肌拉伸",
  "cue": "仰卧将带子套住一只脚，缓慢抬腿至腿后有牵伸感，左右分别记录。",
  "unit": "秒"
 },
 {
  "name": "婴儿式侧伸展",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "child pose side reach 跪姿侧伸展",
  "cue": "跪坐后双手向前伸，再挪向一侧，保持平稳呼吸后换边。",
  "unit": "秒"
 },
 {
  "name": "上斜史密斯卧推",
  "area": "胸部",
  "gear": "史密斯机",
  "aliases": "smith incline bench press 史密斯上斜推胸 上胸 胸上沿 上胸肌 upper chest",
  "cue": "调好凳位和保护挡，落杠时保持前臂接近竖直，再向上推回。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "杠铃地板卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "barbell floor press 地板推举",
  "cue": "仰卧地面，从保护架取杠，上臂轻触地面后平稳推起。",
  "unit": "次"
 },
 {
  "name": "单臂哑铃卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "single arm dumbbell bench press 单手卧推",
  "cue": "双脚踩稳凳侧，单手推起哑铃，让两侧肩背持续贴凳。",
  "unit": "次"
 },
 {
  "name": "胸托T杆划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "chest supported t bar row 胸托T杠划船",
  "cue": "调节胸垫让手臂能伸直，胸口贴垫，屈肘向后拉动把手。",
  "unit": "次"
 },
 {
  "name": "跪姿双绳高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "kneeling dual cable pulldown 龙门架双手下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "双膝跪在两滑轮之间，从高位将双肘带向身体两侧，再缓慢伸臂。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "海豹划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "seal row 俯卧凳杠铃划船",
  "cue": "用稳固的专用高凳，胸腹贴凳，拉杠靠近下胸后缓慢放低。",
  "unit": "次"
 },
 {
  "name": "胸托哑铃后束划船",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "chest supported rear delt row 后束划船 肩后束 后肩 rear delts posterior deltoid",
  "cue": "胸贴斜凳，双肘向两侧打开并向后拉，避免抬胸借力。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "弹力带侧平举",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "band lateral raise 弹力绳侧平举 肩中束 侧肩 lateral delts side delts",
  "cue": "脚踩稳弹力带，肘部微屈，向两侧抬臂到可控制的高度。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "坐姿杠铃推举",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "seated barbell shoulder press 坐姿杠铃肩推 肩前束 前肩 front delts anterior deltoid",
  "cue": "在有保护挡的架中坐稳，推起杠铃时收紧腹部，缓慢回落到起始位。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "背向绳索弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "bayesian curl 贝叶斯弯举 贝式弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "背对低位滑轮站稳，上臂略在身后，屈肘将手柄带向肩前。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "器械臂屈伸",
  "area": "手臂",
  "gear": "固定器械",
  "aliases": "machine triceps extension 器械肱三头伸展 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "调好坐垫让肘部对齐转轴，上臂靠垫，伸肘后控制回程。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "交叉锤式弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "cross body hammer curl 交叉锤举",
  "cue": "手心朝内，向对侧胸前弯举哑铃，固定上臂后缓缓放下。",
  "unit": "次"
 },
 {
  "name": "弹力带下压",
  "area": "手臂",
  "gear": "弹力带",
  "aliases": "band triceps pushdown 弹力带肱三头下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "将带子固定在牢靠的高点，肘贴身向下伸直手臂，再控制回弹。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "摆式深蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "pendulum squat 钟摆深蹲 摆锤深蹲 钟摆蹲 钟摆机 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "背靠垫、双脚踏稳，解锁后屈膝下蹲，沿器械轨迹推回。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "站姿单腿腿弯举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "standing single leg curl 站姿勾腿 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "膝关节对准转轴，保持骨盆贴垫，单腿屈膝带动滚垫。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "腿举机提踵",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "leg press calf raise 倒蹬机提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "设好限位，前脚掌稳踩踏板，膝角保持稳定，用脚踝控制起落。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "双哑铃前蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "double dumbbell front squat 哑铃肩前深蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "将两只哑铃稳放肩前，脚掌踩实，下蹲后保持躯干稳定站起。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "杠铃早安式",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "barbell good morning 早安体前屈",
  "cue": "杠铃稳在上背，膝盖微屈，将臀部后移，再伸髋站起。",
  "unit": "次"
 },
 {
  "name": "站姿绳索髋内收",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "standing cable hip adduction 绳索内收腿 大腿内侧 内收肌 adductors",
  "cue": "侧对低位滑轮扶稳，用靠近滑轮的一侧腿向内收，骨盆保持平稳。",
  "unit": "次",
  "focus": "髋内收肌群"
 },
 {
  "name": "史密斯臀推",
  "area": "臀髋",
  "gear": "史密斯机",
  "aliases": "smith machine hip thrust 史密斯机臀推 伸髋 臀肌 glute max gluteus maximus",
  "cue": "固定靠凳并设置限位，上背靠凳、双脚踩实，伸髋时保持肋骨稳定。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "屈膝哥本哈根侧桥",
  "area": "核心",
  "gear": "徒手",
  "aliases": "short lever copenhagen plank 短杠杆哥本哈根支撑 大腿内侧 内收肌 adductors",
  "cue": "上侧膝与小腿放在稳固凳面，以前臂支撑，提髋让躯干保持一线。",
  "unit": "秒",
  "focus": "髋内收肌群"
 },
 {
  "name": "仰卧交替蹬腿卷腹",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bicycle crunch 空中单车卷腹 腹肌 rectus abdominis abs 侧腹 侧腰 obliques",
  "cue": "抬起肩胛，轮流将一侧肩转向对侧膝，双手轻扶头部，每侧触近计一次。",
  "unit": "次",
  "focus": "腹直肌、腹斜肌"
 },
 {
  "name": "半跪绳索斜上提拉",
  "area": "核心",
  "gear": "绳索",
  "aliases": "half kneeling cable lift 低到高绳索提拉",
  "cue": "侧对低位滑轮半跪，双手从外侧髋部斜向对侧肩前提拉，平稳回放。",
  "unit": "次"
 },
 {
  "name": "双杠支撑举膝",
  "area": "核心",
  "gear": "单双杠",
  "aliases": "parallel bar knee raise 双杠提膝",
  "cue": "撑稳双杠，双肩远离耳朵，收腹抬膝并控制下放，避免摆腿。",
  "unit": "次"
 },
 {
  "name": "跑步机坡走",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "incline treadmill walk 爬坡走 坡度走",
  "cue": "从可持续的速度开始，再逐步调坡，保持自然步幅与摆臂。",
  "unit": "分钟"
 },
 {
  "name": "影子拳击",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "shadow boxing 空击 空拳",
  "cue": "保持稳定拳架，小步移动并交替出拳，出拳后及时收回。",
  "unit": "分钟"
 },
 {
  "name": "药球侧向掷墙",
  "area": "全身与有氧",
  "gear": "药球",
  "aliases": "rotational medicine ball wall throw 药球旋转掷墙",
  "cue": "选择允许投掷的墙面，侧对墙站稳，随转髋将球送出，等球落稳再开始下一次。",
  "unit": "次"
 },
 {
  "name": "半跪髋前移踝背屈",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "half kneeling ankle rocks 半跪踝背屈",
  "cue": "前脚全掌着地，保持脚跟贴地，缓慢将膝盖沿脚尖方向前移后回位。",
  "unit": "次"
 },
 {
  "name": "俯卧胸椎伸展",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "prone sphinx stretch 狮身人面式",
  "cue": "俯卧以前臂支撑，轻抬胸骨，肩膀放松，保持自然呼吸。",
  "unit": "秒"
 },
 {
  "name": "站姿动态摆腿",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "standing leg swings 前后摆腿",
  "cue": "扶住固定支撑，保持骨盆朝前，在可控制的幅度内前后摆动，一来一回计一次。",
  "unit": "次"
 },
 {
  "name": "辅助双杠臂屈伸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "assisted chest dip 辅助双杠撑体 辅助器下压 辅助器下压含胸 双杠辅助机",
  "cue": "双手握稳把手，胸口略向前，缓慢屈肘至可控位置后推回。",
  "unit": "次"
 },
 {
  "name": "上斜器械推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "incline machine chest press 上斜固定推胸 上胸 胸上沿 上胸肌 upper chest",
  "cue": "调整座椅使起始把手对准上胸，两侧同时推送并缓慢回位。",
  "unit": "次",
  "focus": "胸大肌锁骨部"
 },
 {
  "name": "高位绳索夹胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "high to low cable fly 高到低夹胸 龙门架上位夹胸",
  "cue": "从高滑轮握把开始，保持肘部微屈，双手沿弧线向前下方相合。",
  "unit": "次"
 },
 {
  "name": "下斜哑铃卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "decline dumbbell press 下斜哑铃推胸",
  "cue": "先固定双腿，再由胸部两侧推起哑铃，回落时两侧保持同步。",
  "unit": "次"
 },
 {
  "name": "站姿绳索推胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "standing cable chest press 双手龙门架推胸",
  "cue": "前后站立稳住身体，把手由胸两侧同时向前推出，回程保持张力。",
  "unit": "次"
 },
 {
  "name": "弹力带俯卧撑",
  "area": "胸部",
  "gear": "弹力带",
  "aliases": "band resisted push up 弹力带负重俯卧撑",
  "cue": "把弹力带平铺于上背并压稳两端，胸与髋同步起落。",
  "unit": "次"
 },
 {
  "name": "宽距俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "wide grip push up 宽手俯卧撑",
  "cue": "双手略宽于肩，保持躯干成一直线，在肩部可控的幅度内下放。",
  "unit": "次"
 },
 {
  "name": "下斜哑铃飞鸟",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "decline dumbbell fly 下斜飞鸟",
  "cue": "固定双腿并保持肘部微屈，哑铃沿胸侧弧线打开后回到正上方。",
  "unit": "次"
 },
 {
  "name": "单臂器械划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "single arm machine row 单侧器械划船",
  "cue": "胸口贴稳靠垫，单侧手肘向后带动把手，躯干保持朝前。",
  "unit": "次"
 },
 {
  "name": "胸托高位划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "chest supported high row 高拉划船 高位划船机",
  "cue": "调好胸垫高度，从前上方将把手拉向肋侧，回程控制肩臂向前。",
  "unit": "次"
 },
 {
  "name": "对握高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "neutral grip lat pulldown 中立握下拉 平行握下拉 对握下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "大腿固定在压垫下，手心相对握把，肘部向下带动把手靠近上胸。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "对握引体向上",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "neutral grip pull up 中立握引体 平行握引体 背阔 背宽 lats latissimus dorsi",
  "cue": "手心相对握稳，肘部靠近躯干向下拉，全程避免摆腿借力。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "反握杠铃划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "underhand barbell row 反手俯身划船",
  "cue": "反手握杠，髋向后折叠，拉向下腹并保持躯干角度稳定。",
  "unit": "次"
 },
 {
  "name": "单杠悬垂",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "dead hang bar hang 悬垂保持 吊单杠 悬挂静止 握力悬垂",
  "cue": "双手握稳单杠，双脚离地后保持身体安静，结束时踩回稳定踏台。",
  "unit": "秒"
 },
 {
  "name": "弹力带高位下拉",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "resistance band lat pulldown 弹力带下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "先确认高位固定点牢靠，下拉时肘部向身侧下方移动，回程稳住。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "弹力带直臂下拉",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "band straight arm pulldown 弹力带下压背阔 背阔 背宽 lats latissimus dorsi",
  "cue": "肘部微屈并固定，两手从肩高向大腿方向移动，别用躯干下压。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "地雷管单臂划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "meadows row landmine single arm row 梅多斯划船",
  "cue": "杠铃一端固定，侧向站稳，从杠端握住并将手肘向后拉。",
  "unit": "次"
 },
 {
  "name": "对握坐姿绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "neutral grip seated cable row V把划船 三角把划船 V柄划船 V字把划船",
  "cue": "双脚踩稳脚踏，把 V 形把手拉向腹部，回程保持坐姿稳定。",
  "unit": "次"
 },
 {
  "name": "史密斯肩推",
  "area": "肩部",
  "gear": "史密斯机",
  "aliases": "smith machine shoulder press 史密斯坐姿推举 肩前束 前肩 front delts anterior deltoid",
  "cue": "坐姿调好杠铃路径和限位，沿轨道推起后缓慢回到肩前。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "站姿哑铃推举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "standing dumbbell shoulder press 站姿哑铃肩推 肩前束 前肩 front delts anterior deltoid",
  "cue": "双脚站稳，肋骨与骨盆上下对齐，从肩旁推向头顶。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "单臂器械肩推",
  "area": "肩部",
  "gear": "固定器械",
  "aliases": "single arm machine shoulder press 单侧器械推肩 肩前束 前肩 front delts anterior deltoid",
  "cue": "坐稳后单手推把，躯干保持正中，另一侧完成相同动作。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "绳索前平举",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable front raise 龙门架前举 肩前束 前肩 front delts anterior deltoid",
  "cue": "从低滑轮起步，肘部微屈，将握把抬到肩高附近后控制回位。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "绳索反向飞鸟",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable reverse fly 龙门架后束飞鸟 交叉反向飞鸟 肩后束 后肩 rear delts posterior deltoid",
  "cue": "交叉握住两侧把手，肘部微屈，手臂向两侧展开后缓慢合回。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "绳索耸肩",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable shrug 龙门架耸肩 斜方肌上束 upper traps upper trapezius",
  "cue": "双手握住低位把手，手臂自然下垂，肩膀向上抬后垂直下放。",
  "unit": "次",
  "focus": "上斜方肌"
 },
 {
  "name": "弹力带面拉",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "band face pull 弹力带拉脸 肩后束 后肩 rear delts posterior deltoid",
  "cue": "确认固定点牢靠，将弹力带拉向眉眼两侧并保持颈部放松。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "侧卧哑铃侧平举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "side lying dumbbell lateral raise 侧卧侧平举 肩中束 侧肩 lateral delts side delts",
  "cue": "侧卧稳住躯干，上侧手臂从体侧向外抬起，避免身体向后翻。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "器械弯举",
  "area": "手臂",
  "gear": "固定器械",
  "aliases": "machine biceps curl 二头肌弯举机 器械牧师凳弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "将上臂贴稳支撑垫，用屈肘带动把手，缓慢伸肘回位。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "双哑铃同步弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "simultaneous dumbbell curl 双手哑铃弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "两侧肘贴近身体，双手同时向上弯举，保持手腕稳定。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "单臂绳索弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "single arm cable curl 单手龙门架弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "单手握住低位把手，保持上臂位置，屈肘拉近后慢慢回位。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "绳索锤式弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "rope hammer curl 龙门架绳锤弯举",
  "cue": "双手对握绳端，肘靠近肋侧，避免甩动肩膀将绳拉起。",
  "unit": "次"
 },
 {
  "name": "反握绳索下压",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "reverse grip triceps pushdown 反手三头下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "手心朝上握住直杆，上臂靠体侧，仅伸肘下压后回位。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "窄距俯卧撑",
  "area": "手臂",
  "gear": "徒手",
  "aliases": "close grip push up 窄握俯卧撑 窄手俯卧撑 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "双手约肩宽或略窄，屈肘时上臂靠近躯干，保持身体直线。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "单臂哑铃过顶臂屈伸",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "one arm overhead dumbbell triceps extension 单手头后臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "单手将哑铃置于上方，上臂尽量稳定，缓慢屈伸肘部。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "弹力带过顶臂屈伸",
  "area": "手臂",
  "gear": "弹力带",
  "aliases": "band overhead triceps extension 弹力带头后臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "确认弹力带低位固定牢靠，上臂朝前上方，伸肘时保持躯干稳定。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "水平腿举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "horizontal leg press 坐姿水平蹬腿 水平蹬腿机 坐姿腿举 坐姿腿推 水平蹬腿机 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "调整靠背并踩稳踏板，蹬出后控制回程，保持骨盆贴住座椅。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "单腿坐姿腿屈伸",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg leg extension 单侧腿屈伸 单腿伸膝 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "单侧小腿贴稳滚垫，缓慢伸膝并放回，避免借力抬髋。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "单腿坐姿腿弯举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg seated leg curl 单侧坐姿腿弯举 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "将大腿压稳后，以单侧腿屈膝拉动滚垫，回程保持张力。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "单腿俯卧腿弯举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg lying leg curl 单侧俯卧腿弯举 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "髋部贴住长凳，用单腿把滚垫拉近，避免一侧骨盆抬起。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "史密斯保加利亚分腿蹲",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith machine bulgarian split squat 史密斯后脚抬高分腿蹲",
  "cue": "调好杠铃限位和后脚支撑，保持前脚全掌着地并控制下蹲。",
  "unit": "次"
 },
 {
  "name": "史密斯提踵",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith machine calf raise 史密斯站姿提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "确认限位和脚下支撑稳固，缓慢抬高脚跟，停稳后下放。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "泽奇深蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "zercher squat 泽彻深蹲 肘抱式深蹲",
  "cue": "杠铃放在肘窝，双手在身前相握，蹲起时维持躯干稳定。",
  "unit": "次"
 },
 {
  "name": "暂停杠铃背蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "pause back squat 底部暂停深蹲",
  "cue": "下蹲到自己能稳定控制的深度，停稳一拍，再保持脚掌受力站起。",
  "unit": "次"
 },
 {
  "name": "箱上单腿坐站",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "single leg box squat single leg sit to stand 单腿坐站 单腿箱式蹲",
  "cue": "单脚踩稳，控制身体慢慢坐到稳固箱面，再由支撑腿发力起身。",
  "unit": "次"
 },
 {
  "name": "北欧腿弯举",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "nordic hamstring curl nordic curl 膝跪式腿弯举 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "用可靠支撑固定脚踝，让躯干与大腿保持一线，缓慢向前并用手接住。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "哑铃反向箭步蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell reverse lunge 哑铃后撤弓步",
  "cue": "哑铃垂于两侧，向后撤步，前脚全掌发力回到起始位。",
  "unit": "次"
 },
 {
  "name": "壶铃杯式深蹲",
  "area": "腿部",
  "gear": "壶铃",
  "aliases": "kettlebell goblet squat 壶铃高脚杯深蹲",
  "cue": "双手将壶铃抱在胸前，保持脚掌稳定，下蹲后平稳站起。",
  "unit": "次"
 },
 {
  "name": "反向挺身",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "reverse hyperextension 反向背伸 反向罗马椅挺身",
  "cue": "髋部贴稳器械支撑面，由髋部带动双腿向后抬，回程停稳再重复。",
  "unit": "次"
 },
 {
  "name": "站姿绳索髋外展",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "standing cable hip abduction 绳索侧抬腿 绳索髋外展 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "侧对低滑轮，扶稳支架，远侧腿向外抬起，保持骨盆水平。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "四点跪姿髋外展",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "quadruped hip abduction fire hydrant 消防栓式 跪姿侧抬腿 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "手膝撑稳，屈膝向侧面抬腿，保持骨盆朝向地面。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "弹力带臀桥",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "banded glute bridge 弹力圈臀桥 伸髋 臀肌 glute max gluteus maximus",
  "cue": "弹力带套在膝上，双脚踩地，伸髋抬起并保持膝盖方向稳定。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "单腿臀推",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "single leg hip thrust 单腿凳上臀推 伸髋 臀肌 glute max gluteus maximus",
  "cue": "肩背靠在固定凳面，单脚踩地，保持两侧骨盆同高抬起。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "单臂壶铃摆动",
  "area": "臀髋",
  "gear": "壶铃",
  "aliases": "single arm kettlebell swing 单手壶铃摆动",
  "cue": "单手握铃，依靠快速伸髋带动壶铃前摆，躯干保持朝前。",
  "unit": "次"
 },
 {
  "name": "垫高硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "block deadlift block pull 垫块硬拉",
  "cue": "杠铃置于两侧同高稳固的垫块，握杠后伸髋站直，再控制回到垫块。",
  "unit": "次"
 },
 {
  "name": "站高位硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "deficit deadlift 站台硬拉 赤字硬拉",
  "cue": "站在低而稳固的平台上，在能稳住背部的范围内从地面拉起。",
  "unit": "次"
 },
 {
  "name": "停顿硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "paused deadlift 暂停硬拉",
  "cue": "离地后在预定位置停一拍，保持杠铃靠近身体，再继续站起。",
  "unit": "次"
 },
 {
  "name": "弹力带斜向走",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "banded monster walk 怪兽走 弹力带斜向步行 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "微屈髋膝并保持弹力带张力，向斜前方交替迈步，避免拖动后脚。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "长杠杆平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "long lever plank 长杠杆前撑",
  "cue": "前臂支撑，肘略在肩前，收紧腹部并保持腰背稳定。",
  "unit": "秒"
 },
 {
  "name": "屈膝侧平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bent knee side plank 跪姿侧桥 简化侧板 侧腹 侧腰 obliques",
  "cue": "同侧前臂与屈膝下腿支撑地面，抬高骨盆并保持肩髋成线。",
  "unit": "秒",
  "focus": "腹斜肌"
 },
 {
  "name": "帕洛夫静止抗旋",
  "area": "核心",
  "gear": "绳索",
  "aliases": "pallof hold cable anti rotation hold 帕洛夫静止保持 侧腹 侧腰 obliques",
  "cue": "侧对滑轮，双手推至胸前保持静止，防止骨盆和胸口转向滑轮。",
  "unit": "秒",
  "focus": "腹斜肌"
 },
 {
  "name": "弹力带帕洛夫推",
  "area": "核心",
  "gear": "弹力带",
  "aliases": "band pallof press 弹力带抗旋推 侧腹 侧腰 obliques",
  "cue": "将弹力带固定在胸高，侧身站稳，水平推出后不转动躯干。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "器械卷腹",
  "area": "核心",
  "gear": "固定器械",
  "aliases": "machine crunch 腹肌卷腹机 腹肌 rectus abdominis abs",
  "cue": "调整座椅后用腹部缩短胸口到骨盆的距离，缓慢恢复坐姿。",
  "unit": "次",
  "focus": "腹直肌"
 },
 {
  "name": "V字两头起",
  "area": "核心",
  "gear": "徒手",
  "aliases": "v up jackknife sit up V字卷腹 腹肌 rectus abdominis abs",
  "cue": "仰卧起始，双臂和双腿一起向身体中间靠拢，再控制回落。",
  "unit": "次",
  "focus": "腹直肌"
 },
 {
  "name": "侧平板穿针",
  "area": "核心",
  "gear": "徒手",
  "aliases": "side plank reach through 侧桥转体 侧腹 侧腰 obliques",
  "cue": "以前臂支撑稳定髋部，上侧手从躯干下方穿过，再慢慢打开。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "单侧架式负重行走",
  "area": "核心",
  "gear": "壶铃",
  "aliases": "single arm rack carry 单壶铃前架行走",
  "cue": "壶铃稳定在一侧肩前，保持躯干直立，以均匀步幅行走。",
  "unit": "秒"
 },
 {
  "name": "卧式健身车",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "recumbent bike 卧式单车 靠背自行车",
  "cue": "坐稳靠背并调节座椅，踏至最远位置时保留少量屈膝。",
  "unit": "分钟"
 },
 {
  "name": "滑步机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "arc trainer 弧线训练机 弧步机",
  "cue": "双足踩稳踏板，从较低阻力开始，保持踩踏节奏平稳。",
  "unit": "分钟"
 },
 {
  "name": "跑步机间歇跑",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "treadmill intervals 跑步机变速跑",
  "cue": "按计划交替快段与恢复段，在稳定步态时调速。",
  "unit": "分钟"
 },
 {
  "name": "跳绳双摇",
  "area": "全身与有氧",
  "gear": "跳绳",
  "aliases": "double unders 双摇跳绳 跳绳双飞",
  "cue": "用手腕转绳，一次起跳让绳过脚两次，轻着地后再重复。",
  "unit": "次"
 },
 {
  "name": "无跳跃波比",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "step back burpee low impact burpee 后撤版波比",
  "cue": "双手撑地后依次后撤双脚到支撑位，再逐脚收回站直。",
  "unit": "次"
 },
 {
  "name": "战绳双臂同时摆动",
  "area": "全身与有氧",
  "gear": "战绳",
  "aliases": "battle rope double waves 双臂战绳 同步战绳",
  "cue": "半蹲站稳，双臂同步起落让波形传向固定端，保持肩颈放松。",
  "unit": "秒"
 },
 {
  "name": "壶铃高翻",
  "area": "全身与有氧",
  "gear": "壶铃",
  "aliases": "kettlebell clean 壶铃翻举",
  "cue": "伸髋带起壶铃，让壶铃沿近身路径转到肩前，避免砸到前臂。",
  "unit": "次"
 },
 {
  "name": "双哑铃深蹲推举",
  "area": "全身与有氧",
  "gear": "哑铃",
  "aliases": "dumbbell thruster 哑铃蹲推 哑铃深蹲上举",
  "cue": "在肩前持铃，蹲起时连续推举过头，再将哑铃放回肩前。",
  "unit": "次"
 },
 {
  "name": "站姿比目鱼肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "bent knee calf stretch 屈膝小腿靠墙拉伸",
  "cue": "面对墙保持后脚跟着地，轻屈后膝至小腿下段有拉伸感。",
  "unit": "秒"
 },
 {
  "name": "墙面背阔肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wall lat stretch 扶墙背阔拉伸",
  "cue": "双手扶墙，向后坐髋并放松肩部，保持顺畅呼吸。",
  "unit": "秒"
 },
 {
  "name": "手臂横过胸拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "cross body shoulder stretch 肩后侧拉伸",
  "cue": "将手臂横过胸前，用另一侧前臂在上臂外侧轻轻辅助。",
  "unit": "秒"
 },
 {
  "name": "手腕伸肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wrist extensor stretch 前臂伸肌拉伸",
  "cue": "伸出手臂，掌心朝下，用另一手轻轻将手指向下引导。",
  "unit": "秒"
 },
 {
  "name": "手腕屈肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wrist flexor stretch 前臂屈肌拉伸",
  "cue": "伸臂使掌心朝前，用另一侧手轻轻将手指拉向自己。",
  "unit": "秒"
 },
 {
  "name": "泡沫轴胸椎伸展",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roller thoracic extension 泡沫轴上背伸展",
  "cue": "将泡沫轴横置于上背，双手托头，在舒适的幅度内向后伸展。",
  "unit": "次"
 },
 {
  "name": "泡沫轴滚压股四头肌",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll quads 泡沫轴大腿前侧放松",
  "cue": "前臂支撑，泡沫轴从大腿前侧缓慢滚动，避开膝关节。",
  "unit": "秒"
 },
 {
  "name": "泡沫轴滚压小腿",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll calf 泡沫轴小腿放松",
  "cue": "坐姿将泡沫轴垫于小腿，以手辅助移动，在肌肉段缓慢滚动。",
  "unit": "秒"
 },
 {
  "name": "对握哑铃卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "neutral grip dumbbell press 中立握哑铃卧推",
  "cue": "掌心相对，肘部自然靠近躯干，下放到肩部舒适的位置。",
  "unit": "次"
 },
 {
  "name": "双哑铃对握地板卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "neutral grip dumbbell floor press 对握地板推",
  "cue": "上臂轻触地面后再推起，保持两侧同时移动。",
  "unit": "次"
 },
 {
  "name": "暂停杠铃卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "paused bench press 停顿卧推",
  "cue": "杠铃轻触胸前后短暂停留，保持全身张力再推起。",
  "unit": "次"
 },
 {
  "name": "限位杠铃卧推",
  "area": "胸部",
  "gear": "杠铃",
  "aliases": "pin press 安全杆卧推",
  "cue": "将保护杆调到适合高度，杠铃轻触保护杆后平稳推起。",
  "unit": "次"
 },
 {
  "name": "分动器械推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "iso lateral chest press 分动推胸机 单边推胸机 悍马推胸 左右独立推胸",
  "cue": "调座椅让把手对齐胸部，保持背部贴垫，两侧平稳推回。",
  "unit": "次"
 },
 {
  "name": "下斜器械推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "decline machine chest press 下斜推胸机",
  "cue": "坐稳贴背，手柄沿器械轨迹向前下方推，回程控制速度。",
  "unit": "次"
 },
 {
  "name": "仰卧绳索飞鸟",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "lying cable fly 仰卧龙门架飞鸟",
  "cue": "平躺在两滑轮之间，保持手肘微屈，双手沿弧线向胸前靠拢。",
  "unit": "次"
 },
 {
  "name": "节奏俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "tempo push-up 慢速俯卧撑",
  "cue": "身体保持直线，用较慢速度下放，胸部接近地面后推回。",
  "unit": "次"
 },
 {
  "name": "宽握杠铃划船",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "wide grip barbell row 宽握俯身划船",
  "cue": "髋部向后、躯干保持稳定，拉向上腹，慢慢降低杠铃。",
  "unit": "次"
 },
 {
  "name": "胸托对握哑铃划船",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "chest supported neutral grip row 对握胸托划船",
  "cue": "胸口靠凳，掌心相对，让肘部沿身体两侧向后拉。",
  "unit": "次"
 },
 {
  "name": "宽握坐姿绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "wide grip seated cable row 宽把坐姿划船",
  "cue": "双脚踩稳，肘部向两侧后拉，避免躯干来回摆动。",
  "unit": "次"
 },
 {
  "name": "分动高位下拉",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "iso lateral lat pulldown 分动下拉机 背阔 背宽 lats latissimus dorsi",
  "cue": "固定大腿，让两个把手沿各自轨迹下拉，回程保持肩部可控。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "分动低位划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "iso lateral low row 分动低位划船机",
  "cue": "坐稳并贴胸垫，将手柄拉向腰侧，逐步控制回程。",
  "unit": "次"
 },
 {
  "name": "站姿高位绳索划船",
  "area": "背部",
  "gear": "绳索",
  "aliases": "standing high cable row 高位龙门架划船",
  "cue": "两脚站稳，让手肘向后下方移，手柄落在胸口附近。",
  "unit": "次"
 },
 {
  "name": "离心引体向上",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "eccentric pull-up negative pull-up 慢放引体",
  "cue": "用踏台到顶端，平稳离台后缓慢下降，回到踏台再开始下一次。",
  "unit": "次"
 },
 {
  "name": "顶端引体悬停",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "flexed arm hang 顶端屈臂悬垂",
  "cue": "借踏台到顶端，下巴自然高于杠，保持颈部放松并用踏台结束。",
  "unit": "秒"
 },
 {
  "name": "借力推举",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "push press 借力肩推",
  "cue": "膝髋短幅度下沉，用双腿伸展带动杠铃上推，回落时稳住躯干。",
  "unit": "次"
 },
 {
  "name": "半跪单臂哑铃推举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "half kneeling dumbbell press 半跪哑铃肩推",
  "cue": "单膝跪稳，保持躯干直立，让哑铃从肩上方垂直推起。",
  "unit": "次"
 },
 {
  "name": "胸托哑铃反向飞鸟",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "chest supported rear delt fly 胸托后束飞鸟 肩后束 后肩 rear delts posterior deltoid",
  "cue": "胸贴凳，手肘微弯向两侧抬，顶端避免耸肩。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "背后绳索侧平举",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "behind body cable lateral raise 身后龙门架侧平举 肩中束 侧肩 lateral delts side delts",
  "cue": "滑轮调低，手柄从身体后方起始，手臂向侧上方抬到可控范围。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "单臂绳索肩推",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "single arm cable shoulder press 龙门架单手推肩",
  "cue": "滑轮放低，前臂立起沿头侧向上推，避免身体向侧面倾斜。",
  "unit": "次"
 },
 {
  "name": "弹力带肩内旋",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "band shoulder internal rotation 弹力带内旋",
  "cue": "肘部贴身弯曲，前臂向腹部转动，回放时保持上臂稳定。",
  "unit": "次"
 },
 {
  "name": "俯卧W提拉",
  "area": "肩部",
  "gear": "徒手",
  "aliases": "prone w raise 俯卧W举",
  "cue": "俯卧屈肘成 W 形，轻抬手和肘，颈部保持自然。",
  "unit": "次"
 },
 {
  "name": "哑铃满罐侧举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "dumbbell scaption 肩胛平面抬举",
  "cue": "拇指朝上，手臂沿略向前的斜线抬起，肩部保持放松。",
  "unit": "次"
 },
 {
  "name": "高位绳索弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "high cable curl 龙门架展臂弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "双臂抬向两侧，保持肘的位置，将手柄向头侧拉近。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "哑铃锤式牧师凳弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "preacher hammer curl 托臂锤式弯举",
  "cue": "上臂贴垫，保持中立握和稳定手腕，控制下放。",
  "unit": "次"
 },
 {
  "name": "拖拽弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "barbell drag curl 杠铃拖拽弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "屈肘时让肘部略往后移动，杠铃贴近身体向上走。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "曲杆仰卧臂屈伸",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "ez bar skull crusher EZ杠仰卧臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "上臂保持稳定，让曲杆沿可控轨迹降到额头上方，再伸肘。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "泰特臂屈伸",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "tate press 哑铃泰特推 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "仰卧让肘朝外，哑铃向胸口靠近，再平稳伸肘。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "交叉绳索臂屈伸",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "crossbody cable triceps extension 交叉下压 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "将手柄从对侧拉到身体旁，上臂定住后主动伸肘。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "弹力带锤式弯举",
  "area": "手臂",
  "gear": "弹力带",
  "aliases": "band hammer curl 弹力带中立握弯举",
  "cue": "踩稳弹力带，掌心相对，贴身屈肘，缓慢伸回。",
  "unit": "次"
 },
 {
  "name": "哑铃端头静止捏握",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "dumbbell pinch hold 哑铃指尖捏握",
  "cue": "选轻重量，在垫子上方用指尖捏住哑铃的平整端头，按侧计时。",
  "unit": "秒"
 },
 {
  "name": "V蹲机深蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "v squat machine V字深蹲机 V蹲机",
  "cue": "调好限位，脚掌踩稳，让肩垫和脚踏保持稳定接触。",
  "unit": "次"
 },
 {
  "name": "史密斯反向箭步蹲",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith reverse lunge 史密斯后撤弓步",
  "cue": "调整站位后单腿向后跨，前脚踩稳，再由前腿推回起点。",
  "unit": "次"
 },
 {
  "name": "杠铃分腿蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "barbell split squat 杠铃原地分腿蹲",
  "cue": "前后站位固定，躯干稳定下沉，前脚踩稳站起。",
  "unit": "次"
 },
 {
  "name": "哑铃保加利亚分腿蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell bulgarian split squat 哑铃后脚抬高分腿蹲",
  "cue": "后脚轻放在凳上，前脚踩稳，由前腿推动起身。",
  "unit": "次"
 },
 {
  "name": "哑铃登阶",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell step up 哑铃踏箱",
  "cue": "整只前脚踩稳台阶，由前腿带动身体上台，控制下台。",
  "unit": "次"
 },
 {
  "name": "哑铃侧弓步",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell lateral lunge 哑铃侧跨蹲",
  "cue": "向一侧跨出并向后坐髋，承重脚踩实后推回。",
  "unit": "次"
 },
 {
  "name": "站姿绳索腿弯举",
  "area": "腿部",
  "gear": "绳索",
  "aliases": "standing cable leg curl 龙门架腿弯举 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "将脚踝带接低位滑轮，扶稳并固定大腿，抬起脚跟后慢慢放回。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "反向北欧挺身",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "reverse nordic 反向北欧弯举 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "跪垫上保持大腿和躯干成一直线，小幅后倾后回正。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "手枪式深蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "pistol squat 单腿手枪蹲",
  "cue": "先扶稳支撑物，一腿前伸，承重脚踩实后在可控幅度内下蹲。",
  "unit": "次"
 },
 {
  "name": "驴式提踵",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "donkey calf raise 驴式小腿提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "设置肩垫或腰垫并踩稳脚踏，用前脚掌缓慢抬高再降低脚跟。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "站姿哑铃提踵",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell standing calf raise 哑铃站姿提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "手持哑铃、脚掌踩稳；脚跟抬起后停一下再下放。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "弹力带终末伸膝",
  "area": "腿部",
  "gear": "弹力带",
  "aliases": "band terminal knee extension TKE 弹力带站姿伸膝 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "固定弹力带在膝后，脚掌踩实，缓慢从微屈回到自然伸直。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "哑铃臀推",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "dumbbell hip thrust 哑铃负重臀推 伸髋 臀肌 glute max gluteus maximus",
  "cue": "上背靠稳台凳，把哑铃扶稳在髋部，抬髋后缓慢回落。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "哑铃臀桥",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "dumbbell glute bridge 哑铃负重臀桥 伸髋 臀肌 glute max gluteus maximus",
  "cue": "仰卧将哑铃扶稳在髋部，双脚踩地抬髋，避免用腰部代偿。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "史密斯罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "史密斯机",
  "aliases": "smith romanian deadlift 史密斯RDL 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "双膝微屈并向后送髋，下降到大腿后侧张力可控的位置。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "直腿硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "stiff leg deadlift 直腿杠铃硬拉 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings",
  "cue": "双膝保持轻微软屈，杠铃贴近身体，通过髋部折叠和伸展起落。",
  "unit": "次",
  "focus": "腘绳肌"
 },
 {
  "name": "架上硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "rack pull 半程架上拉",
  "cue": "将杠铃放在对称的安全杆上，站稳后伸髋把杠拉离支架，再平稳放回。",
  "unit": "次"
 },
 {
  "name": "弹力带早安式",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "band good morning 弹力带髋铰链",
  "cue": "踩稳弹力带，将其绕在上背而非颈部，向后送髋并起身。",
  "unit": "次"
 },
 {
  "name": "站姿弹力带后踢腿",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "band glute kickback 弹力带臀后踢 伸髋 臀肌 glute max gluteus maximus",
  "cue": "扶住稳固支撑，保持骨盆朝前，从髋部把腿向后伸。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "长杠杆臀桥",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "long lever glute bridge 远脚位臀桥",
  "cue": "脚跟稍远离臀部，收紧腹部，抬髋到身体可控的位置。",
  "unit": "次"
 },
 {
  "name": "单腿罗马椅背伸",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "single leg back extension 单腿山羊挺身",
  "cue": "调好髋垫，单腿踩稳并保持骨盆正对垫面，小幅屈伸髋部。",
  "unit": "次"
 },
 {
  "name": "RKC平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "RKC plank 硬式平板支撑",
  "cue": "前臂和脚尖撑地，将肘和脚尖轻轻向中间发力，保持呼吸。",
  "unit": "秒"
 },
 {
  "name": "长杠杆哥本哈根侧桥",
  "area": "核心",
  "gear": "徒手",
  "aliases": "long lever copenhagen plank 直腿哥本哈根支撑 大腿内侧 内收肌 adductors",
  "cue": "上方脚踝放在稳固台凳上，肩在肘上方；抬起髋后保持稳定。",
  "unit": "秒",
  "focus": "髋内收肌群"
 },
 {
  "name": "仰卧交替点地",
  "area": "核心",
  "gear": "徒手",
  "aliases": "supine toe taps 仰卧脚尖点地",
  "cue": "抬腿让膝髋各自弯曲，交替将脚尖轻点地面，保持腰背稳定。",
  "unit": "次"
 },
 {
  "name": "仰卧剪刀腿",
  "area": "核心",
  "gear": "徒手",
  "aliases": "flutter kicks 剪刀踢腿",
  "cue": "腰背保持稳定，两腿在可控高度小幅交替起落。",
  "unit": "秒"
 },
 {
  "name": "死虫式静止",
  "area": "核心",
  "gear": "徒手",
  "aliases": "dead bug hold 仰卧死虫静止",
  "cue": "保持腰背稳定，一侧对角手脚伸远并停留，按侧计时。",
  "unit": "秒"
 },
 {
  "name": "绳索抗旋侧步",
  "area": "核心",
  "gear": "绳索",
  "aliases": "cable pallof walkout 绳索抗旋外走 侧腹 侧腰 obliques",
  "cue": "双手把手柄推到胸前，向侧方迈步拉开，再保持躯干朝前回到起点。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "哑铃单侧静止持握",
  "area": "核心",
  "gear": "哑铃",
  "aliases": "dumbbell suitcase hold 手提箱静止",
  "cue": "一手持哑铃站稳，两肩同高、躯干不侧倾，按侧计时。",
  "unit": "秒"
 },
 {
  "name": "滑盘跪姿前滑",
  "area": "核心",
  "gear": "滑盘",
  "aliases": "slider kneeling rollout 滑盘跪姿伸展",
  "cue": "双手放在滑盘上，保持骨盆稳定，向前滑至可控位置再收回。",
  "unit": "次"
 },
 {
  "name": "户外骑行",
  "area": "全身与有氧",
  "gear": "自行车",
  "aliases": "outdoor cycling 公路骑行 自行车户外",
  "cue": "在允许骑行的路线保持顺畅踩踏，单独记录移动时间。",
  "unit": "分钟"
 },
 {
  "name": "爬楼梯",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "stair walking 楼梯步行 实体楼梯",
  "cue": "脚掌踩实阶面，以能保持稳定的速度上楼，必要时扶栏。",
  "unit": "分钟"
 },
 {
  "name": "箱跳",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "box jump 跳箱",
  "cue": "用低且稳固的跳箱，双脚起跳并轻落于箱面，逐步走下。",
  "unit": "次"
 },
 {
  "name": "原地滑冰步",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "skater steps 交替滑冰步",
  "cue": "向一侧跨步，另一脚轻点支撑脚后侧，保持落脚稳定。",
  "unit": "次"
 },
 {
  "name": "侧向滑冰跳",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "skater hops 滑冰跳",
  "cue": "向侧方单脚起跳并用对侧脚轻落，稳定后再向反方向跳。",
  "unit": "次"
 },
 {
  "name": "壶铃土耳其起立",
  "area": "全身与有氧",
  "gear": "壶铃",
  "aliases": "turkish get up TGU 土耳其起身",
  "cue": "先用轻负重，依次完成肘撑、手撑与跪立，保持负重臂稳定。",
  "unit": "次"
 },
 {
  "name": "双壶铃高翻",
  "area": "全身与有氧",
  "gear": "壶铃",
  "aliases": "double kettlebell clean 双壶铃提铃",
  "cue": "用髋部发力带动双壶铃上行，让壶铃贴近身体并轻落在前臂。",
  "unit": "次"
 },
 {
  "name": "药球胸前推墙",
  "area": "全身与有氧",
  "gear": "药球",
  "aliases": "medicine ball chest pass 药球胸前抛墙",
  "cue": "对准适合投掷的墙面，两手从胸前推球，接回时屈肘缓冲。",
  "unit": "次"
 },
 {
  "name": "绳拉雪橇",
  "area": "全身与有氧",
  "gear": "雪橇",
  "aliases": "sled rope pull 拉绳拖雪橇",
  "cue": "站稳或坐稳后交替收绳，操作区域留足空间，避免绳子绕手。",
  "unit": "秒"
 },
 {
  "name": "战绳交替砸地",
  "area": "全身与有氧",
  "gear": "战绳",
  "aliases": "alternating battle rope slams 战绳交替重砸",
  "cue": "双脚站稳、膝微屈，双臂交替举绳下砸，保持均匀节奏。",
  "unit": "秒"
 },
 {
  "name": "弓步转体伸展",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "worlds greatest stretch 世界最佳拉伸 最伟大拉伸",
  "cue": "向前迈出弓步，对侧手撑地，胸口缓慢转向前腿一侧。",
  "unit": "次"
 },
 {
  "name": "深蹲底部停留",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "deep squat hold 深蹲底部拉伸",
  "cue": "在脚跟可踩稳的深度停留，必要时用稳固支撑物辅助。",
  "unit": "秒"
 },
 {
  "name": "站姿髋画圈",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "standing hip circles 髋关节绕环",
  "cue": "扶稳后抬起一侧膝盖，小幅画圈，保持骨盆整体稳定。",
  "unit": "次"
 },
 {
  "name": "跪姿足趾伸展",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "kneeling toe stretch 脚趾跪坐拉伸",
  "cue": "足趾轻抵地面，缓慢后坐到可接受的幅度，手撑地分担体重。",
  "unit": "秒"
 },
 {
  "name": "背贴墙天使",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wall angel 墙壁天使 靠墙天使",
  "cue": "背对墙站稳，手臂向上划弧到自然幅度，再缓慢放下。",
  "unit": "次"
 },
 {
  "name": "跨步跟腱动态热身",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "dynamic calf stretch 交替后跟下压",
  "cue": "手扶墙、双腿前后站，让后脚跟缓慢下压并返回。",
  "unit": "次"
 },
 {
  "name": "鸽子式髋部拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "pigeon stretch 鸽子式臀肌拉伸",
  "cue": "前腿屈膝放到身体前侧，用垫子承托髋部，保持自然呼吸。",
  "unit": "秒"
 },
 {
  "name": "泡沫轴滚压臀部",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll glutes 泡沫轴臀部放松",
  "cue": "坐靠泡沫轴，双手支撑，在臀部肌肉区域小幅缓慢滚动。",
  "unit": "秒"
 },
 {
  "name": "泡沫轴滚压背阔肌",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll lats 泡沫轴背阔放松",
  "cue": "侧卧将泡沫轴放在上背外侧，手肘作支撑，小幅前后滚动。",
  "unit": "秒"
 },
 {
  "name": "下斜史密斯卧推",
  "area": "胸部",
  "gear": "史密斯机",
  "aliases": "decline smith machine bench press 下斜史密斯推胸",
  "cue": "用凳垫固定双腿，先设限位，再沿导轨慢放。",
  "unit": "次"
 },
 {
  "name": "窄握史密斯卧推",
  "area": "胸部",
  "gear": "史密斯机",
  "aliases": "close grip smith bench press 史密斯窄距推胸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "握距接近肩宽，手腕对准前臂，下放到可控位置。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "单臂器械推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "single arm machine chest press 单侧坐姿推胸",
  "cue": "背靠坐垫，单手向前推，控制身体转动。",
  "unit": "次"
 },
 {
  "name": "背靠式站姿推胸",
  "area": "胸部",
  "gear": "固定器械",
  "aliases": "standing machine chest press 站姿推胸机",
  "cue": "调好握把高度，背贴垫面，平稳推出并收回。",
  "unit": "次"
 },
 {
  "name": "坐姿绳索推胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "seated cable chest press 坐姿拉力器推胸",
  "cue": "用稳固靠背承托背部，左右握把一同推到胸前。",
  "unit": "次"
 },
 {
  "name": "单臂绳索夹胸",
  "area": "胸部",
  "gear": "绳索",
  "aliases": "single arm cable fly 单侧龙门架夹胸",
  "cue": "肘部微屈，手沿弧线向胸前合拢，躯干保持正向。",
  "unit": "次"
 },
 {
  "name": "站姿弹力带飞鸟",
  "area": "胸部",
  "gear": "弹力带",
  "aliases": "standing band chest fly 弹力带夹胸",
  "cue": "固定好弹力带，双手沿胸前弧线合拢，慢慢还原。",
  "unit": "次"
 },
 {
  "name": "单臂哑铃地板卧推",
  "area": "胸部",
  "gear": "哑铃",
  "aliases": "single arm dumbbell floor press 单手地板推胸",
  "cue": "仰卧屈膝，单手下放到上臂轻触地面，再平稳推出。",
  "unit": "次"
 },
 {
  "name": "错位俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "staggered push up 前后手俯卧撑",
  "cue": "一手靠近肩下，一手略向前，两侧都练，避免躯干扭转。",
  "unit": "次"
 },
 {
  "name": "弓箭手俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "archer push up 弓箭式俯卧撑",
  "cue": "宽距支撑，向一侧屈肘下降，另一侧手臂辅助，交替进行。",
  "unit": "次"
 },
 {
  "name": "爆发俯卧撑",
  "area": "胸部",
  "gear": "徒手",
  "aliases": "plyometric push up 弹跳俯卧撑",
  "cue": "在能稳定完成普通俯卧撑后尝试，双手落地时微屈肘缓冲。",
  "unit": "次"
 },
 {
  "name": "负重双杠臂屈伸",
  "area": "胸部",
  "gear": "单双杠",
  "aliases": "weighted dip 负重双杠 负重双杠撑体",
  "cue": "能稳定完成徒手组后再加负重，在肩部可控范围下降。",
  "unit": "次"
 },
 {
  "name": "对握器械划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "neutral grip machine row 对握划船机",
  "cue": "握住平行握把，肘沿身体两侧拉回，控制握把回程。",
  "unit": "次"
 },
 {
  "name": "宽握器械划船",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "wide grip machine row 宽握坐姿划船机",
  "cue": "背部保持稳定，肘向侧后方拉，肩部避免耸起。",
  "unit": "次"
 },
 {
  "name": "分动单臂下拉",
  "area": "背部",
  "gear": "固定器械",
  "aliases": "unilateral plate loaded pulldown 单臂悍马下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "调好腿垫和座椅，一侧肘向下拉，保持胸口平稳。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "单臂胸托哑铃划船",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "single arm chest supported dumbbell row 单手斜板胸托划船",
  "cue": "胸部贴在上斜凳上，单肘向后拉，肩胛自然移动。",
  "unit": "次"
 },
 {
  "name": "上斜哑铃上拉",
  "area": "背部",
  "gear": "哑铃",
  "aliases": "incline dumbbell pullover 斜板哑铃上拉",
  "cue": "双手稳定托住哑铃，肘微屈，只下放到肩能控制的位置。",
  "unit": "次"
 },
 {
  "name": "杠铃仰卧上拉",
  "area": "背部",
  "gear": "杠铃",
  "aliases": "barbell pullover 杠铃直臂上拉",
  "cue": "仰卧固定双脚，保持肘部微屈，均匀控制杠铃回程。",
  "unit": "次"
 },
 {
  "name": "史密斯俯身划船",
  "area": "背部",
  "gear": "史密斯机",
  "aliases": "smith machine bent over row 史密斯杠铃划船",
  "cue": "屈髋后维持躯干角度，把杠拉向下腹附近再慢放。",
  "unit": "次"
 },
 {
  "name": "单臂绳索直臂下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "single arm cable straight arm pulldown 单手直臂下压 背阔 背宽 lats latissimus dorsi",
  "cue": "肘部微屈，把握把沿同侧弧线拉到大腿前，控制还原。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "半跪单臂高位下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "half kneeling single arm cable pulldown 半跪姿单手下拉 背阔 背宽 lats latissimus dorsi",
  "cue": "先稳住骨盆，向身体同侧拉肘并慢慢伸手还原。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "交叉双绳下拉",
  "area": "背部",
  "gear": "绳索",
  "aliases": "dual cable crossover pulldown 双侧交叉高位下拉",
  "cue": "坐稳后从上方向下拉肘，双手路径错开，肩膀保持放松。",
  "unit": "次"
 },
 {
  "name": "坐姿弹力带划船",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "seated resistance band row 坐姿弹力绳划船",
  "cue": "固定好弹力带，坐姿拉肘至身体两侧，控制带子回弹。",
  "unit": "次"
 },
 {
  "name": "单臂弹力带划船",
  "area": "背部",
  "gear": "弹力带",
  "aliases": "single arm resistance band row 单手弹力绳划船",
  "cue": "一手握带，肘向后拉，双肩尽量保持同高。",
  "unit": "次"
 },
 {
  "name": "单臂悬挂划船",
  "area": "背部",
  "gear": "悬挂训练带",
  "aliases": "single arm suspension row TRX单臂划船",
  "cue": "先选较直立角度，单臂拉近握把并稳住胸口方向。",
  "unit": "次"
 },
 {
  "name": "负重引体向上",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "weighted pull up 负重正握引体 背阔 背宽 lats latissimus dorsi",
  "cue": "先确认负重固定，拉起时避免摆腿，伸臂回落要可控。",
  "unit": "次",
  "focus": "背阔肌"
 },
 {
  "name": "屈膝反向划船",
  "area": "背部",
  "gear": "单双杠",
  "aliases": "bent knee inverted row 屈腿澳式引体",
  "cue": "屈膝让脚掌踏地，抬髋后将胸口拉近横杠。",
  "unit": "次"
 },
 {
  "name": "单臂站姿哑铃推举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "single arm standing dumbbell overhead press 单手站姿肩推",
  "cue": "双脚站稳，单臂向上推举，回程避免身体向一侧倾。",
  "unit": "次"
 },
 {
  "name": "坐姿哑铃肩外旋",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "seated dumbbell external rotation 坐姿支撑肩外旋",
  "cue": "坐稳并将训练侧肘支撑在同侧膝上，用轻哑铃缓慢转动前臂。",
  "unit": "次"
 },
 {
  "name": "交替哑铃前平举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "alternating dumbbell front raise 哑铃单侧前举 肩前束 前肩 front delts anterior deltoid",
  "cue": "交替抬起哑铃至肩附近，控制回落，避免靠摆动发力。",
  "unit": "次",
  "focus": "三角肌前束"
 },
 {
  "name": "斜凳哑铃侧平举",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "incline dumbbell lateral raise 上斜凳侧举 肩中束 侧肩 lateral delts side delts",
  "cue": "稳住身体后抬臂到肩附近，慢慢把哑铃放回起点。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "双哑铃直立划船",
  "area": "肩部",
  "gear": "哑铃",
  "aliases": "dumbbell upright row 哑铃提拉",
  "cue": "两手沿身体前方提铃，肘抬至肩部舒适的高度。",
  "unit": "次"
 },
 {
  "name": "双绳索侧平举",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "dual cable lateral raise 龙门架双侧侧举 肩中束 侧肩 lateral delts side delts",
  "cue": "双手各持一根低位绳索，向两侧抬臂，避免身体后仰。",
  "unit": "次",
  "focus": "三角肌中束"
 },
 {
  "name": "坐姿绳索面拉",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "seated cable face pull 坐姿拉绳面拉 肩后束 后肩 rear delts posterior deltoid",
  "cue": "坐稳，双手把绳把拉到面部两侧，下放时保持张力。",
  "unit": "次",
  "focus": "三角肌后束"
 },
 {
  "name": "绳索肩内旋",
  "area": "肩部",
  "gear": "绳索",
  "aliases": "cable shoulder internal rotation 拉力器肩内旋",
  "cue": "上臂贴近身侧，肘弯约直角，让前臂向腹部转动。",
  "unit": "次"
 },
 {
  "name": "半跪地雷管推举",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "half kneeling landmine press 半跪单手地雷杆推举",
  "cue": "一膝着地，单手沿地雷杆斜上方推出，躯干保持平稳。",
  "unit": "次"
 },
 {
  "name": "杠铃直立划船",
  "area": "肩部",
  "gear": "杠铃",
  "aliases": "barbell upright row 杠铃立式提拉",
  "cue": "保持握距适中，杠铃沿身体前方抬到舒服的范围。",
  "unit": "次"
 },
 {
  "name": "壶铃倒置推举",
  "area": "肩部",
  "gear": "壶铃",
  "aliases": "bottoms up kettlebell press 倒握壶铃肩推",
  "cue": "用很轻的壶铃，先在肩前握稳，再把壶铃垂直推起。",
  "unit": "次"
 },
 {
  "name": "双壶铃推举",
  "area": "肩部",
  "gear": "壶铃",
  "aliases": "double kettlebell strict press 双手壶铃肩推",
  "cue": "先稳住肩前架式位置，再同时上推，回程停稳。",
  "unit": "次"
 },
 {
  "name": "弹力带肩上推举",
  "area": "肩部",
  "gear": "弹力带",
  "aliases": "resistance band overhead press 弹力绳肩推",
  "cue": "踏牢弹力带中部，双手向上推举，控制回到底部。",
  "unit": "次"
 },
 {
  "name": "分动器械弯举",
  "area": "手臂",
  "gear": "固定器械",
  "aliases": "iso lateral machine preacher curl 单臂器械弯举 分动牧师凳弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "调整座椅使上臂贴垫，单手弯举后慢慢放下。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "坐姿臂屈伸下压",
  "area": "手臂",
  "gear": "固定器械",
  "aliases": "seated dip machine 坐姿下压机 肱三头肌下压机 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "调好座椅，肘靠近身体，向下推握把后控制回程。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "腕力卷绳",
  "area": "手臂",
  "gear": "固定器械",
  "aliases": "wrist roller 卷腕器 腕力棒卷绳",
  "cue": "双手交替转动握把，卷绳并慢慢放回全长。",
  "unit": "次"
 },
 {
  "name": "哑铃反向弯举",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "dumbbell reverse curl 正握哑铃弯举 掌心向下弯举",
  "cue": "掌心向下，上臂稳定，手腕与前臂保持一直线。",
  "unit": "次"
 },
 {
  "name": "双哑铃仰卧臂屈伸",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "dumbbell skull crusher 双哑铃颅骨粉碎 臂屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "仰卧举铃，上臂尽量保持稳定，控制前臂屈伸。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "哑铃前臂旋前旋后",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "dumbbell wrist pronation supination 哑铃前臂旋转",
  "cue": "用轻哑铃并支撑前臂，缓慢转动掌心方向。",
  "unit": "次"
 },
 {
  "name": "哑铃手腕侧偏",
  "area": "手臂",
  "gear": "哑铃",
  "aliases": "dumbbell radial and ulnar deviation 哑铃腕尺偏 桡偏",
  "cue": "支撑前臂并用小重量，让手腕缓慢向两侧活动。",
  "unit": "次"
 },
 {
  "name": "仰卧绳索臂屈伸",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "lying cable triceps extension 龙门架仰卧三头屈伸 三头 三头肌 大臂后侧 手臂后侧 triceps",
  "cue": "用稳固训练凳，上臂朝上，屈肘后伸肘推离头部。",
  "unit": "次",
  "focus": "肱三头肌"
 },
 {
  "name": "绳索牧师凳弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "cable preacher curl 拉力器斜托弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "上臂贴垫，肘保持稳定，控制握把下降速度。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "高位单臂绳索弯举",
  "area": "手臂",
  "gear": "绳索",
  "aliases": "single arm high cable curl 单侧高位肱二弯举 二头 二头肌 手臂前侧 biceps",
  "cue": "手臂抬至肩附近，朝头侧屈肘，保持上臂稳定。",
  "unit": "次",
  "focus": "肱二头肌"
 },
 {
  "name": "背后杠铃腕弯举",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "behind the back barbell wrist curl 站姿杠铃卷腕",
  "cue": "在身体后侧握稳轻杠，前臂稳定，仅在手腕活动。",
  "unit": "次"
 },
 {
  "name": "杠铃静止持握",
  "area": "手臂",
  "gear": "杠铃",
  "aliases": "barbell static hold 杠铃握力悬停",
  "cue": "从安全限位取杠，双脚站稳，直臂持握并持续呼吸。",
  "unit": "秒"
 },
 {
  "name": "固定器械前蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "front squat machine 器械前蹲 前蹲机",
  "cue": "起身解锁后，双脚稳踩踏板，下蹲时保持脚跟受力。",
  "unit": "次"
 },
 {
  "name": "单腿水平腿举",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg horizontal leg press 单脚坐姿蹬腿机 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "单脚踩稳踏板，保持骨盆贴靠背，控制回到起点。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "反向哈克深蹲",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "reverse hack squat 面向哈克机深蹲",
  "cue": "仅在器械允许反向站位时练习，先设限位并确认出入动作。",
  "unit": "次"
 },
 {
  "name": "单腿坐姿提踵",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "single leg seated calf raise 单脚坐姿提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "一侧前脚掌踩实踏板，抬高脚跟，缓慢回落。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "站姿器械提踵",
  "area": "腿部",
  "gear": "固定器械",
  "aliases": "standing calf raise machine 站姿提踵机 肩负式提踵 小腿后侧 腓肠肌 比目鱼肌 calves calf",
  "cue": "前脚掌踩稳，抬脚跟时稳定肩垫，下降到可控位置。",
  "unit": "次",
  "focus": "小腿三头肌"
 },
 {
  "name": "史密斯前蹲",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith machine front squat 史密斯前肩深蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "设好限位，杠在肩前托稳，选择能让脚掌保持受力的站位。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "史密斯分腿蹲",
  "area": "腿部",
  "gear": "史密斯机",
  "aliases": "smith machine split squat 史密斯原地箭步蹲",
  "cue": "双脚前后站定，下蹲时让前脚掌踩实，左右分别训练。",
  "unit": "次"
 },
 {
  "name": "安全杠深蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "safety bar squat SSB深蹲 安全深蹲杠",
  "cue": "先调好保护高度，手握前把，屈髋屈膝后平稳起身。",
  "unit": "次"
 },
 {
  "name": "高脚跟杠铃深蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "heel elevated barbell squat 垫脚跟杠铃蹲 股四 大腿前侧 腿前侧 quads quadriceps",
  "cue": "用稳固脚跟垫，两脚保持受力，从可控深度起身。",
  "unit": "次",
  "focus": "股四头肌"
 },
 {
  "name": "杠铃反向箭步蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "barbell reverse lunge 杠铃后撤弓步",
  "cue": "杠铃位置固定，向后踩定再下蹲，用前脚推地返回。",
  "unit": "次"
 },
 {
  "name": "杠铃行走箭步蹲",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "barbell walking lunge 杠铃走步弓步蹲",
  "cue": "留足行走空间，前脚落稳后再下蹲，交替向前。",
  "unit": "次"
 },
 {
  "name": "杠铃登阶",
  "area": "腿部",
  "gear": "杠铃",
  "aliases": "barbell step up 杠铃上台阶",
  "cue": "选择低且稳固的台面，整只前脚踩稳后再起身。",
  "unit": "次"
 },
 {
  "name": "哑铃前向箭步蹲",
  "area": "腿部",
  "gear": "哑铃",
  "aliases": "dumbbell forward lunge 哑铃前跨弓步",
  "cue": "一步向前落稳，再屈髋屈膝，推地收回原位。",
  "unit": "次"
 },
 {
  "name": "扶持手枪式深蹲",
  "area": "腿部",
  "gear": "徒手",
  "aliases": "assisted pistol squat 辅助手枪蹲 扶杆单腿蹲",
  "cue": "握住固定扶手，以一脚站稳，在能控制的深度下蹲。",
  "unit": "次"
 },
 {
  "name": "垫高罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "deficit romanian deadlift RDL垫高 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "站在稳固的低垫上屈髋，下放只到背部还能保持稳定的位置。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "相扑停顿硬拉",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "paused sumo deadlift 停顿相扑硬拉",
  "cue": "宽站位起拉，杠离地后短暂停留再完成起身。",
  "unit": "次"
 },
 {
  "name": "地板杠铃臀桥",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "barbell glute bridge 杠铃臀桥 地面杠铃臀桥 伸髋 臀肌 glute max gluteus maximus",
  "cue": "仰卧屈膝，隔垫固定杠铃，抬髋时保持肋骨自然下沉。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "坐姿杠铃早安式",
  "area": "臀髋",
  "gear": "杠铃",
  "aliases": "seated barbell good morning 坐姿早安式",
  "cue": "肩后托稳轻杠，坐在固定凳面，以髋部为轴前倾后还原。",
  "unit": "次"
 },
 {
  "name": "双哑铃传统硬拉",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "dumbbell conventional deadlift 双哑铃硬拉 落地哑铃硬拉",
  "cue": "各握一只哑铃，屈髋屈膝向下，再踩地伸髋起身。",
  "unit": "次"
 },
 {
  "name": "哑铃相扑硬拉",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "dumbbell sumo deadlift 哑铃宽距硬拉",
  "cue": "宽站位握住身前的哑铃，脚掌稳定受力，站直后慢放。",
  "unit": "次"
 },
 {
  "name": "单腿哑铃臀推",
  "area": "臀髋",
  "gear": "哑铃",
  "aliases": "single leg dumbbell hip thrust 单脚负重臀推 伸髋 臀肌 glute max gluteus maximus",
  "cue": "上背靠稳固凳，哑铃固定在髋前，一侧脚踩地抬髋。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "史密斯硬拉",
  "area": "臀髋",
  "gear": "史密斯机",
  "aliases": "smith machine deadlift 史密斯传统硬拉",
  "cue": "调整站位使杠离腿适当近，屈髋屈膝后沿导轨起身。",
  "unit": "次"
 },
 {
  "name": "史密斯臀桥",
  "area": "臀髋",
  "gear": "史密斯机",
  "aliases": "smith machine glute bridge 史密斯地面臀桥 伸髋 臀肌 glute max gluteus maximus",
  "cue": "仰卧于垫面，隔垫固定杠位，先确认锁钩和限位可操作。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "单腿器械臀推",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "single leg hip thrust machine 单腿臀推机 伸髋 臀肌 glute max gluteus maximus",
  "cue": "靠稳背垫并系稳压带，单脚踩牢，从髋部抬起。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "站姿臀部后伸机",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "standing glute kickback machine 臀部后踢机 站姿后踢臀 伸髋 臀肌 glute max gluteus maximus",
  "cue": "双手扶稳器械，抬腿时让髋部与躯干尽量保持正向。",
  "unit": "次",
  "focus": "臀大肌"
 },
 {
  "name": "站姿器械髋外展",
  "area": "臀髋",
  "gear": "固定器械",
  "aliases": "standing hip abduction machine 站姿臀外展机 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "站稳支撑腿，训练腿向侧方推垫，控制回到中线。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "绳索罗马尼亚硬拉",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "cable romanian deadlift 拉力器RDL 大腿后侧 腿后侧 腘绳 股后肌群 hamstrings 伸髋 臀肌 glute max gluteus maximus",
  "cue": "面向低位滑轮，向后推髋保持张力，再平稳伸髋。",
  "unit": "次",
  "focus": "腘绳肌、臀大肌"
 },
 {
  "name": "侧卧绳索髋外展",
  "area": "臀髋",
  "gear": "绳索",
  "aliases": "side lying cable hip abduction 卧式拉力器髋外展 臀外侧 侧臀 臀肌 glute med gluteus medius",
  "cue": "脚踝扣稳绑带，侧卧叠髋抬起上侧腿，控制回落。",
  "unit": "次",
  "focus": "臀中肌"
 },
 {
  "name": "弹力带髋铰链",
  "area": "臀髋",
  "gear": "弹力带",
  "aliases": "banded hip hinge 弹力带屈髋练习",
  "cue": "把弹力带固定在身后，让骨盆轻向后移，再伸髋站直。",
  "unit": "次"
 },
 {
  "name": "臀桥静止",
  "area": "臀髋",
  "gear": "徒手",
  "aliases": "glute bridge hold 臀桥停留 臀桥等长 伸髋 臀肌 glute max gluteus maximus",
  "cue": "脚掌踩稳，抬髋保持肩到膝的大致直线并持续呼吸。",
  "unit": "秒",
  "focus": "臀大肌"
 },
 {
  "name": "鸟狗式静止",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bird dog hold 鸟狗停留 对侧伸展停留",
  "cue": "四点支撑后伸出对侧手脚，保持骨盆平稳并呼吸。",
  "unit": "秒"
 },
 {
  "name": "高位平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "high plank straight arm plank 直臂平板 手掌平板",
  "cue": "手放肩下，撑稳肩胛，让躯干与腿保持一线。",
  "unit": "秒"
 },
 {
  "name": "反向平板支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "reverse plank 仰面平板支撑",
  "cue": "双手在身体后侧撑地，抬起髋部保持身体平稳。",
  "unit": "秒"
 },
 {
  "name": "侧平板抬腿",
  "area": "核心",
  "gear": "徒手",
  "aliases": "side plank leg lift 侧桥外展 侧腹 侧腰 obliques",
  "cue": "侧向支撑稳住骨盆，再将上侧腿抬起并控制回落。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "熊式支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "bear plank bear hover 四点熊式停留",
  "cue": "手在肩下，膝悬停在地面上方，保持背部稳定。",
  "unit": "秒"
 },
 {
  "name": "屈膝中空支撑",
  "area": "核心",
  "gear": "徒手",
  "aliases": "tuck hollow hold 屈腿中空保持 腹肌 rectus abdominis abs",
  "cue": "仰卧屈髋屈膝，抬肩后维持下背贴垫并自然呼吸。",
  "unit": "秒",
  "focus": "腹直肌"
 },
 {
  "name": "队长椅直腿举腿",
  "area": "核心",
  "gear": "固定器械",
  "aliases": "captains chair straight leg raise 垂直举腿架举腿 罗马椅支撑抬腿",
  "cue": "前臂放稳支撑垫，慢慢抬腿至可控高度再回落。",
  "unit": "次"
 },
 {
  "name": "悬垂脚尖触杠",
  "area": "核心",
  "gear": "单双杠",
  "aliases": "toes to bar TTB 悬垂举腿触杠",
  "cue": "先稳住悬垂，收腹抬腿接近杠，回落时减少摆动。",
  "unit": "次"
 },
 {
  "name": "站姿绳索斜向上提拉",
  "area": "核心",
  "gear": "绳索",
  "aliases": "standing low to high cable chop 低到高伐木 低位绳索伐木 侧腹 侧腰 obliques",
  "cue": "从体侧低位起始，保持手肘微屈，朝对侧肩上方提拉。",
  "unit": "次",
  "focus": "腹斜肌"
 },
 {
  "name": "跪姿绳索抗伸展",
  "area": "核心",
  "gear": "绳索",
  "aliases": "kneeling cable anti extension hold 跪姿绳索核心停留",
  "cue": "背向固定点跪立，双手握把伸向前上方，避免抬起肋骨。",
  "unit": "秒"
 },
 {
  "name": "滑盘收膝",
  "area": "核心",
  "gear": "滑盘",
  "aliases": "slider knee tuck 滑盘双腿收腹",
  "cue": "双脚踩滑盘，直臂撑稳后收双膝，再平稳滑回。",
  "unit": "次"
 },
 {
  "name": "单臂壶铃过顶行走",
  "area": "核心",
  "gear": "壶铃",
  "aliases": "single arm kettlebell overhead carry 壶铃举过头走路",
  "cue": "用轻壶铃在头上握稳，保持肋骨稳定，小步直行。",
  "unit": "秒"
 },
 {
  "name": "悬垂高翻",
  "area": "全身与有氧",
  "gear": "杠铃",
  "aliases": "hang power clean 悬垂力量翻 悬垂翻举",
  "cue": "先用轻杠学习，用髋腿将杠带起，在肩前接稳再回落。",
  "unit": "次"
 },
 {
  "name": "杠铃深蹲推举",
  "area": "全身与有氧",
  "gear": "杠铃",
  "aliases": "barbell thruster 杠铃推蹲 杠铃深蹲接推举",
  "cue": "从肩前做前蹲，借站起的动力推举后再回到肩前。",
  "unit": "次"
 },
 {
  "name": "单臂哑铃抓举",
  "area": "全身与有氧",
  "gear": "哑铃",
  "aliases": "single arm dumbbell snatch 单手哑铃上抓",
  "cue": "单手持铃，借髋腿将铃带到头上，站稳后再降铃。",
  "unit": "次"
 },
 {
  "name": "双哑铃高翻",
  "area": "全身与有氧",
  "gear": "哑铃",
  "aliases": "double dumbbell clean 哑铃翻举 双手哑铃上肩",
  "cue": "屈髋屈膝后站起，将两只哑铃平稳接在肩前。",
  "unit": "次"
 },
 {
  "name": "哑铃划船支撑",
  "area": "全身与有氧",
  "gear": "哑铃",
  "aliases": "renegade row 叛逆划船 平板支撑划船",
  "cue": "用稳定的哑铃作支撑，双脚略宽，单臂划船时稳住骨盆。",
  "unit": "次"
 },
 {
  "name": "原地后踢腿跑",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "butt kicks heel flicks 后踢腿热身 臀踢跑",
  "cue": "原地轮流把脚跟带向臀部，手臂自然摆动，轻盈落脚。",
  "unit": "秒"
 },
 {
  "name": "原地踏步",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "march in place 居家踏步 原地走",
  "cue": "交替抬脚落地，手臂自然摆动，选择舒服的节奏。",
  "unit": "分钟"
 },
 {
  "name": "斜板登山跑",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "incline mountain climber 高支撑登山者",
  "cue": "双手撑在稳固高台，交替前收膝盖，选择能保持躯干稳定的速度。",
  "unit": "秒"
 },
 {
  "name": "深蹲跳",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "squat jump 徒手跳蹲",
  "cue": "小幅下蹲后向上跳，落地时屈髋屈膝并维持平衡。",
  "unit": "次"
 },
 {
  "name": "台阶踏步间歇",
  "area": "全身与有氧",
  "gear": "徒手",
  "aliases": "step aerobics interval 有氧踏板操 踏板间歇",
  "cue": "用防滑低踏板，踩实后再换脚，累时降低节奏。",
  "unit": "分钟"
 },
 {
  "name": "动感单车间歇",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "spin bike intervals 动感单车间歇骑行",
  "cue": "调好车座，先轻松骑行，逐步交替提高和降低阻力。",
  "unit": "分钟"
 },
 {
  "name": "无动力跑步机",
  "area": "全身与有氧",
  "gear": "有氧器械",
  "aliases": "curved treadmill 弧形跑步机 自驱跑步机",
  "cue": "用较慢速度适应跑带，调整步伐逐步加速。",
  "unit": "分钟"
 },
 {
  "name": "坐姿体前屈拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "seated hamstring stretch 坐姿单腿前屈",
  "cue": "坐稳伸出一腿，从髋部轻向前倾，在轻拉感处保持。",
  "unit": "秒"
 },
 {
  "name": "仰卧胸椎旋转",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "supine thoracic rotation 仰卧交叉转体",
  "cue": "仰卧屈膝，让双膝缓慢落向一侧，肩部自然贴近地面。",
  "unit": "次"
 },
 {
  "name": "站姿侧弯伸展",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "standing side bend stretch 站立侧屈",
  "cue": "双脚站稳，一手过顶向对侧伸展，在舒服的位置呼吸。",
  "unit": "秒"
 },
 {
  "name": "墙面肩胛绕环",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "wall shoulder circles 肩胛绕圈 墙面爬肩",
  "cue": "面墙站立，手沿墙缓慢画圈，只经过肩部可控的范围。",
  "unit": "次"
 },
 {
  "name": "髋飞机",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "hip airplane 扶墙髋飞机 单腿髋旋转",
  "cue": "扶住稳固支撑，单腿微屈，缓慢转开并收回骨盆。",
  "unit": "次"
 },
 {
  "name": "四点跪姿手腕前后摇",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "quadruped wrist rocks 手腕承重热身",
  "cue": "掌心着地，缓慢将身体重心前后移动，控制手腕受力。",
  "unit": "次"
 },
 {
  "name": "半跪髋屈肌动态摆动",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "dynamic hip flexor rocks 跪姿髋屈肌热身",
  "cue": "一膝垫稳，收住骨盆，缓慢前移并退回起点。",
  "unit": "次"
 },
 {
  "name": "坐姿踝绕环",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "ankle circles 踝关节画圈 脚踝环绕",
  "cue": "坐姿抬起一只脚，在舒适范围内向两个方向画圈。",
  "unit": "次"
 },
 {
  "name": "侧卧股四头肌拉伸",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "side lying quadriceps stretch 侧卧拉大腿前侧",
  "cue": "侧卧后轻握上侧脚踝，双膝靠近，在轻拉感处停住。",
  "unit": "秒"
 },
 {
  "name": "仰卧腿后侧动态伸膝",
  "area": "活动度",
  "gear": "徒手",
  "aliases": "supine active knee extension 动态腘绳肌伸展",
  "cue": "双手托住大腿后侧，保持髋部位置，缓慢伸屈小腿。",
  "unit": "次"
 },
 {
  "name": "弹力带绕肩",
  "area": "活动度",
  "gear": "弹力带",
  "aliases": "band shoulder pass through 弹力带过肩 肩绕环",
  "cue": "用较宽握距，把带子缓慢过头到身体后方，避免强拉。",
  "unit": "次"
 },
 {
  "name": "弹力带脚踝活动",
  "area": "活动度",
  "gear": "弹力带",
  "aliases": "banded ankle mobilization 弹力带踝背屈",
  "cue": "确认低位固定可靠，脚跟踩稳，轻缓前移膝盖再退回。",
  "unit": "次"
 },
 {
  "name": "泡沫轴滚压内收肌",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll adductors 泡沫轴大腿内侧放松",
  "cue": "俯卧屈一侧髋，把泡沫轴置于大腿内侧软组织，小幅滚动。",
  "unit": "秒"
 },
 {
  "name": "泡沫轴滚压腿后侧",
  "area": "活动度",
  "gear": "泡沫轴",
  "aliases": "foam roll hamstrings 泡沫轴腘绳肌放松",
  "cue": "坐姿双手在身后支撑，把轴置于大腿后侧，缓慢前后小幅滚动。",
  "unit": "秒"
 }
];
