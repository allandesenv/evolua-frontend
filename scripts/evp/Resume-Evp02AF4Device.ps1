param([Parameter(Mandatory=$true)][string]$TargetSha,[string]$Root=(Join-Path $HOME 'Desktop\Zenith IT\Evolua'))
$ErrorActionPreference='Stop'
$stage='PREFLIGHT'
$repo=Join-Path $Root 'evolua-private-core'
$base='edc4c91f9b3459539b10d38dc80a942d682c30cb'
$failedHead='5178c4f14a91bf35b2c42873cc07209cb14616e7'
$buildHead='b64a90ae1a768fba2e5917be69155f111f96cdf4'
$branch='feat/evp-private-core'
$previous=Join-Path $Root '_evidence\evp02a-f4-20261128-002432-976'
$built=Join-Path $Root '_evidence\evp02a-f4-r1-20261129-110800-082'
$evidence=Join-Path $Root ('_evidence\evp02a-f4-r2-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$expectedApk='53BBFDCCC93526FEA95E892D46226142E9C6481F9E5D4C330445873AB6F5E310'
$probe=Join-Path $previous 'evp_store_probe'
$paths=@('scripts/evp/Resume-Evp02AF4Device.ps1','docs/engineering/EVP-02A_F4_R2_PREBUILT_DEVICE.md','docs/engineering/EVP_CONTINUITY_WORKFLOW.md')
function GitChecked([string[]]$ArgsList) {
    $result=& git -C $repo @ArgsList
    if($LASTEXITCODE -ne 0){throw "Git failed: $($ArgsList[0]) EXITCODE=$LASTEXITCODE"}
    return $result
}
function Clean {
    if(@(GitChecked @('status','--porcelain=v1','--untracked-files=all')).Count){throw 'Worktree not clean'}
}
function SameFile([string]$A,[string]$B) {
    if(!(Test-Path -LiteralPath $A -PathType Leaf) -or !(Test-Path -LiteralPath $B -PathType Leaf)){throw 'Required preserved file missing'}
    if((Get-FileHash -LiteralPath $A -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $B -Algorithm SHA256).Hash){throw "Preserved file differs: $A"}
}
function FlutterChecked([string[]]$ArgsList,[string]$Log) {
    $old=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        & flutter @ArgsList 2>&1 | ForEach-Object {"$_"} | Tee-Object -FilePath (Join-Path $evidence $Log) | Out-Host
        $rc=$LASTEXITCODE
    } finally {$ErrorActionPreference=$old}
    if($rc -ne 0){
        $logPath=Join-Path $evidence $Log
        if(Test-Path -LiteralPath $logPath){
            Write-Host 'ROOT_DIAGNOSTICS_BEGIN'
            $matchesFound=@(Select-String -LiteralPath $logPath -Pattern '^\s*(e:|error:|Error:|FAILURE:|Caused by:|Exception:|\* What went wrong:|Execution failed for task|>\s+A failure occurred|>\s+Compilation error|.*Unresolved reference|.*No space left|.*Could not resolve)' -Context 0,2 | Select-Object -First 30)
            if($matchesFound.Count){$matchesFound | ForEach-Object {$_.ToString()} | Out-Host}
            else{Get-Content -LiteralPath $logPath -Tail 50 | Out-Host}
            Write-Host 'ROOT_DIAGNOSTICS_END'
        }
        throw "Flutter failed: $($ArgsList[0]) EXITCODE=$rc"
    }
}
try {
    if($TargetSha -notmatch '^[0-9a-f]{40}$'){throw 'Full target SHA required'}
    if(!(Test-Path -LiteralPath $repo -PathType Container)){throw 'Missing feature worktree'}
    if((GitChecked @('branch','--show-current')) -ne $branch){throw 'Wrong branch'}
    if((GitChecked @('remote','get-url','origin')) -notmatch '^(https://github\.com/|git@github\.com:)allandesenv/evolua-frontend(\.git)?$'){throw 'Wrong origin'}
    Clean
    Get-Command flutter -ErrorAction Stop | Out-Null
    $before=GitChecked @('rev-parse','HEAD')
    if($before -ne $buildHead -and $before -ne $TargetSha){throw 'Unexpected local HEAD'}
    New-Item -ItemType Directory -Path $evidence -Force | Out-Null
    $stage='FETCH_AND_ALLOWLIST'
    GitChecked @('fetch','origin',"refs/heads/$branch") | Out-Host
    if((GitChecked @('rev-parse','FETCH_HEAD')) -ne $TargetSha){throw 'Remote HEAD differs from target'}
    if((GitChecked @('rev-parse',($TargetSha+'^'))) -ne $buildHead){throw 'Unexpected target parent'}
    if(@(Compare-Object @($paths|Sort-Object) @(GitChecked @('diff','--name-only',$buildHead,$TargetSha)|Sort-Object)).Count){throw 'Allowlist mismatch'}
    if($before -ne $TargetSha){GitChecked @('merge','--ff-only',$TargetSha) | Out-Host}
    if((GitChecked @('rev-parse','HEAD')) -ne $TargetSha){throw 'Sync mismatch'}
    Clean
    $stage='F3_GREEN_EVIDENCE'
    $prior=Join-Path $Root '_evidence\evp02a-f3-r2-20261128-001022-882\RESULTADO.txt'
    $receipt=@(Get-Content -LiteralPath $prior)
    foreach($marker in @('VERDICT=PASS_EVP02A_F3_ARTIFACT_GATE',"HEAD=$base",'OFFLINE_GRAPH=PASS_ARM64_SCOPED','AAR_SHA256=1E57857ADFD29E2F5DDB4686E1E5EC6659920220D4BF182FDB5EF085B5577100')){
        if($receipt -notcontains $marker){throw "F3 evidence missing: $marker"}
    }
    $gradleHome=if($env:GRADLE_USER_HOME){$env:GRADLE_USER_HOME}else{Join-Path $HOME '.gradle'}
    $aars=@(Get-ChildItem -LiteralPath (Join-Path $gradleHome 'caches\modules-2\files-2.1\net.zetetic\sqlcipher-android\4.20.0') -Recurse -File -Filter 'sqlcipher-android-4.20.0.aar')
    if($aars.Count -ne 1 -or (Get-FileHash -LiteralPath $aars[0].FullName -Algorithm SHA256).Hash -ne '1E57857ADFD29E2F5DDB4686E1E5EC6659920220D4BF182FDB5EF085B5577100'){throw 'Approved AAR identity mismatch'}
    $stage='REUSE_F4_PREPARATION'
    $oldReceipt=@(Get-Content -LiteralPath (Join-Path $previous 'RESULTADO.txt'))
    if($oldReceipt -notcontains 'ETAPA=PROBE_APK_BUILD' -or $oldReceipt -notcontains 'ERRO=Flutter failed: build EXITCODE=1'){throw 'Original F4 receipt mismatch'}
    $oldBuild=Join-Path $previous 'probe-build.log'
    if(!(Select-String -LiteralPath $oldBuild -Pattern "PrivateStoreChannel\.kt:123:28 Unresolved reference 'setVersion'")){throw 'Original Kotlin diagnostic missing'}
    $hostTest=Join-Path $previous 'host-test.log'
    $hostAnalyze=Join-Path $previous 'host-analyze.log'
    $probeAnalyze=Join-Path $previous 'profile-analyze.log'
    if(!(Select-String -LiteralPath $hostTest -Pattern '\+5:\s*All tests passed!')){throw 'Host five-test PASS missing'}
    foreach($logPath in @($hostAnalyze,$probeAnalyze)){if(!(Select-String -LiteralPath $logPath -SimpleMatch 'No issues found!')){throw 'Prior analyzer PASS missing'}}
    $hostTestHash=(Get-FileHash -LiteralPath $hostTest -Algorithm SHA256).Hash
    $hostAnalyzeHash=(Get-FileHash -LiteralPath $hostAnalyze -Algorithm SHA256).Hash
    $probeAnalyzeHash=(Get-FileHash -LiteralPath $probeAnalyze -Algorithm SHA256).Hash
    $oldBuildHash=(Get-FileHash -LiteralPath $oldBuild -Algorithm SHA256).Hash
    $templates=Join-Path $repo 'tools\evp\store_probe'
    $gradle=Join-Path $probe 'android\app\build.gradle.kts'
    if(!(Select-String -LiteralPath $gradle -Pattern 'applicationId\s*=\s*"br\.com\.zenithit\.evpqa\.evp_store_probe"')){throw 'Unexpected probe application ID'}
    $gradleText=Get-Content -LiteralPath $gradle -Raw
    if($gradleText -notmatch 'implementation\("net\.zetetic:sqlcipher-android:4\.20\.0"\)' -or $gradleText -notmatch 'strictly\("4\.20\.0"\)' -or $gradleText -notmatch 'implementation\("androidx\.sqlite:sqlite:2\.7\.0"\)'){throw 'Probe dependency declaration changed'}
    $main=Join-Path $probe 'android\app\src\main\kotlin\br\com\zenithit\evpqa\evp_store_probe\MainActivity.kt'
    SameFile (Join-Path $templates 'MainActivity.kt.txt') $main
    SameFile (Join-Path $templates 'pubspec.yaml.txt') (Join-Path $probe 'pubspec.yaml')
    SameFile (Join-Path $templates 'native_test.dart.txt') (Join-Path $probe 'integration_test\native_test.dart')
    SameFile (Join-Path $repo 'tools\evp\sqlcipher_probe\driver.dart.txt') (Join-Path $probe 'test_driver\integration_test.dart')
    foreach($name in @('private_store.dart','private_key_envelope.dart')){
        SameFile (Join-Path $repo ('lib\core\private_core\'+$name)) (Join-Path $probe ('lib\'+$name))
    }
    $lock=Join-Path $probe 'pubspec.lock'
    SameFile (Join-Path $previous 'probe-pubspec.lock') $lock
    $manifest=Join-Path $probe 'android\app\src\main\AndroidManifest.xml'
    [xml]$xml=Get-Content -LiteralPath $manifest -Raw
    if($xml.SelectSingleNode('/manifest/application').GetAttribute('allowBackup','http://schemas.android.com/apk/res/android') -ne 'false'){throw 'Probe backup protection changed'}
    $stage='REUSE_F4_R1_BUILD'
    $nativeRelative='android/app/src/main/kotlin/com/example/evolua_frontend/PrivateStoreChannel.kt'
    SameFile (Join-Path $repo $nativeRelative) (Join-Path $probe $nativeRelative)
    $checkpoint=Join-Path $built 'BUILD_CHECKPOINT.txt'
    $checkpointLines=@(Get-Content -LiteralPath $checkpoint)
    foreach($marker in @("HEAD=$buildHead","APK_SHA256=$expectedApk",'BUILD=PASS','HOST_TESTS=GREEN_REUSED_5_OF_5','HOST_ANALYZE=GREEN_REUSED','PROBE_ANALYZE=GREEN_REUSED')){
        if($checkpointLines -notcontains $marker){throw "R1 checkpoint missing: $marker"}
    }
    $r1Receipt=@(Get-Content -LiteralPath (Join-Path $built 'RESULTADO.txt'))
    if($r1Receipt -notcontains 'ETAPA=PROBE_PREBUILT_DEVICE_TEST' -or $r1Receipt -notcontains 'ERRO=Flutter failed: drive EXITCODE=1'){throw 'R1 device receipt mismatch'}
    if(!(Select-String -LiteralPath (Join-Path $built 'probe-drive.log') -SimpleMatch 'No supported devices found with name or id matching')){throw 'R1 device disappearance diagnostic missing'}
    $r1BuildLog=Join-Path $built 'probe-build.log'
    if(!(Select-String -LiteralPath $r1BuildLog -Pattern 'Built build[\\/]app[\\/]outputs[\\/]flutter-apk[\\/]app-profile\.apk')){throw 'R1 build success marker missing'}
    $checkpointHash=(Get-FileHash -LiteralPath $checkpoint -Algorithm SHA256).Hash
    $r1BuildHash=(Get-FileHash -LiteralPath $r1BuildLog -Algorithm SHA256).Hash
    $apk=Join-Path $probe 'build\app\outputs\flutter-apk\app-profile.apk'
    $apkHash=(Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
    if($apkHash -ne $expectedApk){throw 'Preserved APK hash mismatch; no build attempted'}
    $secondsLine=@($checkpointLines | Where-Object {$_ -match '^BUILD_SECONDS=[0-9]+[.,][0-9]+$'})
    if($secondsLine.Count -ne 1){throw 'Original build duration missing'}
    Write-Host 'HOST_TESTS=GREEN_REUSED_5_OF_5'
    Write-Host 'HOST_ANALYZE=GREEN_REUSED'
    Write-Host 'PROBE_ANALYZE=GREEN_REUSED'
    Write-Host 'BUILD=GREEN_REUSED'
    Write-Host "APK_SHA256=$apkHash"
    Write-Host 'APK_IDENTITY=PASS'
    $stage='ANDROID_DEVICE_REDISCOVERY'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $device=$null
    while($watch.Elapsed.TotalSeconds -lt 90){
        $raw=& flutter devices --machine
        if($LASTEXITCODE -ne 0){throw 'flutter devices failed'}
        $devices=@(($raw -join [Environment]::NewLine | ConvertFrom-Json) | Where-Object {$_.targetPlatform -eq 'android-arm64' -and $_.emulator -eq $false -and $_.isSupported -ne $false})
        if($devices.Count -gt 1){throw 'Connect exactly one supported physical ARM64 Android device'}
        if($devices.Count -eq 1){
            $device=$devices[0].id
            Write-Host "DEVICE_NAME=$($devices[0].name)"
            break
        }
        Write-Host 'DEVICE_WAIT=Connect and unlock Android; authorize USB debugging'
        Start-Sleep -Seconds 5
    }
    if(!$device){throw 'No supported physical ARM64 device after bounded discovery; reconnect USB and authorize debugging, then rerun device-only executor'}
    Write-Host 'DEVICE_REDISCOVERY=PASS'
    Push-Location -LiteralPath $probe
    try {
        $stage='PROBE_PREBUILT_DEVICE_TEST'
        Write-Host "ETAPA=$stage"
        FlutterChecked @('drive','--profile','--no-pub','--driver=test_driver/integration_test.dart','--target=integration_test/native_test.dart',("--use-application-binary="+$apk),'-d',$device,'--timeout=600') 'probe-drive.log'
        if((Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash -ne $apkHash){throw 'APK changed during device execution'}
        $log=Join-Path $evidence 'probe-drive.log'
        if(!(Select-String -LiteralPath $log -SimpleMatch 'EVP_F4_NATIVE_CHECKS=PASS')){throw 'Native completion marker missing; inspect drive log'}
        if(!(Select-String -LiteralPath $log -SimpleMatch 'All tests passed')){throw 'Driver success marker missing; inspect drive log'}
        $metrics=@(Select-String -LiteralPath $log -Pattern 'EVP_F4_[A-Z0-9_]+=[^ ]+' -AllMatches | ForEach-Object {$_.Matches.Value})
    } finally {Pop-Location}
    Clean
    $result=@('VERDICT=PASS_EVP02A_F4_ISOLATED_PRIVATE_STORE',"HEAD=$TargetSha",'S1=GREEN_REUSED','S2A=GREEN_REUSED','S2B=GREEN_REUSED','S3A=GREEN_REUSED','S3B=GREEN_REUSED','F1=GREEN_REUSED','F2=GREEN_REUSED','F3=GREEN_REUSED','HOST_TESTS=GREEN_REUSED_5_OF_5','HOST_ANALYZE=GREEN_REUSED','PROBE_ANALYZE=GREEN_REUSED','PROBE_PREPARATION=GREEN_REUSED',"HOST_TEST_LOG_SHA256=$hostTestHash","HOST_ANALYZE_LOG_SHA256=$hostAnalyzeHash","PROBE_ANALYZE_LOG_SHA256=$probeAnalyzeHash","ORIGINAL_BUILD_LOG_SHA256=$oldBuildHash",'FEATURE_GATE=OFF','MODE=PROFILE_ARM64',"ARTIFACT_HEAD=$buildHead",'BUILD=GREEN_REUSED','BUILD_EXECUTED=NO','APK_IDENTITY=PASS','DEVICE_REDISCOVERY=PASS',"BUILD_CHECKPOINT_SHA256=$checkpointHash","R1_BUILD_LOG_SHA256=$r1BuildHash","APK_SHA256=$apkHash",$secondsLine[0],'PRODUCTION_BUILD=NOT_RUN','PRODUCTION=UNCHANGED','RELEASE=NO_GO')+$metrics
    $result | Set-Content -LiteralPath (Join-Path $evidence 'RESULTADO.txt') -Encoding UTF8
    $result | Out-Host
    Write-Host "RESULTADO=$evidence\RESULTADO.txt"
} catch {
    $result=@('VERDICT=NO_GO',"ETAPA=$stage","ERRO=$($_.Exception.Message)","LINHA=$($_.InvocationInfo.ScriptLineNumber)",'NEXT=Send output and relevant sanitized log; preserve evidence and do not reset/clean/retry blindly')
    if(Test-Path -LiteralPath $evidence){$result | Set-Content -LiteralPath (Join-Path $evidence 'RESULTADO.txt') -Encoding UTF8}
    $result | Out-Host
    if(Test-Path -LiteralPath $evidence){Write-Host "RESULTADO=$evidence\RESULTADO.txt"}
    throw
}
