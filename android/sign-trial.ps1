#requires -Version 7.2
# This key is exclusively for cn.fitcalendar.training.trial. Never use for the store.
[CmdletBinding(DefaultParameterSetName='Sign')]
param(
    [Parameter(Mandatory,ParameterSetName='Create')][switch]$Initialize,
    [Parameter(Mandatory,ParameterSetName='Sign')][string]$UnsignedApk,
    [Parameter(Mandatory,ParameterSetName='Sign')][string]$OutputApk,
    [Parameter(Mandatory,ParameterSetName='Sign')][string]$BuildTools,
    [Parameter(Mandatory,ParameterSetName='Sign')][ValidateRange(1,2100000000)][int]$Version,
    [Parameter(Mandatory,ParameterSetName='Sign')][ValidatePattern('^[0-9a-fA-F]{64}$')][string]$ExpectedSha256,
    [string]$JavaHome=$env:JAVA_HOME
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
if (-not $IsWindows -or -not $JavaHome) { throw 'Use Windows with Java 17 or later.' }
$java=Join-Path $JavaHome 'bin/java.exe'
$keytool=Join-Path $JavaHome 'bin/keytool.exe'
$vault=Join-Path $env:LOCALAPPDATA 'FitCalendar/AndroidTrial'
$key=Join-Path $vault 'trial.p12'
$wrapped=Join-Path $vault 'pass.dpapi'
$pin=Join-Path $vault 'signer.sha256'
$owner=[Security.Principal.WindowsIdentity]::GetCurrent().User

function Invoke-CalendarKeyTool([string]$Program,[string[]]$Options,[string]$Secret) {
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$Program
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $info.RedirectStandardOutput=$true
    $info.RedirectStandardError=$true
    $info.Environment['CALENDAR_TRIAL_PASS']=$Secret
    foreach ($argValue in $Options) { $info.ArgumentList.Add($argValue) }
    $process=[Diagnostics.Process]::Start($info)
    try {
        $stdout=$process.StandardOutput.ReadToEndAsync()
        $stderr=$process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) {
            throw "Android signing tool failed ($($process.ExitCode)). Check the keystore and the Java/SDK paths."
        }
        return $stdout.Result
    } finally {
        $process.Dispose()
        $info.Environment.Remove('CALENDAR_TRIAL_PASS') | Out-Null
    }
}

if ($Initialize) {
    if (Test-Path -LiteralPath $vault) { throw 'Signing folder already exists. Never replace it to fix a signing error.' }
    if (-not (Test-Path -LiteralPath $keytool -PathType Leaf)) { throw 'keytool.exe is required.' }
    $parent=Split-Path -Parent $vault
    [void][IO.Directory]::CreateDirectory($parent)
    if ((Get-Item -LiteralPath $parent).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unexpected storage link.'}
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true,$false)
    $acl.SetOwner($owner)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $owner,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    [IO.FileSystemAclExtensions]::Create([IO.DirectoryInfo]::new($vault),$acl)
    $bytes=[Security.Cryptography.RandomNumberGenerator]::GetBytes(32)
    $sealed=[Security.Cryptography.ProtectedData]::Protect($bytes,$null,'CurrentUser')
    [IO.File]::WriteAllBytes($wrapped,$sealed)
    $password=[Convert]::ToBase64String($bytes)
    try {
        $options=@('-genkeypair','-alias','calendar-trial','-storetype','PKCS12','-keystore',$key,
            '-storepass:env','CALENDAR_TRIAL_PASS','-keypass:env','CALENDAR_TRIAL_PASS',
            '-keyalg','RSA','-keysize','3072','-validity','10950','-dname','CN=Fitness Calendar Internal Trial')
        [void](Invoke-CalendarKeyTool $keytool $options $password)
        $cert=Join-Path $vault 'public.cer'
        [void](Invoke-CalendarKeyTool $keytool @('-exportcert','-alias','calendar-trial','-storetype','PKCS12',
            '-keystore',$key,'-storepass:env','CALENDAR_TRIAL_PASS','-file',$cert) $password)
        $fingerprint=(Get-FileHash -LiteralPath $cert -Algorithm SHA256).Hash
        [IO.File]::WriteAllText($pin,$fingerprint)
        Write-Output "New trial certificate SHA256 $fingerprint"
    } finally { [Array]::Clear($bytes); $password=$null }
    return
}

