#requires -Version 5.1
# Both the elevated UI and the SYSTEM poller need access. Machine DPAPI alone
# would let any local user decrypt a copied blob. Keep extra random entropy
# outside ProgramData and restrict it before writing the first value.
function Get-FortressEntropy([string]$Purpose,[switch]$Create){
    $path='SOFTWARE\FortressBackup'
    $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey('LocalMachine','Registry64')
    $key=$null
    try{
        if($Create){
            $acl=New-Object Security.AccessControl.RegistrySecurity
            $acl.SetSecurityDescriptorSddlForm('O:BAG:BAD:P(A;;KA;;;SY)(A;;KA;;;BA)')
            $base.CreateSubKey($path,'ReadWriteSubTree',$acl).Dispose()
            $key=$base.OpenSubKey($path,'ReadWriteSubTree','FullControl')
            $key.SetAccessControl($acl)
        }else{
            $key=$base.OpenSubKey($path)
        }
        if(!$key){throw 'Windows credential key unavailable.'}
        $seed=$key.GetValue('Entropy')
        if($Create -and $null -eq $seed){
            $seed=New-Object byte[] 32
            $rng=[Security.Cryptography.RandomNumberGenerator]::Create()
            try{$rng.GetBytes($seed)}finally{$rng.Dispose()}
            $key.SetValue('Entropy',$seed,'Binary')
        }
    }finally{
        if($key){$key.Dispose()}
        $base.Dispose()
    }
    if($seed -isnot [byte[]] -or $seed.Length -ne 32){throw 'Missing Windows credential protection key. Reconnect this device.'}
    return ,([byte[]]($seed+[Text.Encoding]::UTF8.GetBytes($Purpose)))
}

function Save-FortressSecret([string]$Path,[byte[]]$Bytes,[string]$Purpose){
    Add-Type -AssemblyName System.Security
    $entropy=Get-FortressEntropy $Purpose -Create
    $blob=[Security.Cryptography.ProtectedData]::Protect($Bytes,$entropy,'LocalMachine')
    [IO.File]::WriteAllBytes($Path,$blob)
}

function Read-FortressSecret([string]$Path,[string]$Purpose){
    $bytes=[IO.File]::ReadAllBytes($Path)
    if($Path.EndsWith('.dpapi',[StringComparison]::OrdinalIgnoreCase)){
        Add-Type -AssemblyName System.Security
        $entropy=Get-FortressEntropy $Purpose
        $bytes=[Security.Cryptography.ProtectedData]::Unprotect($bytes,$entropy,'LocalMachine')
    }
    return ,$bytes
}

function Read-FortressToken($Config){
    $purpose='token|'+$Config.controllerUrl+'|'+$Config.agentId
    $bytes=Read-FortressSecret $Config.agentTokenFile $purpose
    $secret=[Text.Encoding]::UTF8.GetString($bytes).Trim()
    if($secret -notmatch '^[A-Za-z0-9_-]{32,256}$'){throw 'Saved enrollment credentials are invalid. Save and connect again.'}
    return $secret
}

# Shared by interactive setup and the Windows installation verification.
function Get-ManagedRepository([string]$Controller,[string]$Id,[string]$Token){
    $uri=$null
    if(![uri]::TryCreate($Controller,[UriKind]::Absolute,[ref]$uri) -or $uri.Scheme -ne 'https' -or $uri.UserInfo -or $uri.AbsolutePath -ne '/' -or $uri.Query -or $uri.Fragment){throw 'A trusted HTTPS controller origin is required.'}
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    $profile=Invoke-RestMethod -Uri ($Controller.TrimEnd('/')+'/api/managed-agents/setup') -Method Post -ContentType 'application/json' -Body '{}' -Headers @{'Authorization'=('Bearer '+$Token);'X-Fortress-Agent-Id'=$Id} -MaximumRedirection 0 -TimeoutSec 30
    if(!$profile.repository -or !$profile.password -or ($profile.repository.StartsWith('sftp:') -and (!$profile.sshPrivateKey -or !$profile.knownHosts)) -or ($profile.repository.StartsWith('azure:') -and (!$profile.azureAccountName -or !$profile.azureAccountKey)) -or ($profile.repository.StartsWith('rclone:') -and !$profile.rcloneConfig) -or ($profile.repository.StartsWith('gs:') -and !$profile.gcsCredentials)){throw 'The assigned repository is incomplete. Update its saved credentials in Fortress.'}
    return $profile
}

