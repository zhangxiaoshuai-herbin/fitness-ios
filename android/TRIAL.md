# 安卓内测版安装与更新

要试用新版，认准安装时显示的「健身日历内测」。保留手机上原来的「健身日历」。不要为安装内测版而卸载旧版、清空存储或关闭系统安全保护。

## 已经安装 v94 至 v140 的同签名内测版

可直接打开 v141 内测包选择「更新」。不必先卸载。首次打开后，核对原有报告、视频和训练计划。多段复盘依赖本机原片和已核对的分析结果，选段分析、手改次数后与回位标记不符的片段不会作为汇总依据。

## 我已经用过 v92 或 v93

两个图标同时保留是正常的。旧调试版使用 `cn.fitcalendar.training`，内测版使用 `cn.fitcalendar.training.trial`。首次打开内测版时没有旧版数据。原有的计划、记录、报告和视频仍在旧应用里。

要重新分析一段旧录像，先在旧版训练报告中下载原片，确认系统文件管理器可以打开。进入内测版，选择对应动作，点「从相册导入」，预览后保存。选择「仅用录像完成」，再点「分析动作」。确认是本人、核对次数后再决定是否计入训练。内测版会生成当天的新记录。历史训练日期、饮食、重量和周计划不会跟随录像导入。只想保留历史时，直接在旧版查看，避免重复记组。

## 已装内测版，后续怎么更新

在同一手机、同一 Android 用户下，打开后续同一签名的内测 APK，选择「更新」。更新后查看最近的报告和本机录像。安装界面若要求先卸载，请取消，核对来源和签名。正式商店版会独立发布，内测数据在不同应用、不同设备和重装之间不会自动同步。

## 给接手开发者

1. 在 `android/app/build.gradle` 增加 `currentCode`。使用 [覆盖安装工作流](../.github/workflows/trial-upgrade.yml)，在 GitHub Actions 手动选择提交所在的分支。发包前保持 `turn_only` 关闭，确认全部九组升级检查成功，核对工作流对应的完整提交。仅下载 `Trial-Unsigned`，校验 GitHub 制品摘要并解压。`Trial-Verification` 使用一次性模拟器证书，切勿发给用户。
2. 在本机运行 `python android/prepare_assets.py` 和 `python android/verify_package.py <未签名APK路径>`。用 SDK 的 `aapt dump badging` 核对包名、版本号和应用名。验证源码、制品和内置资源后，记录未签名 APK 的 SHA-256。脚本接收的摘要必须来自已核验的这次构建。
3. 在已初始化内测签名的原 Windows 账户下，用 PowerShell 7.2 或更高版本执行下例。参数依次对应已验证的文件、新的输出文件、Android SDK Build Tools 目录、版本号和摘要。使用 JDK 17 或以上版本，设置 `JAVA_HOME` 或传入 `-JavaHome`。

```powershell
./android/sign-trial.ps1 -UnsignedApk $verifiedApk -OutputApk $newApk -BuildTools $sdkBuildTools -Version $code -ExpectedSha256 $verifiedDigest
```