foreach ($file in @($key,$wrapped,$pin)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {throw 'Existing Windows trial signing identity required. Do not regenerate it for an update.'}
}
$source=(Resolve-Path -LiteralPath $UnsignedApk).Path
$output=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputApk)
if ([IO.Path]::GetExtension($output) -ne '.apk' -or (Test-Path -LiteralPath $output)) {throw 'Specify a new .apk file.'}
$toolsPath=(Resolve-Path -LiteralPath $BuildTools).Path
$aapt=Join-Path $toolsPath 'aapt.exe'
$align=Join-Path $toolsPath 'zipalign.exe'
$signer=Join-Path $toolsPath 'lib/apksigner.jar'
$fingerprint=[IO.File]::ReadAllText($pin).Trim()
if ($fingerprint -notmatch '^[a-fA-F0-9]{64}$') {throw 'Invalid certificate pin.'}
# Invoke SDK tools on a private copy with an ASCII name. Some Windows
# builds of aapt cannot open a non-ASCII file name. Check the same copy we sign.
$stage=Join-Path $vault ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$unsigned=Join-Path $stage 'input.apk'
$pending=Join-Path $stage 'trial.apk'
$temporary=Join-Path (Split-Path -Parent $output) ([guid]::NewGuid().ToString('N')+'.apk')
$bytes=$null
Push-Location -LiteralPath $stage
try {
    [IO.File]::Copy($source,$unsigned)
    if ((Get-FileHash -LiteralPath $unsigned -Algorithm SHA256).Hash -ne $ExpectedSha256) {throw 'Unexpected source digest.'}
    $meta=& $aapt dump badging input.apk
    if ($LASTEXITCODE -ne 0) {throw 'Cannot read the APK manifest.'}
    if ($meta[0] -notmatch "^package: name='cn\.fitcalendar\.training\.trial' versionCode='$Version' " -or
        ($meta -match '^application-debuggable') -or $meta[0].Contains('upgrade-fixture')) {
        throw 'Only the selected non-debug trial application can be signed.'
    }
    & $align -c -P 16 4 input.apk
    if ($LASTEXITCODE -ne 0) {throw 'Bad APK alignment.'}
    $bytes=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($wrapped),$null,'CurrentUser')
    $options=@('-jar',$signer,'sign','--ks',$key,'--ks-type','PKCS12','--ks-key-alias','calendar-trial',
        '--ks-pass','env:CALENDAR_TRIAL_PASS','--v4-signing-enabled','false','--out',$pending,$unsigned)
    [void](Invoke-CalendarKeyTool $java $options ([Convert]::ToBase64String($bytes)))
    $verification=& $java -jar $signer verify --verbose --print-certs $pending
    if ($LASTEXITCODE -ne 0 -or -not ($verification -match "^Signer #1 certificate SHA-256 digest: $fingerprint$") -or
        -not ($verification -match '^Number of signers: 1$')) {throw 'Signature check failed.'}
    & $align -c -P 16 4 trial.apk
    if ($LASTEXITCODE -ne 0) {throw 'Bad signed APK alignment.'}
    [IO.File]::Copy($pending,$temporary)
    if ((Get-FileHash -LiteralPath $pending).Hash -ne (Get-FileHash -LiteralPath $temporary).Hash) {throw 'Bad output copy.'}
    [IO.File]::Move($temporary,$output)
    Write-Output "Verified trial $Version with SHA256 certificate $fingerprint"
    Get-FileHash -LiteralPath $output -Algorithm SHA256
} finally {
    Pop-Location
    if ($null -ne $bytes) { [Array]::Clear($bytes) }
    foreach ($item in @($unsigned,$pending,$temporary)) {
        if (Test-Path -LiteralPath $item -PathType Leaf) {Remove-Item -LiteralPath $item}
    }
    [IO.Directory]::Delete($stage)
}
