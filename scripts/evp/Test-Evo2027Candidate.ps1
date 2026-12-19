param(
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-f]{40}$')][string]$TargetSha,
    [string]$Repo=(Join-Path $HOME 'Desktop\Zenith IT\Evolua\evolua-private-core'),
    [switch]$BuildQa,
    [switch]$PrivateQa
)
$ErrorActionPreference='Stop'
$branch='feat/evp-private-core'
$root=Split-Path $Repo -Parent
$evidence=Join-Path $root ('_evidence\evo2027-01b-candidate-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
if($PrivateQa -and !$BuildQa){throw 'PRIVATE_QA_REQUIRES_BUILD'}
$stage='PREFLIGHT'
$hostGate='NOT_RUN'
$apkGate='NOT_RUN'
$apkHash=''
$qaPackage=if($PrivateQa){'br.com.zenithit.evpqa.evolua_private'}else{'br.com.zenithit.evpqa.evolua_01b'}
$qaGate='OFF'
function GitChecked([string[]]$ArgsList) {
    $result=& git -C $Repo @ArgsList
    if($LASTEXITCODE -ne 0){throw "GIT_FAILED:$($ArgsList[0])"}
    return $result
}
function NativeLog([string]$Exe,[string[]]$ArgsList,[string]$Log) {
    $old=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        & $Exe @ArgsList 2>&1 | ForEach-Object {"$_"} | Tee-Object -FilePath (Join-Path $evidence $Log) | Out-Host
        $rc=$LASTEXITCODE
    } finally {$ErrorActionPreference=$old}
    if($rc -ne 0){throw "COMMAND_FAILED:$($ArgsList[0]);EXIT=$rc;LOG=$Log"}
}
function NormalizedText([string]$Path) {
    return [IO.File]::ReadAllText($Path).Replace([string]([char]13)+[char]10,[string][char]10)
}
function ReplaceExact([string]$Text,[string]$From,[string]$To) {
    if([regex]::Matches($Text,[regex]::Escape($From)).Count -ne 1){throw 'QA_TRANSFORM_PRECONDITION'}
    return $Text.Replace($From,$To)
}
try {
    if((GitChecked @('remote','get-url','origin')) -notmatch '^(https://github\.com/|git@github\.com:)allandesenv/evolua-frontend(\.git)?$'){throw 'WRONG_ORIGIN'}
    if(@(GitChecked @('status','--porcelain=v1','--untracked-files=all')).Count){throw 'DIRTY_REPO'}
    New-Item -ItemType Directory -Path $evidence | Out-Null
    $stage='FETCH_PIN'
    GitChecked @('fetch','origin',"refs/heads/$branch") | Out-Host
    if((GitChecked @('rev-parse','FETCH_HEAD')) -ne $TargetSha){throw 'REMOTE_HEAD_MISMATCH'}
    $executorBlob=GitChecked @('rev-parse',($TargetSha+':scripts/evp/Test-Evo2027Candidate.ps1'))
    if((GitChecked @('hash-object','--no-filters',$PSCommandPath)) -ne $executorBlob){throw 'EXECUTOR_INTEGRITY_FAILED'}
    Write-Host 'EXECUTOR_INTEGRITY=PASS'
    $scratch=Join-Path $evidence 'source'
    GitChecked @('worktree','add','--detach',$scratch,$TargetSha) | Out-Host
    if((@(& git -C $scratch rev-parse HEAD) -join '') -ne $TargetSha -or $LASTEXITCODE -ne 0){throw 'SOURCE_PIN_MISMATCH'}
    $stage='FEATURE_GATES'
    $provider=Join-Path $scratch 'lib\features\auth\application\private_identity_provider.dart'
    $gradle=Join-Path $scratch 'android\app\build.gradle.kts'
    if((Get-Content -LiteralPath $provider -Raw) -notmatch 'const privateIdentityEnabled = false;'){throw 'DART_GATE_NOT_OFF'}
    if((Get-Content -LiteralPath $gradle -Raw) -notmatch 'buildConfigField\("boolean", "EVP_PRIVATE_CORE_ENABLED", "false"\)'){throw 'NATIVE_GATE_NOT_OFF'}
    $lock=Join-Path $scratch 'pubspec.lock'
    $lockedText=NormalizedText $lock
    Push-Location -LiteralPath $scratch
    try {
        $stage='TOOLCHAIN'
        NativeLog 'flutter' @('--version') 'flutter-version.log'
        if(!(Select-String -LiteralPath (Join-Path $evidence 'flutter-version.log') -Pattern 'Flutter 3\.38\.5\b')){throw 'FLUTTER_VERSION_MISMATCH'}
        $stage='PUB_GET'
        NativeLog 'flutter' @('pub','get','--offline','--enforce-lockfile') 'pub-get.log'
        if((NormalizedText $lock) -cne $lockedText){throw 'LOCK_CHANGED'}
        $stage='ANALYZE'
        NativeLog 'flutter' @('analyze','--no-pub','lib/core/private_core','lib/features/auth','lib/features/emotional/application/private_emotional_provider.dart','lib/features/emotional/presentation/private_emotional_panel.dart','lib/main_private_qa.dart','lib/core/network/authenticated_dio_provider.dart','test/evp','test/auth') 'analyze.log'
        $stage='TEST'
        NativeLog 'flutter' @('test','--no-pub','--reporter=expanded','test/evp','test/auth') 'test.log'
        $hostGate='PASS'
        @("HEAD=$TargetSha",'HOST=PASS','FEATURE_GATE=OFF','APK=NOT_RUN') | Set-Content -LiteralPath (Join-Path $evidence 'HOST_CHECKPOINT.txt')
        if($BuildQa){
            $stage='QA_PREFLIGHT'
            $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($scratch))
            if($drive.AvailableFreeSpace -lt 12GB){throw 'INSUFFICIENT_DISK_12GIB'}
            if(@(Get-CimInstance Win32_Process | Where-Object {($_.Name -in @('java.exe','javaw.exe')) -and $_.CommandLine -match 'org\.gradle\.wrapper\.GradleWrapperMain'}).Count){throw 'GRADLE_ALREADY_RUNNING'}
            if(Test-Path -LiteralPath (Join-Path $scratch 'android\key.properties')){throw 'UNEXPECTED_SIGNING_FILE'}
            $stage='QA_ISOLATION'
            $content=(Get-Content -LiteralPath $gradle -Raw).Replace([string]([char]13)+[char]10,[string][char]10)
            $signingBlock=@'
    signingConfigs {
        create("release") {
            val storeFilePath = keystoreProperties["storeFile"] as String?
            if (storeFilePath.isNullOrBlank()) {
                throw GradleException(
                    "Release signing requires android/key.properties with storeFile configured."
                )
            }
            storeFile = rootProject.file(storeFilePath)
            storePassword = keystoreProperties["storePassword"] as String?
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
        }
    }
'@
            $signingBlock=$signingBlock.Replace([string]([char]13)+[char]10,[string][char]10)
            $content=ReplaceExact $content $signingBlock '// QA only: production signing omitted.'
            $content=ReplaceExact $content '            signingConfig = signingConfigs.getByName("release")' '            // QA only: no release signing.'
            $content=ReplaceExact $content 'applicationId = "br.com.zenithit.evolua"' ('applicationId = "'+$qaPackage+'"')
            $target='lib/main.dart'
            if($PrivateQa){
                $content=ReplaceExact $content 'buildConfigField("boolean", "EVP_PRIVATE_CORE_ENABLED", "false")' 'buildConfigField("boolean", "EVP_PRIVATE_CORE_ENABLED", "true")'
                $dart=ReplaceExact (NormalizedText $provider) 'const privateIdentityEnabled = false;' 'const privateIdentityEnabled = true;'
                [IO.File]::WriteAllText($provider,$dart,[Text.UTF8Encoding]::new($false))
                $target='lib/main_private_qa.dart'
                $stage='QA_ENABLED_REGRESSION'
                NativeLog 'flutter' @('test','--no-pub','--reporter=expanded','test/evp/private_auth_graph_test.dart') 'qa-enabled-regression.log'
                $qaGate='QA_ONLY_ON'
            }
            [IO.File]::WriteAllText($gradle,$content,[Text.UTF8Encoding]::new($false))
            & git diff -- android/app/build.gradle.kts | Set-Content -LiteralPath (Join-Path $evidence 'qa-gradle.diff')
            if($LASTEXITCODE -ne 0){throw 'QA_DIFF_FAILED'}
            $stage='QA_ANDROID_COMPILE'
            NativeLog 'flutter' @('build','apk','--debug','--no-pub','--target-platform=android-arm64',('--target='+$target),'--dart-define=EVOLUA_API_BASE_URL=http://127.0.0.1:8080','--dart-define=EVOLUA_ADMOB_USE_TEST_ADS=true','--dart-define=EVOLUA_APP_UPDATE_CHECK_ENABLED=false') 'android-build.log'
            $apk=Join-Path $scratch 'build\app\outputs\flutter-apk\app-debug.apk'
            if(!(Test-Path -LiteralPath $apk -PathType Leaf)){throw 'APK_MISSING'}
            if((NormalizedText $lock) -cne $lockedText){throw 'LOCK_CHANGED_DURING_BUILD'}
            $stage='QA_PACKAGE'
            $sdk=if($env:ANDROID_HOME){$env:ANDROID_HOME}elseif($env:ANDROID_SDK_ROOT){$env:ANDROID_SDK_ROOT}else{Join-Path $env:LOCALAPPDATA 'Android\sdk'}
            $aapt=Get-ChildItem -LiteralPath (Join-Path $sdk 'build-tools') -Recurse -File -Filter 'aapt.exe' | Sort-Object FullName -Descending | Select-Object -First 1
            if(!$aapt){throw 'AAPT_NOT_FOUND'}
            NativeLog $aapt.FullName @('dump','badging',$apk) 'apk-badging.log'
            if(!(Select-String -LiteralPath (Join-Path $evidence 'apk-badging.log') -SimpleMatch ("package: name='"+$qaPackage+"'"))){throw 'QA_PACKAGE_MISMATCH'}
            $apkHash=(Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
            $apkGate='PASS'
            Write-Host "APK=$apk"
        }
    } finally {Pop-Location}
    if(@(GitChecked @('status','--porcelain=v1','--untracked-files=all')).Count){throw 'ORIGINAL_REPO_CHANGED'}
    $verdict=if($BuildQa){'PASS_EVO2027_01B_QA_BUILD'}else{'PASS_EVO2027_01B_HOST'}
    $receipt="VERDICT=$verdict;HEAD=$TargetSha;HOST=$hostGate;APK=$apkGate;APK_SHA256=$apkHash;FEATURE_GATE=$qaGate;DEVICE=NOT_RUN;RELEASE=NO_GO;PRODUCTION=UNCHANGED;EVIDENCE=$evidence"
    $receipt | Tee-Object -FilePath (Join-Path $evidence 'RESULTADO.txt')
} catch {
    $receipt="VERDICT=NO_GO_EVO2027_01B_CANDIDATE;STAGE=$stage;ERROR=$($_.Exception.Message);HEAD=$TargetSha;HOST=$hostGate;APK=$apkGate;RELEASE=NO_GO;PRODUCTION=UNCHANGED;EVIDENCE=$evidence"
    if(Test-Path -LiteralPath $evidence){$receipt | Tee-Object -FilePath (Join-Path $evidence 'RESULTADO.txt')}else{Write-Host $receipt}
    throw
}
