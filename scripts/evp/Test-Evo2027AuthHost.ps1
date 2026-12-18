param([Parameter(Mandatory=$true)][string]$Repo)
$ErrorActionPreference='Stop'
$head='6bc7dc445429e7f7b39c42fca4f7b621d295b4e6'
$root=Split-Path $Repo -Parent
$evidence=Join-Path $root ('_evidence\evo2027-auth-host-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
New-Item -ItemType Directory -Path $evidence | Out-Null
$stage='PREFLIGHT'
try {
    if ((git -C $Repo status --porcelain) -or $LASTEXITCODE -ne 0) { throw 'DIRTY_OR_UNAVAILABLE_REPO' }
    git -C $Repo fetch origin feat/evp-private-core
    if ($LASTEXITCODE -ne 0) { throw 'FETCH_FAILED' }
    git -C $Repo cat-file -e "$head^{commit}"
    if ($LASTEXITCODE -ne 0) { throw 'PIN_MISSING' }
    $scratch=Join-Path $evidence 'source'
    git -C $Repo worktree add --detach $scratch $head
    if ($LASTEXITCODE -ne 0) { throw 'WORKTREE_FAILED' }
    Push-Location $scratch
    try {
        $stage='TOOLCHAIN'
        $version=flutter --version
        if ($LASTEXITCODE -ne 0 -or ($version -join ' ') -notmatch 'Flutter 3\.38\.5\b') { throw 'FLUTTER_VERSION_MISMATCH' }
        $version | Set-Content (Join-Path $evidence 'toolchain.txt')
        $stage='PUB_GET'
        flutter pub get --offline --enforce-lockfile 2>&1 | Tee-Object (Join-Path $evidence 'pub-get.log')
        if ($LASTEXITCODE -ne 0) { throw 'PUB_GET_FAILED' }
        git diff --exit-code -- pubspec.lock
        if ($LASTEXITCODE -ne 0) { throw 'LOCK_CHANGED' }
        $stage='ANALYZE'
        flutter analyze --no-pub lib/core/private_core lib/features/auth lib/core/network/authenticated_dio_provider.dart test/evp test/auth 2>&1 | Tee-Object (Join-Path $evidence 'analyze.log')
        $analyze=$LASTEXITCODE
        if ($analyze -ne 0) { throw 'ANALYZE_FAILED' }
        $stage='TEST'
        flutter test --no-pub test/evp test/auth 2>&1 | Tee-Object (Join-Path $evidence 'test.log')
        $tests=$LASTEXITCODE
        if ($analyze -ne 0 -or $tests -ne 0) { throw "HOST_GATE_FAILED;ANALYZE=$analyze;TEST=$tests" }
        $receipt="VERDICT=PASS_EVO2027_AUTH_HOST;HEAD=$head;ANALYZE=PASS;TEST=PASS;APK=NOT_BUILT;PRODUCTION=UNCHANGED;EVIDENCE=$evidence"
        $receipt | Tee-Object (Join-Path $evidence 'RESULTADO.txt')
    } finally { Pop-Location }
} catch {
    $receipt="VERDICT=NO_GO_EVO2027_AUTH_HOST;STAGE=$stage;ERROR=$($_.Exception.Message);HEAD=$head;EVIDENCE=$evidence"
    $receipt | Tee-Object (Join-Path $evidence 'RESULTADO.txt')
    throw
}