4. 只分发最终签名文件。用 Android SDK 的 [apksigner](https://developer.android.com/tools/apksigner) 执行 `verify --verbose --print-certs`，核对一个签名者及其 SHA-256 指纹。v94 内测公钥证书指纹为 `E0380EE8027FF65CF5EE85657C8B671AA34F03618AE199FC823588BA19479C39`。私钥不可提交，也不要通过聊天或工单传送。

### 保留签名身份

本机已初始化内测密钥，更新时不要再执行 `-Initialize`。首次为完全独立的测试系列创建密钥才使用该选项。脚本遇到现有目录会拒绝重复创建，遇到材料缺失会停止。密钥位于签名账户的 `%LOCALAPPDATA%\FitCalendar\AndroidTrial`，使用当前 Windows 用户的 DPAPI 保护随机口令。仅复制此目录到另一台电脑不足以恢复签名能力。重装系统、更换电脑或移交账户前，负责人需完成受控的离线密钥备份和恢复演练。此密钥只给内测使用，正式应用另行配置[发布签名](https://developer.android.com/studio/publish/app-signing)。

### 验收范围

[v141 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52932617376)对应提交 `8b0999e`。首组取消后，如果仍可自动核对本人，界面突出「延时 5 秒」，保留立即拍摄的手动确认入口。只在本人重新站回原机位并通过检查后开录。Android 15 模拟器从 v94 升级，九组共 21 项不同检查一次通过。另有 168 项自动化检查通过。

本机 v141 内测 APK 的 SHA-256 为 `192cf90b64d404d443e3fe8e1dbf439dfaea6a656d6f651957e8d55627f5c81c`。已核对 56 项资源和 v2、v3 签名，证书与 v137、v140 一致。升级测试使用临时证书。仍需在实体手机上确认覆盖安装、旧报告保留和实际机位复用。

[v140 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52930728693)对应提交 `5e3055d`。Android 15 模拟器从 v94 升级，九组共 21 项不同检查一次通过。首组取消后等 6 秒没有误录，相机和锁定的训练者仍是原来的。点「延时 5 秒」重试后识别出 3 次深蹲。下一组取消后，记录里仍然只有一组和一段录像。高位下拉换边、深蹲架遮挡和原机位连拍也通过。另有 168 项自动化检查通过。

本机 v140 内测 APK 的 SHA-256 为 `b980d8ce665aa4bb6c62f69cd31886305496a7d357a4f3fd2920de6e6859afd3`。56 项资源和 v2、v3 签名已核对，签名证书与 v137 一致。模拟器升级使用临时证书。实体手机从 v137 更新后，请用[离线试练单](../scripts/phone_trial.html)检查「取消延时开拍」和「原机位延时再拍」。

[v137 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52773041748)对应提交 `1db08ab`。Android 15 模拟器从 v94 升级，九组共 21 项不同检查最终通过。另有 168 项自动化检查通过。配重塔在右侧时自动对齐并沿用上一组取景，换到左侧后重新检查。徒手深蹲的组内报告首次等待开录超时，日志没有录制开始事件。原包单独复测通过，慢设备的首组开拍仍需跟进。

本机 v137 内测 APK 的 SHA-256 为 `8ca84e00b273ec90ff9946c243ea341e49535067a75e372d3c4b5c6348c06d4e`。已核对 56 项资源和 v2、v3 签名，证书与 v136 一致。模拟器使用临时证书，仍需实体手机验证同签名更新。

[v136 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52770314823)对应提交 `b874f44`。Android 15 模拟器从 v94 升级，九组共 20 项不同检查均通过。另有 164 项自动化检查通过。深蹲重放认出 3 次，单独核对了腰部出现重复识别框的第 4.693 秒。旁人交叉的对照样片仍停止自动计数。上次中断的完整经过未稳定复现，实际场馆的遮挡和弱光仍需测试。

本机 v136 内测 APK 的 SHA-256 为 `1535713bd4cfbf6b761ee686d2d3141ef165c86145e1d3909a934a1da1c38b19`。已核对 56 项资源和 v2、v3 签名，证书与 v135 一致。自动化测试使用临时证书，尚未在实体手机执行覆盖安装。

[v135 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52764495596)对应提交 `2b49d1a`。Android 15 模拟器从 v94 升级，八组共 19 项不同检查最终通过。卧推样片识别 3 次与 4 次。遮挡样片只让用户核对中断前的 1 次，未自动记组。深蹲延时开拍约 6.88 秒启动。另一项深蹲报告测试首次在约 4.61 秒因无法确认同一人停止计次，原包单独复测通过。真机仍须验证慢设备、低照度、遮挡与多人交叉。

本机 v135 内测 APK 的 SHA-256 为 `056540ac37101beb1298995cb2127c57f50c20ab3cfc785a479c3a01e1c6e008`。已核对 56 项资源和 v2、v3 签名，与 v134 证书一致。自动化升级测试用临时证书，仍需实体手机验证同签名覆盖更新。

[v134 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52755749970)对应提交 `69163cb`。七组 Android 15 模拟器从 v94 覆盖更新，16 项不同检查通过。机位不变时可续拍。单人确认页没有编号，首次全身取景与本人一起确认。使用预录深蹲样片，点击后约 7.91 秒开录，报告记 1 组 3 次。取消下一组没有误录。

本机 v134 内测 APK 的 SHA-256 为 `ccb3f43218d409b8944d879f879039388f650c0dd0e91822a20a31c0f5ee46d9`。已核对 55 项资源和 v2、v3 签名，证书与 v132 一致。自动化升级使用临时证书，实体手机同签名更新和真实健身房试拍待验证。

[v132 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52734097764)对应提交 `dbd34fb`。Android 15 模拟器七组分别从 v94 覆盖更新，共 16 项不同检查通过。新增的延时开拍测试使用预录的深蹲样片，首次等待开录超时，未启动录像。同一构建单独复测时，点击确认本人后约 6.71 秒启动录像，分析得到 3 次。保存这组再取消下一组的倒计时，未启动第二次录像。原机位拍摄、移位后重新对齐和器械遮挡请同时参考[离线试练单](../scripts/phone_trial.html)。

本机 v132 内测 APK 的 SHA-256 为 `ab10f4e24dd0c13fe663e6dc2b082d289f80730463bab2aedaaf00d8b5dc66e2`。已核对 55 项资源和签名证书，与 v128 使用相同内测签名。自动化升级使用临时证书。实体手机上从 v128 更新、真实机位复用、训练中有人经过和弱光下延时开拍仍需验证。

[v128 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52708358079)对应提交 `faaa0b6`。Android 15 模拟器六组测试均从 v94 覆盖更新，共 15 项不同检查通过。新增的连续两组测试预设本人和取景已确认，用同一段深蹲样片跑两次离线分析。第一组填写 42.5 kg，第二组点击「沿用上组 42.5 kg，记 3 次」。重载后结束训练，报告有两条独立的 3 次记录，各自对应一段录像。另测了清空重量、上组被改动、解除锁定和换动作等情况。

本机 v128 内测 APK 的 SHA-256 为 `3dcdc6216184aa511bad3a5cb3d6a1a4fd97e710525fd81c921ef9ab8af13698`。核对过 55 项资源，签名证书与 v124 一致。自动化升级用临时测试证书，实体手机上从 v124 覆盖安装和健身房实拍仍需验证。

[v124 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52551873614)对应提交 `fd7b20f`。从 v94 覆盖升级，Android 15 模拟器五组共 14 项不同的离线检查通过，其中录后分析在首次运行提示核对本人，原提交重跑通过，详见[交接书](../HANDOFF.md#计数的已知限制)。另在桌面浏览器加载安装包资源，模拟深蹲架偏移、复位和连续录制，核对 320 和 402 像素宽度下的主按钮和计时。使用同一段三次深蹲录像测两组，录后分析各为 3 次，修改重量、刷新和保存报告均通过。场馆实测仍待进行。

本机 v124 内测 APK 的 SHA-256 为 `33daed8abe24fd2f96e4795ba65947ffecd25e349a5342e1e53ae878265a2c2a`。已核对 55 项资源，签名证书与 v123 一致。

[v123 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52545183065)对应提交 `5e2069f`。Android 15 模拟器从 v94 升级，五组共 14 项不同的离线检查通过。新增的自由拍摄用例用模拟画面把深蹲架向右移动，核对提示和禁拍状态。摆正后拍一组，确认显示沿用机位，再将画面移开并复位，旧的沿用提示应消失。各组都核对了旧报告和旧应用的保留情况。

本机 v123 内测 APK 的 SHA-256 为 `8af82f024af5ef0a04f28dc33452fc7c67c4701e4da618a74add428cc132dfe7`。已核对 55 项资源，签名证书与 v122 一致。仍需在真实器械旁实测。

[v122 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52525643332)对应提交 `f254f91`。Android 15 模拟器从 v94 覆盖升级，五组共 13 项不同的离线检查通过。另在电脑加载包内资源，模拟耳机指令和已纠正的动作，验证停录和下一组开场都不重复过时提醒。没有测量真实蓝牙耳机的出声延迟。

本机 v122 内测 APK 的 SHA-256 为 `9004b92f4570d824c46ea75ddea550b6400f5f498dcea9d4396b0525dc4ffb25`。已核对 55 项资源，与 v121 的签名证书一致。

[v121 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52516477119)对应提交 `a5dd36c`。Android 15 模拟器从 v94 覆盖升级，五组共 13 项不同的离线检查通过。另在电脑加载包内资源，用同一段三次深蹲样片跑五轮实时录制，每轮都识别出三次回位。不同采样时刻仍可能漏计，未做实体手机、蓝牙耳机或真实健身房验收。

本机 v121 内测 APK 的 SHA-256 为 `dec67ff41ed4ddfe7186ef8cd43b7c1c4387f7f6b61572cb41dffbe7f957c19e`。已核对 55 项资源，与 v120 的签名证书一致。

[v120 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52513559658)对应提交 `1e85794`。Android 15 模拟器从 v94 覆盖升级，五组共 13 项不同的离线检查通过。另在电脑上加载包内页面，复测自动校准、原位续拍、移位拦截、整段分析和下一组提醒。耳机端与动作问题用模拟数据验证，未在真机健身房环境验收。

本机 v120 内测 APK 的 SHA-256 为 `097b822c212ffe560a7f346829957c72a7f2723caf58a38080e04d7930f9eb34`。已核对 55 项资源和 v119 同一签名证书。

[v119 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52452496007)对应提交 `4fee7fa`。Android 15 模拟器用临时证书从 v94 覆盖更新，五组共 13 个不同的离线用例通过，升级前后原报告一致。用安装包内资源在桌面浏览器复测自动取景、深蹲架连拍、遮挡恢复、报告和语音提醒。动作问题使用预设结果检查交互，另用深蹲样片验证实际计数、保存和重开。

本机 v119 内测 APK 的 SHA-256 为 `c7374d27dae23faca120dbddbe8f6bf942abf95e3beacb466da5b511211d0fda`。签名前后核对 55 项资源，与 v118 的签名证书一致。尚未在实体手机上验证覆盖更新和健身房实拍。

[v118 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52450360191)对应提交 `7c6f0c2`。Android 15 模拟器从 v94 覆盖升级，五组共 13 个不同的离线用例通过，原报告内容一致。模拟器使用临时证书。另用安装包中的资源在桌面浏览器检查录像开头，解除本人锁定后，原片保留，分析前需确认。未解除时单人样片仍能直接分析，开头位置不符时会停下。

本机 v118 内测 APK 的 SHA-256 为 `819a3300c667fbdb0a29b46dfcab92e22aec32387acfd35f08f363712e137093`。签名前后核对 55 项资源，与 v117 的签名证书一致。实体机覆盖更新和现场试拍仍待验证。

[v117 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52296197359)对应提交 `34177f2`。Android 15 模拟器使用临时证书，五组从 v94 升级，13 个不同的离线用例均通过。升级前后旧报告一致。固定深蹲架连拍时无需标点，位置变化时仍要核对本人。实体手机请试拍两组，再移动三脚架，检查虚线能否自动恢复。若出现黄框，确认一次后记录等待时间。

本机 v117 内测 APK 的 SHA-256 为 `bfd27e29d0cd032889e2998479990d7f0018f4a79f5166a0028f1d9755cb602c`。签名前后核对 55 项资源，证书与 v116 一致。实体机覆盖更新与健身房实拍尚未验证。

[v116 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52293146795)对应提交 `b30dd99`。Android 15 模拟器分五组从 v94 升级，复测后共 13 个不同的离线用例通过。新增的两项分别验证单人深蹲中误检到大腿时仍能认出两次完整动作，以及旁人穿过、发生遮挡时不自动采用次数。首轮有一次拍照后横向移动，确认时黄框未能及时变绿。保持了原有的画面时效要求，现场请继续记录确认等待时间。模拟器使用临时证书。

本机 v116 内测 APK 的 SHA-256 为 `e30d0e360144c3e2ea8cc7705d022f75270946eb929b6132f80072e43c33fcfd`。签名前后核对 55 项资源，签名证书与 v115 一致。真实健身房和实体手机覆盖更新尚未验证。单人拍摄时如果出现「需要核对」，请在[试练单](../scripts/phone_trial.html)中按真实画面填写，单人深蹲中断会单独列出。出现遮挡时应选对应场景。

[v115 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52290006951)对应提交 `1e94f73`。Android 15 模拟器分五组从原版 v94 覆盖更新，共 11 个不同的离线测试通过。模拟器使用临时证书。测试相机提前解码样片，再以实时速度交给应用录像。机位连拍、录完再分析、训练中看报告分别在独立模拟器上检查，停录前按取景页提示等 1 秒。

[较早测试](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52271843414)中有录像因停顿转为人工核对，一次开录前全身入镜勾选未保持。提前解码样片后仍有[计数不全](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52275476570)和[跟随中断](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52276549889)。未取得上述失败录像。[分开检查录像和器械校准后](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52288677655)保留了一段漏计录像，末帧对应 10 秒样片约 9.25 秒处。新测试环境使用四核模拟器，测试相机在开录前将 RGBX 样片转为 I420。桌面端两次重录单人样片时均有一段在约 3.7 秒误报识别框重叠，需手动核对。正式应用的跟随与停顿判定规则保持不变，不能据此推断现场成功率。

请用[离线试练单](../scripts/phone_trial.html)分别检查「原机位连拍」「三脚架移位」「器械被遮挡后恢复」和「换位后确认本人」。同机位连续拍摄无需标点。保持手机不动、训练者换位时可能需要确认黄框里的人。回看时检查起始、最低点和回位画面能否读出。

v115 本机内测 APK 的 SHA-256 为 `8fdfb55a9928b529cc8788a266b9acb1abd66a8fb95bb63eede9a47408582c14`。签名前后核对 55 项资源，最终包与 v114 的签名证书一致。尚未验证实体机覆盖更新。

[v114 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52266800360)对应提交 `cbadfce`。Android 15 模拟器从 v94 升级，用相同安装包分三组运行，共 11 个不同的离线测试，复测后全部通过。每台模拟器分别执行升级前保存和升级后核对。两段新增的高位下拉样片分别检查两次回位的时间范围，以及旁人遮挡后停止跟随、不直接填入次数。云端升级使用临时签名，实体手机升级仍待验证。拍照后换位的确认步骤曾出现一次超时，复测通过。更早的连续测试还出现过模拟器断线和一次深蹲跟踪中止，现场请重点记录这些情况。

v114 本机内测 APK 的 SHA-256 为 `08211c62a01c872bb88dda189c81f2378ab86ce3ab76816ad8f9b5cdabebbaf7`。签名前后核对 55 项资源，最终签名证书与 v113 一致。

[v113 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/52255660788)对应提交 `d77423e`。Android 15 断网模拟器从 v94 更新到 v113。9 项测试通过，更新前后原训练报告一致。组间复盘用样片录制，确认 3 次后回到取景页，原视频流仍在，「录下一组」可用。刷新后完成训练，报告保留一组、3 次和一段录像。模拟器用临时签名，真机更新仍待实测。

v113 本机内测 APK 的 SHA-256 为 `0d79db7cc00d641eb8f8a64a6239288fd53dd801fbd50f6895c8cca7f024cac4`。签名前后均已核对 55 个内置资源，最终包与 v110 的签名证书一致。

[v110 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/51600677609)对应提交 `c37828d`。Android 15 断网模拟器从 v94 覆盖安装，8 项测试通过。单段录像通过开录复核后直接给出 3 次回位，确认保存后重开仍是 3 次。器械被遮挡时禁止开录，遮挡移开后恢复，连续两组不需要再标点。模拟器使用临时签名。本机已核对内测包 55 项资源及 v109、v110 的签名一致性，尚未实测真机覆盖。

v110 本机内测 APK 的 SHA-256 为 `aad77705139a8774db8c2f561d840bd28f0bc15daa8db8dfc162ea616c3d75ad`。

[v101 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/51079833672)对应 `d20887a`。Android 15 模拟器从 v94 原提交升级，报告、饮食、计划和录像保留，多段回放和拍照换位检查通过。v100 和 v101 内测包签名一致，尚未在实体机验证 v100 覆盖更新。v101 本机内测 APK 的 SHA-256 为 `a55d410cea8de70b9e7dfc714a6127a64b30370af01e097753b839142373eedf`。

在电脑上解压 APK，运行 `python web/tests/android_lock_voice.py <解压目录下的assets路径>`。脚本使用包内模型和模拟的耳机消息接收端，验证换位后停止播报指令、持续录像和停录后再确认。使用 `python web/tests/photo_displacement.py` 检查网页源码里的左右换位，需通过 `FITNESS_POSE_ASSET_DIR` 指定本机模型目录。仅测试样片，不衡量蓝牙延迟和真人身份识别率。

[v100 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/51075191577)使用提交 `0f265f7` 的原版 v94 和提交 `0568033` 的 v100。两个包在云端使用同一个临时证书，Android 15 模拟器离线保存实拍样片的三次深蹲结果后执行覆盖安装。核对整份训练记录摘要、计划、饮食、录像字节及解码播放，确认旧包名应用保留。另用四段重复素材和预设提示检查问题汇总、回放定位和保存练前提醒。模拟器未使用本机内测密钥。最终内测 APK 已另行核对签名与 v94 一致，尚无实体机升级记录。

v100 本机内测 APK 的 SHA-256 为 `342e10056ec06b13254814c375cf62ee9087244beec6511e689c2238d5225e5c`。解压已校验 APK 后，可用 `python web/tests/report_focus.py <解压目录下的assets路径>` 在电脑上检查两个宽度的回放、手改次数、删录像及提醒增删改。脚本需要 Python Playwright 和 Chromium。

[v94 测试记录](https://github.com/zhangxiaoshuai-herbin/fitness-ios/actions/runs/51024081326)对应 Android 15 模拟器。云端先安装旧包名的调试应用，再安装较低版本号的内测测试包。在内测包中记录训练、分析并保存录像，停止进程后用 `adb install -r` 更新。检查旧包路径、内测包版本、整个训练记录摘要、计划、饮食、录像字节和可解码画面。低版本测试包使用本次源代码，只模拟版本号变化。它不能证明 v92 或 v93 可以原地升级，也不覆盖未来数据库结构变化。

`python web/tests/legacy_webm.py <已验证APK路径>` 在电脑 Chromium 中使用 APK 内置资源重新分析一段旧版 WebM 样片。需安装 Python Playwright 及 Chromium。该检查覆盖导入、预览、确认、保存和刷新，未调用真机 Android 文件选择器。