function Save-ManagedRepository([object]$Profile,[string]$Directory){
    # Create with the final ACL before writing credentials. The setup
    # launcher uses Windows PowerShell 5.1/.NET Framework for this atomic API.
    $acl=New-Object Security.AccessControl.DirectorySecurity
    $acl.SetSecurityDescriptorSddlForm('O:BAG:BAD:PAI(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)')
    [IO.Directory]::CreateDirectory($Directory,$acl) | Out-Null
    $utf8=New-Object Text.UTF8Encoding($false)
    $password=Join-Path $Directory 'repo-password.txt.dpapi'
    Save-FortressSecret $password ($utf8.GetBytes([string]$Profile.password)) 'password'
    if($Profile.backend -eq 'azure'){
        $key=Join-Path $Directory 'azure-key.txt.dpapi'
        Save-FortressSecret $key ($utf8.GetBytes([string]$Profile.azureAccountKey)) 'azure'
        return @{repository=[string]$Profile.repository;passwordFile=$password;azureAccountName=[string]$Profile.azureAccountName;azureKeyFile=$key}
    }
    if($Profile.backend -in @('gdrive','onedrive')){
        $config=Join-Path $Directory 'rclone.conf.dpapi'
        Save-FortressSecret $config ($utf8.GetBytes([string]$Profile.rcloneConfig)) 'rclone'
        return @{repository=[string]$Profile.repository;passwordFile=$password;rcloneConfigFile=$config}
    }
    if($Profile.backend -eq 'gcs'){
        $config=Join-Path $Directory 'google-credentials.json.dpapi'
        Save-FortressSecret $config ($utf8.GetBytes([string]$Profile.gcsCredentials)) 'gcs'
        return @{repository=[string]$Profile.repository;passwordFile=$password;gcsCredentialsFile=$config}
    }
    $key=Join-Path $Directory 'storage-key.dpapi'
    $hosts=Join-Path $Directory 'known_hosts'
    Save-FortressSecret $key ($utf8.GetBytes(([string]$Profile.sshPrivateKey).Replace("`r`n","`n").TrimEnd()+"`n")) 'ssh'
    [IO.File]::WriteAllText($hosts,[string]$Profile.knownHosts,$utf8)
    return @{repository=[string]$Profile.repository;passwordFile=$password;sftpKeyFile=$key;sftpKnownHostsFile=$hosts}
}

