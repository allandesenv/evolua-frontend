param([Parameter(Mandatory=$true)][string]$TargetSha,[string]$Root=(Join-Path $HOME 'Desktop\Zenith IT\Evolua'))
$ErrorActionPreference='Stop'
$stage='PREFLIGHT'
$repo=Join-Path $Root 'evolua-private-core'
$source='fe71b54c6e35f06192b0866a5b2c97055f3cb985'
$old=Join-Path $Root '_evidence\evp02a-f5-r1-20261217-181054-075'
$probe=Join-Path $old 'app_qa'
$evidence=Join-Path $Root ('_evidence\evp02a-f5-r2-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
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
function EntryHash($Entry) {
    $stream=$Entry.Open()
    $sha=[Security.Cryptography.SHA256]::Create()
    try {return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','')}
    finally {$sha.Dispose();$stream.Dispose()}
}
try {
    New-Item -ItemType Directory -Path $evidence | Out-Null
    if($TargetSha -notmatch '^[0-9a-f]{40}$'){throw 'Full SHA required'}
    if((GitChecked @('branch','--show-current')) -ne 'feat/evp-private-core'){throw 'Wrong branch'}
    Clean
    $before=GitChecked @('rev-parse','HEAD')
    if($before -notin @($source,$TargetSha)){throw 'Unexpected HEAD'}
    GitChecked @('fetch','origin','refs/heads/feat/evp-private-core') | Out-Host
    if((GitChecked @('rev-parse','FETCH_HEAD')) -ne $TargetSha -or (GitChecked @('rev-parse',($TargetSha+'^'))) -ne $source){throw 'Authority mismatch'}
    if(@(Compare-Object @('scripts/evp/Resume-Evp02AF5.ps1','docs/engineering/EVP-02A_F5_R2_PREBUILT.md' | Sort-Object) @(GitChecked @('diff','--name-only',$source,$TargetSha)|Sort-Object)).Count){throw 'Allowlist mismatch'}
    if($before -ne $TargetSha){GitChecked @('merge','--ff-only',$TargetSha)|Out-Host}
    Clean
    $stage='CHECKPOINT'
    $receipt=@(Get-Content -LiteralPath (Join-Path $old 'RESULTADO.txt'))
    foreach($m in @('VERDICT=NO_GO','ETAPA=OFFLINE_ARM64_GRAPH','ERRO=Scoped graph review: SQLCIPHER_SELECTION')){if($receipt -notcontains $m){throw "Missing receipt marker: $m"}}
    $apk=Join-Path $probe 'build\app\outputs\flutter-apk\app-profile.apk'
    $apkHash='23E4149F81D3CD5C43793FEAB60152DF859B5C0D6F89DDC0C8B4F41F491DD421'
    $checkpoint=Join-Path $old 'BUILD_CHECKPOINT.txt'
    $cp=@(Get-Content -LiteralPath $checkpoint)
    foreach($m in @("HEAD=$source","APK_SHA256=$apkHash",'BUILD_SECONDS=1371.6','BUILD=PASS','FEATURE_GATE=OFF','PACKAGE=br.com.zenithit.evpqa.evolua_app_f5')){if($cp -notcontains $m){throw "Missing checkpoint marker: $m"}}
    if((Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash -ne $apkHash){throw 'APK identity mismatch'}
    $lock=Join-Path $probe 'pubspec.lock'
    if((Get-FileHash -LiteralPath $lock -Algorithm SHA256).Hash -ne '4F24CFB40C39550B4E73FDFD13A11E9F4E435E7B9703F4333939CA6D857171DB'){throw 'Lock identity mismatch'}
    $buildLog=Join-Path $old 'app-build.log'
    if(!(Select-String -LiteralPath $buildLog -SimpleMatch 'app-profile.apk')){throw 'Build log missing artifact marker'}
    $buildLogHash=(Get-FileHash -LiteralPath $buildLog -Algorithm SHA256).Hash
    Write-Host 'BUILD=GREEN_REUSED;BUILD_EXECUTED=NO;APK_IDENTITY=PASS'
    $stage='OFFLINE_ARM64_GRAPH'
    $graphFile=Join-Path $old 'profile-arm64-runtime-dependencies.log'
    $graph=@(Get-Content -LiteralPath $graphFile)
    if(!($graph -match 'BUILD SUCCESSFUL') -or !($graph -match 'profileRuntimeClasspath') -or !($graph -match 'io\.flutter:arm64_v8a_profile:')){throw 'Graph scope or success missing'}
    function VendorSelected([string]$line){
        return ($line -match 'net\.zetetic:sqlcipher-android:(?:4\.20\.0|\{strictly 4\.20\.0\}\s+->\s+4\.20\.0)(?:\s+\(\*\)|\s+\(c\))?\s*$')
    }
    if(!(VendorSelected '+--- net.zetetic:sqlcipher-android:{strictly 4.20.0} -> 4.20.0') -or !(VendorSelected '+--- net.zetetic:sqlcipher-android:4.20.0') -or (VendorSelected '+--- net.zetetic:sqlcipher-android:{strictly 4.20.0} -> 4.21.0') -or (VendorSelected '+--- net.zetetic:sqlcipher-android:4.20.0 -> 4.21.0')){throw 'Parser self-test failed'}
    Write-Host 'GRAPH_PARSER_SELF_TEST=PASS'
        $vendor=@($graph | Where-Object {$_ -match 'net\.zetetic:sqlcipher-android(?=[:\s]|$)'})
        $sqlite=@($graph | Where-Object {$_ -match 'androidx\.sqlite:sqlite(?=[:\s]|$)'})
        $failed=@($graph | Where-Object {$_ -match '\bFAILED\b'})
        $vendor | Out-Host
        $sqlite | Out-Host
        $failed | Out-Host
        $issues=@()
        if($failed.Count){$issues+='UNRESOLVED_OR_UNCLASSIFIED'}
        if(!$vendor.Count -or @($vendor | Where-Object {!(VendorSelected $_)}).Count){$issues+='SQLCIPHER_SELECTION'}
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
    Clean
    $result=@('VERDICT=PASS_EVP02A_F5_APP_QA_COMPATIBILITY',"HEAD=$TargetSha","ARTIFACT_HEAD=$source",'F4=GREEN_REUSED','BUILD=GREEN_REUSED','BUILD_EXECUTED=NO','PUB_GET=NOT_RUN','GRADLE_GRAPH=REUSED','BUILD_SECONDS=1371.6',"BUILD_LOG_SHA256=$buildLogHash","APK_SHA256=$apkHash","ARM64_GRAPH_SHA256=$graphHash","SQLCIPHER_ARM64_SHA256=$libHash",'LOCK_GIT_BLOB=GREEN_REUSED','LOCK_DEPENDENCIES_UNCHANGED=GREEN_REUSED','FEATURE_GATE=OFF','MODE=PROFILE_ARM64','PRODUCTION_SIGNING=NOT_USED','OFFLINE_GRAPH=PASS_ARM64_SCOPED','ELF_ALIGNMENT=PASS','ZIPALIGN=PASS','INSTALL=NOT_RUN','DEVICE_TEST=NOT_RUN','PRODUCTION=UNCHANGED','RELEASE=NO_GO')+$metrics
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
