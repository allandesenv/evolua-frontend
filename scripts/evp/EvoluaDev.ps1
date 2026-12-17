param([ValidateSet('Status','Test','Start','Stop')][string]$Action='Status')
$ErrorActionPreference='Stop'
$root="$HOME\Desktop\Zenith IT\Evolua"
$repo=Join-Path $root 'evolua-api'
$jar=Join-Path $repo 'target\evolua-api-0.1.0-SNAPSHOT.jar'
$head='7f098ecd0e42ddf0ff936e5dcec0a8dc3c766af6'
$hash='DF4C807317833DF11E9C059FA7125C6F5959C04AB57AD34AAC8F9C9874C12C26'
$container='evolua-dev-postgres'
$state=Join-Path $root '_evidence\evo2027-00d-p2-20261217-192011'
$java='C:\Program Files\Zulu\zulu-21\bin\java.exe'
function Docker { & docker.exe --context desktop-linux @args; if($LASTEXITCODE -ne 0){throw 'DOCKER_FAILED'} }
function OwnedApi {
    $listeners=@(Get-NetTCPConnection -LocalPort 18080 -State Listen -ErrorAction SilentlyContinue)
    if(!$listeners.Count){return $null}
    if($listeners.Count -ne 1 -or $listeners[0].LocalAddress -ne '127.0.0.1'){throw 'PORT_CONFLICT'}
    $owner=$listeners[0].OwningProcess
    $p=Get-CimInstance Win32_Process -Filter "ProcessId=$owner"
    if(!$p -or $p.ExecutablePath -ne $java -or !$p.CommandLine.Contains($jar) -or !$p.CommandLine.Contains('--server.port=18080') -or !$p.CommandLine.Contains('--server.address=127.0.0.1')){throw 'API_OWNERSHIP_MISMATCH'}
    if(!(Test-Path "$state\api.pid") -or [int](Get-Content "$state\api.pid") -ne $owner){throw 'PID_RECEIPT_MISMATCH'}
    return Get-Process -Id $owner
}
try {
    if((git -C $repo rev-parse HEAD).Trim() -ne $head -or @(git -C $repo status --porcelain).Count){throw 'BACKEND_AUTHORITY_MISMATCH'}
    if((Get-FileHash -LiteralPath $jar -Algorithm SHA256).Hash -ne $hash){throw 'JAR_IDENTITY_MISMATCH'}
    $db=@(Docker inspect $container | ConvertFrom-Json)[0]
    if($db.Image -ne 'sha256:e7642ac3e515e24afb33f63eb6a21f3326e4c0ae6110129f5ef206ee48502c93' -or $db.HostConfig.Memory -ne 536870912 -or $db.HostConfig.NanoCpus -ne 1000000000){throw 'DB_IDENTITY_MISMATCH'}
    $mount=@($db.Mounts | Where-Object {$_.Name -eq 'evolua-dev-pgdata' -and $_.Destination -eq '/var/lib/postgresql/data'})
    $ports=@($db.HostConfig.PortBindings.'5432/tcp')
    if($mount.Count -ne 1 -or $ports.Count -ne 1 -or $ports[0].HostIp -ne '127.0.0.1' -or $ports[0].HostPort -ne '54329'){throw 'DB_SCOPE_MISMATCH'}
    $api=OwnedApi
    if($Action -eq 'Stop'){
        if($api){Stop-Process -InputObject $api -ErrorAction Stop; $api.WaitForExit()}
        elseif(Test-Path "$state\api.pid"){ $old=[int](Get-Content "$state\api.pid"); if(Get-Process -Id $old -ErrorAction SilentlyContinue){throw 'UNVERIFIED_PROCESS_STILL_EXISTS'} }
        if($db.State.Running){Docker stop $container | Out-Null}
        Write-Host 'VERDICT=PASS_DEV_STOP;VOLUME=PRESERVED'
        return
    }
    if($Action -eq 'Start'){
        if(!$db.State.Running){Docker start $container | Out-Null}
        $ready=$false
        for($i=0;$i -lt 60;$i++){ & docker.exe --context desktop-linux exec $container pg_isready -U evolua_dev -d evolua_dev | Out-Null; if($LASTEXITCODE -eq 0){$ready=$true;break}; Start-Sleep 2 }
        if(!$ready){throw 'DB_NOT_READY'}
        if(!$api){
            if(Test-Path "$state\api.pid"){ $old=[int](Get-Content "$state\api.pid"); if(Get-Process -Id $old -ErrorAction SilentlyContinue){throw 'UNVERIFIED_PROCESS_STILL_EXISTS'} }
            $psi=New-Object Diagnostics.ProcessStartInfo
            $psi.FileName=$java
            $psi.WorkingDirectory=$state
            $psi.UseShellExecute=$false
            $psi.Arguments='-Xms128m -Xmx768m -jar "'+$jar+'" --spring.config.location=classpath:/application.yml --server.address=127.0.0.1 --server.port=18080'
            $psi.EnvironmentVariables.Clear()
            foreach($key in @('SystemRoot','WINDIR','TEMP','TMP','PATH','USERPROFILE','LOCALAPPDATA','APPDATA')){ $v=[Environment]::GetEnvironmentVariable($key); if($v){$psi.EnvironmentVariables[$key]=$v} }
            $cfg=@{SPRING_DATASOURCE_URL='jdbc:postgresql://127.0.0.1:54329/evolua_dev';SPRING_DATASOURCE_USERNAME='evolua_dev';SPRING_DATASOURCE_PASSWORD='evolua_dev_local_only';APP_SECURITY_JWT_SECRET=([guid]::NewGuid().ToString()+[guid]::NewGuid().ToString());APP_BILLING_INTERNAL_TOKEN=[guid]::NewGuid().ToString();APP_SEED_ENABLED='true';AI_PROVIDER='heuristic';APP_MAIL_ENABLED='false';GOOGLE_PLAY_BILLING_ENABLED='false';ADMOB_SSV_VERIFICATION_ENABLED='true';APP_ADMOB_TEST_REWARD_ENABLED='false';LOGGING_FILE_NAME=(Join-Path $state 'api-restart.log');SPRING_DATASOURCE_HIKARI_MAXIMUM_POOL_SIZE='5'}
            foreach($key in $cfg.Keys){$psi.EnvironmentVariables[$key]=[string]$cfg[$key]}
            $api=[Diagnostics.Process]::Start($psi)
            $api.Id | Set-Content "$state\api.pid"
        }
        $ready=$false
        for($i=0;$i -lt 90;$i++){if($api.HasExited){throw 'API_EXITED'};try{if((Invoke-RestMethod 'http://127.0.0.1:18080/actuator/health' -TimeoutSec 3).status -eq 'UP'){$ready=$true;break}}catch{};Start-Sleep 2}
        if(!$ready){throw 'API_TIMEOUT'}
        $api=OwnedApi
    }
    Write-Host "DB_RUNNING=$((@(Docker inspect $container | ConvertFrom-Json)[0]).State.Running)"
    if($api){Write-Host "API_PID=$($api.Id)";Write-Host "API_RAM_MIB=$([math]::Round($api.WorkingSet64/1MB,2))"}else{Write-Host 'API=STOPPED'}
    if($Action -in @('Test','Start')){
        if(!$api){throw 'API_NOT_RUNNING'}
        if((Invoke-RestMethod 'http://127.0.0.1:18080/actuator/health' -TimeoutSec 5).status -ne 'UP'){throw 'HEALTH_FAILED'}
        $sql=Docker exec -e PGPASSWORD=evolua_dev_local_only $container psql -h 127.0.0.1 -U evolua_dev -d evolua_dev -At -v ON_ERROR_STOP=1 -c "SELECT CASE WHEN count(*)=14 AND bool_and(success) THEN 'PASS' ELSE 'FAIL' END FROM flyway_schema_history;"
        if("$sql".Trim() -ne 'PASS'){throw 'FLYWAY_FAILED'}
        $login=Invoke-RestMethod 'http://127.0.0.1:18080/v1/public/auth/login' -Method Post -ContentType 'application/json' -Body '{"email":"clara@evolua.local","password":"123456"}'
        if(!$login.data.accessToken){throw 'LOGIN_FAILED'}
        $headers=@{Authorization="Bearer $($login.data.accessToken)"}
        $item=Invoke-RestMethod 'http://127.0.0.1:18080/v1/check-ins/1' -Headers $headers
        if($item.data.id -ne 1 -or $item.data.userId -ne $login.data.userId -or $item.data.reflection -notlike 'QA-SYNTHETIC-*'){throw 'SYNTHETIC_READBACK_FAILED'}
        Write-Host 'HEALTH=UP;FLYWAY=14_OF_14;LOGIN=PASS;CHECKIN_READBACK=PASS'
    }
    Write-Host "VERDICT=PASS_DEV_$($Action.ToUpperInvariant());BUILD=NOT_RUN;PRODUCTION=UNCHANGED"
}catch{Write-Host "VERDICT=NO_GO;ACTION=$Action;ERROR=$($_.Exception.Message)";throw}
