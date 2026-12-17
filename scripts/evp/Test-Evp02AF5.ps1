param([Parameter(Mandatory=$true)][string]$TargetSha,[string]$Root=(Join-Path $HOME 'Desktop\Zenith IT\Evolua'))
$ErrorActionPreference='Stop'
$stage='PREFLIGHT'
$repo=Join-Path $Root 'evolua-private-core'
$base='bbc940ea82c6118bb11b59bf1b5e446c70303ea5'
$failedHead='b5aa559cbd358570e8a0fe8bc2edd099c5a427d0'
$branch='feat/evp-private-core'
$evidence=Join-Path $Root ('_evidence\evp02a-f5-r1-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$probe=Join-Path $evidence 'app_qa'
$paths=@('scripts/evp/Test-Evp02AF5.ps1','docs/engineering/EVP-02A_F5_R1_LOCK_IDENTITY.md','docs/engineering/EVP_CONTINUITY_WORKFLOW.md','docs/engineering/EVOLUA_2027_PRODUCT_GROWTH.md','docs/engineering/EVO2027_00_ENVIRONMENT.md')
function GitChecked([string[]]$ArgsList) {
    $result=& git -C $repo @ArgsList
    if($LASTEXITCODE -ne 0){throw "Git failed: $($ArgsList[0]) EXITCODE=$LASTEXITCODE"}
    return $result
}
function Clean {
    if(@(GitChecked @('status','--porcelain=v1','--untracked-files=all')).Count){throw 'Worktree not clean'}
}
function NativeLog([string]$Exe,[string[]]$ArgsList,[string]$Log) {
    $old=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        & $Exe @ArgsList 2>&1 | ForEach-Object {"$_"} | Tee-Object -FilePath (Join-Path $evidence $Log) | Out-Host
        $rc=$LASTEXITCODE
    } finally {$ErrorActionPreference=$old}
    if($rc -ne 0){
        Write-Host 'ROOT_DIAGNOSTICS_BEGIN'
        $logPath=Join-Path $evidence $Log
        $found=@(Select-String -LiteralPath $logPath -Pattern '^\s*(e:|error:|Error:|FAILURE:|Caused by:|Exception:|\* What went wrong:|Execution failed for task|.*Unresolved reference|.*No space left|.*Could not resolve)' -Context 0,2 | Select-Object -First 30)
        if($found.Count){$found | ForEach-Object {$_.ToString()} | Out-Host}
        else{Get-Content -LiteralPath $logPath -Tail 50 | Out-Host}
        Write-Host 'ROOT_DIAGNOSTICS_END'
        throw "Native command failed: $($ArgsList[0]) EXITCODE=$rc LOG=$Log"
    }
}
function ReplaceExact([string]$Text,[string]$From,[string]$To) {
    if([regex]::Matches($Text,[regex]::Escape($From)).Count -ne 1){throw 'QA configuration transformation precondition mismatch'}
    return $Text.Replace($From,$To)
}
function Assert-DiskCapacity {
    $gradleHome=if($env:GRADLE_USER_HOME){$env:GRADLE_USER_HOME}else{Join-Path $HOME '.gradle'}
    $pubHome=if($env:PUB_CACHE){$env:PUB_CACHE}else{Join-Path $env:LOCALAPPDATA 'Pub\Cache'}
    $sdkHome=if($env:ANDROID_HOME){$env:ANDROID_HOME}elseif($env:ANDROID_SDK_ROOT){$env:ANDROID_SDK_ROOT}else{Join-Path $env:LOCALAPPDATA 'Android\sdk'}
    $locations=@(
        @{Role='PROBE';Path=$probe;MinimumGiB=12}
        @{Role='TEMP';Path=[IO.Path]::GetTempPath();MinimumGiB=12}
        @{Role='GRADLE';Path=$gradleHome;MinimumGiB=12}
        @{Role='PUB';Path=$pubHome;MinimumGiB=4}
        @{Role='ANDROID_SDK';Path=$sdkHome;MinimumGiB=4}
    )
    $shortfalls=@()
    foreach($location in $locations) {
        $volume=[IO.Path]::GetPathRoot([IO.Path]::GetFullPath($location.Path))
        $drive=[IO.DriveInfo]::new($volume)
        if(!$drive.IsReady){throw "Drive not ready: $volume"}
        $free=$drive.AvailableFreeSpace
        $freeGiB=[math]::Round($free/1GB,2)
        $minBytes=$location.MinimumGiB*1GB
        $line="DISK_ROLE=$($location.Role) VOLUME=$volume FREE_GIB=$freeGiB MIN_GIB=$($location.MinimumGiB)"
        $line | Tee-Object -FilePath (Join-Path $evidence 'disk-preflight.log') -Append | Out-Host
        if($free -lt $minBytes){$shortfalls+=("$($location.Role): $volume $freeGiB GiB free")}
    }
    if($shortfalls.Count){throw ('Insufficient disk capacity: '+($shortfalls -join '; ')+'. Free space without deleting the probe or evidence; recommend 20 GiB on build volumes.')}
    Write-Host 'DISK_PREFLIGHT=PASS'
}
# Read exact bytes from Git without PowerShell native text conversion.
function ExportGitBlob([string]$Blob,[string]$Destination) {
    if($Blob -notmatch '^[0-9a-f]{40}$'){throw 'Invalid Git blob ID'}
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=(Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $info.Arguments="cat-file blob $Blob"
    $info.WorkingDirectory=$repo
    $info.UseShellExecute=$false
    $info.RedirectStandardOutput=$true
    $process=[Diagnostics.Process]::Start($info)
    try {
        $stream=[IO.File]::Open($Destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
        try {$process.StandardOutput.BaseStream.CopyTo($stream)} finally {$stream.Dispose()}
        $process.WaitForExit()
        if($process.ExitCode -ne 0){throw "git cat-file failed: $($process.ExitCode)"}
    } finally {$process.Dispose()}
    if((GitChecked @('hash-object','--no-filters',$Destination)) -ne $Blob){throw 'Raw exported Git blob mismatch'}
}
function NormalizedLock([string]$Path) {
    # Only allow CRLF/LF normalization; do not parse/reorder YAML or remove BOM.
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    return $utf8.GetString([IO.File]::ReadAllBytes($Path)).Replace("`r`n","`n")
}
function EntryHash($Entry) {
    $stream=$Entry.Open()
    $sha=[Security.Cryptography.SHA256]::Create()
    try {return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','')}
    finally {$sha.Dispose();$stream.Dispose()}
}
try {
    if($TargetSha -notmatch '^[0-9a-f]{40}$'){throw 'Full SHA required'}
    if((GitChecked @('branch','--show-current')) -ne $branch){throw 'Wrong branch'}
    if((GitChecked @('remote','get-url','origin')) -notmatch '^(https://github\.com/|git@github\.com:)allandesenv/evolua-frontend(\.git)?$'){throw 'Wrong origin'}
    Clean
    $before=GitChecked @('rev-parse','HEAD')
    if($before -notin @($failedHead,'01008859049ff1f51247d79956d8cfa7e585c0c8','3ee80b70d2775f7fb662f13274c6ed2dcfa0242d',$TargetSha)){throw 'Unexpected local HEAD'}
    New-Item -ItemType Directory -Path $evidence | Out-Null
    $stage='FETCH_AND_ALLOWLIST'
    GitChecked @('fetch','origin',"refs/heads/$branch") | Out-Host
    if((GitChecked @('rev-parse','FETCH_HEAD')) -ne $TargetSha -or (GitChecked @('rev-parse',($TargetSha+'^'))) -ne '3ee80b70d2775f7fb662f13274c6ed2dcfa0242d'){throw 'Unexpected remote HEAD or parent'}
    if(@(Compare-Object @($paths|Sort-Object) @(GitChecked @('diff','--name-only',$failedHead,$TargetSha)|Sort-Object)).Count){throw 'Allowlist mismatch'}
    if($before -ne $TargetSha){GitChecked @('merge','--ff-only',$TargetSha) | Out-Host}
    Clean
    $stage='F4_GREEN_EVIDENCE'
    $f4=Join-Path $Root '_evidence\evp02a-f4-r2-20261129-111626-941\RESULTADO.txt'
    $receipt=@(Get-Content -LiteralPath $f4)
    foreach($marker in @('VERDICT=PASS_EVP02A_F4_ISOLATED_PRIVATE_STORE',"HEAD=$base",'ARTIFACT_HEAD=b64a90ae1a768fba2e5917be69155f111f96cdf4','APK_SHA256=53BBFDCCC93526FEA95E892D46226142E9C6481F9E5D4C330445873AB6F5E310','EVP_F4_NATIVE_CHECKS=PASS','FEATURE_GATE=OFF')){
        if($receipt -notcontains $marker){throw "F4 receipt missing: $marker"}
    }
    $f4Hash=(Get-FileHash -LiteralPath $f4 -Algorithm SHA256).Hash
    $stage='PRIOR_F5_EVIDENCE'
    $oldEvidence=Join-Path $Root '_evidence\evp02a-f5-20261129-112815-263'
    $oldReceipt=@(Get-Content -LiteralPath (Join-Path $oldEvidence 'RESULTADO.txt'))
    if($oldReceipt -notcontains 'ETAPA=APP_QA_SNAPSHOT' -or $oldReceipt -notcontains 'ERRO=Snapshot lock differs from pinned Git blob'){throw 'Original F5 failure receipt mismatch'}
    $oldLock=Join-Path $oldEvidence 'app_qa\pubspec.lock'
    $oldLockBlob=GitChecked @('hash-object','--no-filters',$oldLock)
    $oldLockHash=(Get-FileHash -LiteralPath $oldLock -Algorithm SHA256).Hash
    Write-Host "ORIGINAL_SNAPSHOT_LOCK_BLOB=$oldLockBlob"
    Write-Host "ORIGINAL_SNAPSHOT_LOCK_SHA256=$oldLockHash"
    $stage='TOOLCHAIN_DISK'
    Get-Command flutter -ErrorAction Stop | Out-Null
    Assert-DiskCapacity
    NativeLog 'flutter' @('--version') 'flutter-version.log'
    if(!(Select-String -LiteralPath (Join-Path $evidence 'flutter-version.log') -Pattern 'Flutter 3\.38\.5\b')){throw 'Flutter toolchain differs from F4; review before building'}
    $wrappers=@(Get-CimInstance Win32_Process | Where-Object {($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and $_.CommandLine -match 'org\.gradle\.wrapper\.GradleWrapperMain'})
    if($wrappers.Count){throw 'Active Gradle wrapper; no build started'}
    $stage='APP_QA_SNAPSHOT'
    $zip=Join-Path $evidence 'source.zip'
    GitChecked @('archive','--format=zip',("--output="+$zip),$TargetSha) | Out-Host
    Expand-Archive -LiteralPath $zip -DestinationPath $probe
    $sensitive=@(Get-ChildItem -LiteralPath $probe -Recurse -File | Where-Object {$_.Name -eq 'key.properties' -or $_.Extension -in @('.jks','.keystore') -or $_.Name -eq '.env'})
    if($sensitive.Count){throw 'Unexpected signing/secret file in tracked snapshot'}
    $sourceGradle=Join-Path $repo 'android\app\build.gradle.kts'
    $qaGradle=Join-Path $probe 'android\app\build.gradle.kts'
    $original=(Get-Content -LiteralPath $sourceGradle -Raw).Replace("`r`n","`n")
    $snapshot=(Get-Content -LiteralPath $qaGradle -Raw).Replace("`r`n","`n")
    if($original -cne $snapshot){throw 'Snapshot Gradle source mismatch'}
    if($snapshot -notmatch 'buildConfigField\("boolean", "EVP_PRIVATE_CORE_ENABLED", "false"\)'){throw 'Private core gate not OFF'}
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
    $signingBlock=$signingBlock.Replace("`r`n","`n")
    $snapshot=ReplaceExact $snapshot $signingBlock '// QA snapshot: production signing config omitted.'
    $snapshot=ReplaceExact $snapshot '            signingConfig = signingConfigs.getByName("release")' '            // QA snapshot: no release signing.'
    $snapshot=ReplaceExact $snapshot 'applicationId = "br.com.zenithit.evolua"' 'applicationId = "br.com.zenithit.evpqa.evolua_app_f5"'
    [IO.File]::WriteAllText($qaGradle,$snapshot,[Text.UTF8Encoding]::new($false))
    $lock=Join-Path $probe 'pubspec.lock'
    $stage='LOCK_BYTE_IDENTITY'
    $expectedBlob=GitChecked @('rev-parse',($TargetSha+':pubspec.lock'))
    if($expectedBlob -ne 'f376ab7df1972209c3b2a1e0ae6ccf501ad63ca3'){throw 'Unexpected pinned lock blob'}
    $canonical=Join-Path $evidence 'canonical-pubspec.lock'
    ExportGitBlob $expectedBlob $canonical
    $canonicalText=NormalizedLock $canonical
    $archiveBlob=GitChecked @('hash-object','--no-filters',$lock)
    Write-Host "EXPECTED_LOCK_BLOB=$expectedBlob"
    Write-Host "EXTRACTED_LOCK_BLOB=$archiveBlob"
    if($oldLockBlob -ne $expectedBlob){
        if((NormalizedLock $oldLock) -cne $canonicalText){throw 'Original snapshot has non-line-ending lock differences; preserve and investigate'}
        Write-Host 'ORIGINAL_LOCK_DIFFERENCE=LINE_ENDINGS_ONLY'
    } else {
        # Prior mismatch not reproducible; do not claim proven CRLF cause.
        Write-Host 'ORIGINAL_LOCK_DIFFERENCE=NOT_REPRODUCED'
    }
    if((NormalizedLock $lock) -cne $canonicalText){throw 'New snapshot has non-line-ending lock differences'}
    if($archiveBlob -ne $expectedBlob){
        Copy-Item -LiteralPath $lock -Destination (Join-Path $evidence 'archive-pubspec.lock')
        Copy-Item -LiteralPath $canonical -Destination $lock -Force
        Write-Host 'EXTRACTED_LOCK_DIFFERENCE=LINE_ENDINGS_ONLY'
    } else {Write-Host 'EXTRACTED_LOCK_DIFFERENCE=NONE'}
    if((GitChecked @('hash-object','--no-filters',$lock)) -ne $expectedBlob){throw 'Canonical scratch lock identity mismatch'}
    $lockHash=(Get-FileHash -LiteralPath $lock -Algorithm SHA256).Hash
    Write-Host "PUBSPEC_LOCK_SHA256=$lockHash"
    Write-Host 'LOCK_GIT_BLOB=PASS'
    Write-Host 'QA_PACKAGE=br.com.zenithit.evpqa.evolua_app_f5'
    Write-Host 'FEATURE_GATE=OFF'
    Write-Host 'PRODUCTION_SIGNING=NOT_USED'
    Push-Location -LiteralPath $probe
    try {
        $stage='LOCKED_DEPENDENCIES'
        NativeLog 'flutter' @('pub','get','--enforce-lockfile') 'pub-get.log'
        $postLockHash=(Get-FileHash -LiteralPath $lock -Algorithm SHA256).Hash
        if((NormalizedLock $lock) -cne $canonicalText){throw 'Dependency lock content changed after pub get'}
        if($postLockHash -ne $lockHash){Write-Host 'PUB_GET_LOCK_CHANGE=LINE_ENDINGS_ONLY'}else{Write-Host 'PUB_GET_LOCK_CHANGE=NONE'}
        Write-Host 'LOCK_DEPENDENCIES_UNCHANGED=PASS'
        $stage='APP_QA_PROFILE_BUILD'
        Assert-DiskCapacity
        if(@(Get-CimInstance Win32_Process | Where-Object {($_.Name -eq 'java.exe' -or $_.Name -eq 'javaw.exe') -and $_.CommandLine -match 'org\.gradle\.wrapper\.GradleWrapperMain'}).Count){throw 'Active Gradle wrapper; no build started'}
        $timer=[Diagnostics.Stopwatch]::StartNew()
        NativeLog 'flutter' @('build','apk','--profile','--no-pub','--target-platform=android-arm64') 'app-build.log'
        $timer.Stop()
        $buildSeconds=[math]::Round($timer.Elapsed.TotalSeconds,1)
        $apk=Join-Path $probe 'build\app\outputs\flutter-apk\app-profile.apk'
        $apkHash=(Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
        @("HEAD=$TargetSha","APK_SHA256=$apkHash","BUILD_SECONDS=$buildSeconds",'BUILD=PASS','FEATURE_GATE=OFF','PACKAGE=br.com.zenithit.evpqa.evolua_app_f5') | Set-Content -LiteralPath (Join-Path $evidence 'BUILD_CHECKPOINT.txt') -Encoding UTF8
        Write-Host "APK_SHA256=$apkHash"
        Write-Host "BUILD_SECONDS=$buildSeconds"
        if((NormalizedLock $lock) -cne $canonicalText){throw 'Dependency lock content changed during build'}
        $stage='OFFLINE_ARM64_GRAPH'
        Push-Location -LiteralPath (Join-Path $probe 'android')
        try {
            NativeLog (Join-Path (Get-Location).Path 'gradlew.bat') @('--offline','--console=plain','-Ptarget-platform=android-arm64',':app:dependencies','--configuration','profileRuntimeClasspath') 'profile-arm64-runtime-dependencies.log'
        } finally {Pop-Location}
        $graphFile=Join-Path $evidence 'profile-arm64-runtime-dependencies.log'
        $graph=@(Get-Content -LiteralPath $graphFile)
        $vendor=@($graph | Where-Object {$_ -match 'net\.zetetic:sqlcipher-android(?=[:\s]|$)'})
        $sqlite=@($graph | Where-Object {$_ -match 'androidx\.sqlite:sqlite(?=[:\s]|$)'})
        $failed=@($graph | Where-Object {$_ -match '\bFAILED\b'})
        $vendor | Out-Host
        $sqlite | Out-Host
        $failed | Out-Host
        $issues=@()
        if($failed.Count){$issues+='UNRESOLVED_OR_UNCLASSIFIED'}
        if(!@($vendor | Where-Object {$_ -match 'net\.zetetic:sqlcipher-android:4\.20\.0(?:\s|$)'}).Count -or @($vendor | Where-Object {$_ -match '->\s+(?!4\.20\.0\b)'}).Count){$issues+='SQLCIPHER_SELECTION'}
        if(!@($sqlite | Where-Object {$_ -match 'androidx\.sqlite:sqlite:2\.7\.0(?:\s|$)'}).Count -or @($sqlite | Where-Object {$_ -match '->\s+(?!2\.7\.0\b)'}).Count){$issues+='ANDROIDX_SQLITE_SELECTION'}
        if($issues.Count){throw ('Scoped graph review: '+($issues -join ','))}
        $graphHash=(Get-FileHash -LiteralPath $graphFile -Algorithm SHA256).Hash
        Write-Host 'OFFLINE_GRAPH=PASS_ARM64_SCOPED'
        $stage='APK_NATIVE_IDENTITY'
        $gradleHome=if($env:GRADLE_USER_HOME){$env:GRADLE_USER_HOME}else{Join-Path $HOME '.gradle'}
        $aars=@(Get-ChildItem -LiteralPath (Join-Path $gradleHome 'caches\modules-2\files-2.1\net.zetetic\sqlcipher-android\4.20.0') -Recurse -File -Filter 'sqlcipher-android-4.20.0.aar')
        if($aars.Count -ne 1 -or (Get-FileHash -LiteralPath $aars[0].FullName -Algorithm SHA256).Hash -ne '1E57857ADFD29E2F5DDB4686E1E5EC6659920220D4BF182FDB5EF085B5577100'){throw 'Approved AAR identity mismatch'}
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive=[IO.Compression.ZipFile]::OpenRead($apk)
        $metrics=@()
        try {
            $lib=$archive.GetEntry('lib/arm64-v8a/libsqlcipher.so')
            if(!$lib){throw 'SQLCipher ARM64 missing'}
            $libHash=EntryHash $lib
            Write-Host "SQLCIPHER_ARM64_SHA256=$libHash"
            if($libHash -ne '46A06F81DA976F690C18C79E58F7742A2B1AA144301A35A0BB81FFA32DA73756'){throw 'Packaged SQLCipher differs from approved AAR; inspect stripping/provenance'}
            $libs=@($archive.Entries | Where-Object {$_.FullName -match '^lib/(arm64-v8a|x86_64)/[^/]+\.so$'})
            $stage='ELF_ALIGNMENT'
        foreach($lib in $libs){
            $stream=$lib.Open()
            $mem=[IO.MemoryStream]::new()
            try {
                $stream.CopyTo($mem);$mem.Position=0
                $reader=[IO.BinaryReader]::new($mem)
                $ident=$reader.ReadBytes(16)
                if($ident.Length -ne 16 -or $ident[0] -ne 127 -or $ident[1] -ne 69 -or $ident[2] -ne 76 -or $ident[3] -ne 70 -or $ident[4] -ne 2 -or $ident[5] -ne 1){throw 'Expected ELF64 little-endian'}
                $mem.Position=32;$phoff=$reader.ReadUInt64()
                $mem.Position=54;$phsize=$reader.ReadUInt16();$phnum=$reader.ReadUInt16()
                if($phsize -lt 56 -or $phnum -eq 0 -or ($phoff+([uint64]$phsize*$phnum)) -gt $mem.Length){throw 'Invalid ELF headers'}
                $loads=0;$minAlign=[uint64]::MaxValue;$ok=$true
                for($i=0;$i -lt $phnum;$i++){
                    $mem.Position=[long]($phoff+([uint64]$i*$phsize))
                    if($reader.ReadUInt32() -ne 1){continue}
                    $loads++;$null=$reader.ReadUInt32()
                    $offset=$reader.ReadUInt64();$vaddr=$reader.ReadUInt64()
                    $null=$reader.ReadUInt64();$null=$reader.ReadUInt64();$null=$reader.ReadUInt64()
                    $align=$reader.ReadUInt64()
                    if($align -lt $minAlign){$minAlign=$align}
                    if($align -lt 16384 -or ($offset % 16384) -ne ($vaddr % 16384)){$ok=$false}
                }
                $line="ELF=$($lib.FullName) LOADS=$loads MIN_ALIGN=$minAlign STATUS=$(if($ok -and $loads){'PASS'}else{'FAIL'})"
                $line | Tee-Object -FilePath (Join-Path $evidence 'elf-alignment.log') -Append | Out-Host
                $metrics+=$line
                if(!$ok -or !$loads){throw 'ELF alignment failed'}
            } finally {$stream.Dispose();$mem.Dispose()}
        }

        } finally {$archive.Dispose()}
        $stage='APK_PACKAGE_AND_ZIP'
        $sdk=if($env:ANDROID_HOME){$env:ANDROID_HOME}elseif($env:ANDROID_SDK_ROOT){$env:ANDROID_SDK_ROOT}else{Join-Path $env:LOCALAPPDATA 'Android\sdk'}
        $bt=@(Get-ChildItem -LiteralPath (Join-Path $sdk 'build-tools') -Directory | Where-Object {$_.Name -match '^\d+\.\d+\.\d+$' -and [version]$_.Name -ge [version]'35.0.0' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'zipalign.exe')) -and (Test-Path -LiteralPath (Join-Path $_.FullName 'aapt.exe'))} | Sort-Object {[version]$_.Name} -Descending | Select-Object -First 1)
        if($bt.Count -ne 1){throw 'Android build tools >=35 unavailable'}
        NativeLog (Join-Path $bt[0].FullName 'aapt.exe') @('dump','badging',$apk) 'apk-badging.log'
        if(!(Select-String -LiteralPath (Join-Path $evidence 'apk-badging.log') -SimpleMatch "package: name='br.com.zenithit.evpqa.evolua_app_f5'")){throw 'QA application ID mismatch'}
        NativeLog (Join-Path $bt[0].FullName 'zipalign.exe') @('-c','-P','16','-v','4',$apk) 'zipalign.log'
        if((Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash -ne $apkHash){throw 'APK changed during verification'}
    } finally {Pop-Location}
    Clean
    $result=@('VERDICT=PASS_EVP02A_F5_APP_QA_COMPATIBILITY',"HEAD=$TargetSha",'F4=GREEN_REUSED',"F4_RECEIPT_SHA256=$f4Hash",'LOCK_GIT_BLOB=PASS','LOCK_DEPENDENCIES_UNCHANGED=PASS',"ORIGINAL_SNAPSHOT_LOCK_BLOB=$oldLockBlob","CANONICAL_LOCK_BLOB=$expectedBlob","CANONICAL_LOCK_SHA256=$lockHash","POST_PUB_GET_LOCK_SHA256=$postLockHash",'FEATURE_GATE=OFF','QA_PACKAGE=br.com.zenithit.evpqa.evolua_app_f5','PRODUCTION_SIGNING=NOT_USED','MODE=PROFILE_ARM64','BUILD=PASS',"BUILD_SECONDS=$buildSeconds","APK_SHA256=$apkHash","SQLCIPHER_ARM64_SHA256=$libHash","ARM64_GRAPH_SHA256=$graphHash",'OFFLINE_GRAPH=PASS_ARM64_SCOPED','ELF_ALIGNMENT=PASS','ZIPALIGN=PASS','INSTALL=NOT_RUN','DEVICE_TEST=NOT_RUN','PRODUCTION=UNCHANGED','RELEASE=NO_GO')+$metrics
    $result | Set-Content -LiteralPath (Join-Path $evidence 'RESULTADO.txt') -Encoding UTF8
    $result | Out-Host
    Write-Host "RESULTADO=$evidence\RESULTADO.txt"
} catch {
    $result=@('VERDICT=NO_GO',"ETAPA=$stage","ERRO=$($_.Exception.Message)","LINHA=$($_.InvocationInfo.ScriptLineNumber)",'NEXT=Send receipt and diagnostic output; preserve QA snapshot, logs and build checkpoint; no reset/clean/rebuild retry')
    if(Test-Path -LiteralPath $evidence){$result | Set-Content -LiteralPath (Join-Path $evidence 'RESULTADO.txt') -Encoding UTF8}
    $result | Out-Host
    if(Test-Path -LiteralPath $evidence){Write-Host "RESULTADO=$evidence\RESULTADO.txt"}
    throw
}