function Install-ManagedSetup([string]$SetupRoot,[object]$Profile,[string]$Controller,[string]$Id,[string]$Token,[string[]]$Sources){
    if(!$Sources.Count){throw 'Choose at least one backup folder.'}
    foreach($source in $Sources){
        if(![IO.Path]::IsPathRooted($source) -or !(Test-Path -LiteralPath $source -PathType Container)){throw 'A selected folder no longer exists. Choose it again.'}
    }
    $ssh=Join-Path $env:WINDIR 'System32\OpenSSH\ssh.exe'
    if($Profile.repository.StartsWith('sftp:') -and !(Test-Path -LiteralPath $ssh)){
        Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0 | Out-Null
        if($Profile.repository.StartsWith('sftp:') -and !(Test-Path -LiteralPath $ssh)){throw 'Windows OpenSSH client installation did not complete. Check Windows optional features.'}
    }
    $temporary=Join-Path $env:TEMP ('FortressSetup-'+[guid]::NewGuid().ToString('N'))
    try {
        $credentials=Save-ManagedRepository -Profile $Profile -Directory $temporary
        $utf8=New-Object Text.UTF8Encoding($false)
        $tokenPath=Join-Path $temporary 'agent-token.txt.dpapi'
        Save-FortressSecret $tokenPath ($utf8.GetBytes($Token)) ('token|'+$Controller+'|'+$Id)
        $configPath=Join-Path $temporary 'agent.json'
        $config=@{repositoryJobId=[string]$Profile.repositoryJobId;resticPath=(Join-Path $SetupRoot 'restic.exe');repository=$credentials.repository;passwordFile=$credentials.passwordFile;sftpKeyFile=$credentials.sftpKeyFile;sftpKnownHostsFile=$credentials.sftpKnownHostsFile;sources=@($Sources | Select-Object -Unique);excludes=@();host=$env:COMPUTERNAME;timeoutMinutes=240;useVSS=$true;controllerUrl=$Controller;agentId=$Id;agentTokenFile=$tokenPath}
        foreach($name in @('azureAccountName','azureKeyFile','rcloneConfigFile','gcsCredentialsFile')){if($credentials[$name]){$config[$name]=$credentials[$name]}}
        if($credentials.rcloneConfigFile){$config.rclonePath=Join-Path $SetupRoot 'rclone.exe'}
        $existingPath=Join-Path $env:ProgramData 'FortressBackup\agent.json'
        if(Test-Path -LiteralPath $existingPath){
            $existing=Get-Content -LiteralPath $existingPath -Raw | ConvertFrom-Json
            if($existing.agentId -ne $Id){$config.previousAgentId=[string]$existing.agentId}elseif($existing.PSObject.Properties['previousAgentId']){$config.previousAgentId=[string]$existing.previousAgentId}
            foreach($name in @('excludes','host','timeoutMinutes','useVSS')){
                if($existing.PSObject.Properties[$name]){$config[$name]=$existing.$name}
            }
        }
        [IO.File]::WriteAllText($configPath,($config | ConvertTo-Json -Depth 8),$utf8)
        & (Join-Path $SetupRoot 'setup.ps1') -ConfigPath $configPath -NonInteractive
    }finally{
        if(Test-Path -LiteralPath $temporary){Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction SilentlyContinue}
    }
}

# The installed UI and the SYSTEM runtime live in different protected folders.
# Bring an existing enrollment forward when connecting after an app upgrade.
function Update-ManagedRuntime([string]$SetupRoot,[object]$Profile,[string]$Controller,[string]$Id,[string]$Token){
    $runtime=Join-Path $env:ProgramData 'FortressBackup'
    $configPath=Join-Path $runtime 'agent.json'
    if(!(Test-Path -LiteralPath $configPath)){return $false}
    $saved=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if($saved.agentId -ne $Id -or $saved.controllerUrl.TrimEnd('/') -ne $Controller.TrimEnd('/')){return $false}
    $changed=$saved.agentTokenFile -notlike '*.dpapi' -or [string]$saved.repositoryJobId -ne [string]$Profile.repositoryJobId
    foreach($name in @('fortress-agent.exe','restic.exe')+$(if($Profile.backend -in @('gdrive','onedrive')){@('rclone.exe')}else{@()})){
        $installed=Join-Path $runtime $name
        if(!(Test-Path -LiteralPath $installed) -or (Get-FileHash -LiteralPath $installed -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath (Join-Path $SetupRoot $name) -Algorithm SHA256).Hash){$changed=$true}
    }
    if(!$changed){return $false}
    # Reuse checksum verification, SYSTEM preflight, active-job protection and rollback.
    [void](Install-ManagedSetup -SetupRoot $SetupRoot -Profile $Profile -Controller $Controller -Id $Id -Token $Token -Sources @($saved.sources))
    return $true
}
