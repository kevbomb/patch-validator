# Application evidence is distinct from service/file evidence. Registry Publisher is not a signer.
$script:applicationFields=@('SnapshotType','SchemaVersion','CapturedAtUtc','ComputerName','ComputerIdentity','DisplayName',
    'State','DisplayVersion','Publisher','InstallLocation','RegistrationId','InventoryScope','MatchCount','SelectionReliable','Notes')

function Get-PatchApplicationSnapshot {
    [CmdletBinding(DefaultParameterSetName='Computer')]
    param(
        [Parameter(Mandatory,Position=0)][string]$ApplicationName,
        [Parameter(ParameterSetName='Computer')][string]$ComputerName=$env:COMPUTERNAME,
        [Parameter(ParameterSetName='Computer')][Management.Automation.PSCredential]$Credential,
        [Parameter(ParameterSetName='Computer')][switch]$UseSSL,
        [Parameter(ParameterSetName='Computer')][ValidateSet('Default','Kerberos','Negotiate')][string]$Authentication='Default',
        [Parameter(ParameterSetName='Computer')][string]$ConfigurationName,
        [Parameter(Mandatory,ParameterSetName='Session')][Management.Automation.Runspaces.PSSession]$Session
    )
    $arguments=@{};foreach ($key in $PSBoundParameters.Keys) { if ($key -ne 'ApplicationName') { $arguments[$key]=$PSBoundParameters[$key] } }
    Get-PatchSnapshot -ServiceName $ApplicationName -TargetType Application @arguments
}

function Assert-PatchApplicationSnapshot($Snapshot) {
    foreach ($field in $script:applicationFields) { if ($Snapshot.PSObject.Properties.Name -notcontains $field) { throw ('Invalid application snapshot: missing '+$field) } }
    if ($Snapshot.SnapshotType -cne 'Application' -or $Snapshot.SchemaVersion -ne 1 -or $Snapshot.InventoryScope -cne 'Machine') { throw 'Unsupported application snapshot format or scope.' }
    foreach ($field in @('CapturedAtUtc','ComputerName','ComputerIdentity','DisplayName','State','DisplayVersion','Publisher','InstallLocation','RegistrationId')) {
        if ($Snapshot.$field -isnot [string] -or $Snapshot.$field.Length -gt 8192) { throw ('Invalid application snapshot field: '+$field) }
    }
    foreach ($field in @('CapturedAtUtc','ComputerName','DisplayName')) { if ([string]::IsNullOrWhiteSpace($Snapshot.$field)) { throw 'Application snapshot identity is incomplete.' } }
    $date=[DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse($Snapshot.CapturedAtUtc,[ref]$date)) { throw 'Invalid application capture date.' }
    if ($Snapshot.ComputerIdentity -and $Snapshot.ComputerIdentity -notmatch '^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$') { throw 'Invalid application computer identity.' }
    if ($Snapshot.State -notin @('Installed','Not found','Ambiguous','Unavailable') -or $Snapshot.SelectionReliable -isnot [bool]) { throw 'Invalid application collection state.' }
    if (($Snapshot.MatchCount -isnot [int] -and $Snapshot.MatchCount -isnot [long]) -or $Snapshot.MatchCount -lt 0 -or $Snapshot.MatchCount -gt 10000) { throw 'Invalid registration match count.' }
    if (($Snapshot.State -eq 'Installed' -and $Snapshot.MatchCount -ne 1) -or ($Snapshot.State -eq 'Not found' -and $Snapshot.MatchCount -ne 0) -or ($Snapshot.State -eq 'Ambiguous' -and $Snapshot.MatchCount -lt 2)) { throw 'Inconsistent application registration evidence.' }
    if ($Snapshot.SelectionReliable -and ($Snapshot.State -ne 'Installed' -or -not $Snapshot.DisplayVersion -or -not $Snapshot.RegistrationId)) { throw 'Incomplete application evidence cannot be marked reliable.' }
    if ($Snapshot.Notes -is [string] -or $Snapshot.Notes -isnot [Collections.IEnumerable] -or @($Snapshot.Notes).Count -gt 100) { throw 'Invalid application capture notes.' }
    foreach ($note in $Snapshot.Notes) { if ($note -isnot [string] -or $note.Length -gt 8192) { throw 'Invalid application capture note.' } }
}

function Compare-PatchApplicationSnapshot {
    param($Before,$After,[string]$ExpectedVersion,[switch]$RequireSignedBaseline,[switch]$RequireValidSignature,[string]$ExpectedPublisher)
    Assert-PatchApplicationSnapshot $Before;Assert-PatchApplicationSnapshot $After
    if ($Before.ComputerName -ine $After.ComputerName -or $Before.DisplayName -ine $After.DisplayName) { throw 'Application snapshots must identify the same computer and application display name.' }
    if ([DateTimeOffset]::Parse($After.CapturedAtUtc) -le [DateTimeOffset]::Parse($Before.CapturedAtUtc)) { throw 'The after snapshot must be newer than the baseline.' }
    if ($Before.ComputerIdentity -and $After.ComputerIdentity -and $Before.ComputerIdentity -ine $After.ComputerIdentity) { throw 'Application snapshots identify different Windows machines.' }
    $checks=New-Object 'System.Collections.Generic.List[object]'
    function Add-AppCheck([string]$Name,[string]$Result,[string]$Detail) { $checks.Add([pscustomobject]@{Check=$Name;Result=$Result;Detail=$Detail}) }
    $beforeIntegrity=Get-PatchEvidenceState $Before;$afterIntegrity=Get-PatchEvidenceState $After
    foreach ($entry in @(@('Before',$beforeIntegrity),@('After',$afterIntegrity))) {
        if ($entry[1] -eq 'Modified') { Add-AppCheck ($entry[0]+' evidence integrity') Fail 'Loaded evidence was modified after verification.' }
        elseif ($entry[1] -notin @('InMemory','Verified')) { Add-AppCheck ($entry[0]+' evidence integrity') Review ('Loaded evidence is unverified: '+$entry[1]) }
    }
    if ($RequireSignedBaseline -and $beforeIntegrity -ne 'Verified') { Add-AppCheck 'Baseline signature policy' Review 'A baseline verified against the approved signer list is required.' }
    if (-not $Before.ComputerIdentity -or -not $After.ComputerIdentity) { Add-AppCheck 'Computer identity' Review 'Windows machine identity is unavailable.' }
    if ($RequireValidSignature -or $ExpectedPublisher) { Add-AppCheck 'Publisher policy' Review 'Application registration does not establish executable signature or signer identity. Use a service/file check for this policy.' }
    if ($Before.State -eq 'Installed' -and $After.State -eq 'Not found') { Add-AppCheck 'Application presence' Fail 'The previously registered application is no longer found by its exact display name. Check for removal or renaming.' }
    elseif ($Before.State -ne 'Installed' -or $After.State -ne 'Installed') { Add-AppCheck 'Application presence' Review ('Before: '+$Before.State+'; after: '+$After.State+'. A unique installed application is required in both captures.') }
    else { Add-AppCheck 'Application presence' Pass 'One matching machine-wide registration was found in both captures.' }
    if (-not $Before.SelectionReliable -or -not $After.SelectionReliable) { Add-AppCheck 'Collection' Review 'Application inventory is incomplete, ambiguous or missing version information.' }
    foreach ($note in @($Before.Notes)) { Add-AppCheck 'Before capture' Review $note }
    foreach ($note in @($After.Notes)) { Add-AppCheck 'After capture' Review $note }
    foreach ($field in @('RegistrationId','Publisher','InstallLocation')) {
        if ($Before.$field -ine $After.$field) { Add-AppCheck 'Application identity' Review ($field+' changed; confirm that this is the intended application upgrade.') }
    }
    if (-not $Before.RegistrationId -or -not $After.RegistrationId) { Add-AppCheck 'Application identity' Review 'The registration identity is incomplete.' }
    $old=([string]$Before.DisplayVersion).Trim();$new=([string]$After.DisplayVersion).Trim()
    if ([string]::IsNullOrWhiteSpace($old) -or [string]::IsNullOrWhiteSpace($new)) { Add-AppCheck 'Version change' Review 'DisplayVersion is unavailable in one or both captures.' }
    elseif (Test-PatchVersionEqual $old $new) { Add-AppCheck 'Version change' Review ('Registered version is unchanged ('+$new+'). This alone does not prove patch failure or success.') }
    else {
        $a=ConvertTo-PatchVersion $old;$b=ConvertTo-PatchVersion $new
        if ($null -ne $a -and $null -ne $b -and $b -lt $a) { Add-AppCheck 'Version change' Fail ('Registered version decreased: '+$old+' -> '+$new) }
        else { Add-AppCheck 'Version change' Pass ('Registered version changed: '+$old+' -> '+$new) }
    }
    if ([string]::IsNullOrWhiteSpace($ExpectedVersion)) { Add-AppCheck 'Target version' Review 'No expected version was supplied. The version change is recorded, but a particular patch cannot be confirmed.' }
    elseif ([string]::IsNullOrWhiteSpace($new)) { Add-AppCheck 'Target version' Review 'The registered version is unavailable.' }
    elseif (Test-PatchVersionEqual $new $ExpectedVersion) { Add-AppCheck 'Target version' Pass ('Registered version matches expected '+$ExpectedVersion) }
    else { Add-AppCheck 'Target version' Fail ('Expected '+$ExpectedVersion+'; registered '+$new) }
    $verdict=if (@($checks | Where-Object Result -eq Fail).Count) { 'Fail' } elseif (@($checks | Where-Object Result -eq Review).Count) { 'Review' } else { 'Pass' }
    $summary=if ($verdict -eq 'Pass') { 'Expected registered application version verified against the baseline.' } else { 'Review the registered application version comparison and check details.' }
    [pscustomobject][ordered]@{
        DocumentType='PatchValidatorReport';SchemaVersion=1;CreatedAtUtc=[DateTime]::UtcNow.ToString('o')
        Verdict=$verdict;Summary=$summary;VersionField='DisplayVersion';ExpectedVersion=$ExpectedVersion;ExpectedState='Same as before'
        Checks=@($checks.ToArray());Before=$Before;After=$After;RequireSignedBaseline=[bool]$RequireSignedBaseline
        RequireValidSignature=[bool]$RequireValidSignature;ExpectedPublisher=$ExpectedPublisher;BaselineVerification=$beforeIntegrity;AfterVerification=$afterIntegrity
        Scope='Machine-wide Programs and Features registration (32/64-bit). Does not establish binary integrity, runtime version, application health or CVE remediation. Excludes per-user, Store and portable applications.'
    }
}

function Import-PatchApplicationCsv {
    [CmdletBinding()] param([Parameter(Mandatory)][string]$Path)
    foreach ($row in @(Read-PatchCsv $Path @('DisplayName') @('DisplayName'))) { ConvertTo-PatchApplication ([pscustomobject]@{ApplicationName=$row.DisplayName}) }
}
function ConvertTo-PatchApplication($Application) {
    $name=[string](Get-PatchProperty $Application 'ApplicationName');$expected=[string](Get-PatchProperty $Application 'ExpectedVersion')
    if ([string]::IsNullOrWhiteSpace($name) -or $name.Length -gt 256 -or $name -match '[\x00-\x1f]') { throw 'ApplicationName must contain one exact application display name.' }
    if ($expected.Length -gt 8192 -or $expected -match '[\x00-\x1f]') { throw 'Invalid expected application version.' }
    [pscustomobject]@{TargetType='Application';ApplicationName=$name.Trim();ExpectedVersion=$expected.Trim();VersionField='DisplayVersion';ExpectedState='Same as before';VersionFile=''}
}
function New-PatchApplicationPlan {
    [CmdletBinding()] param([Parameter(Mandatory)][object[]]$Hosts,[Parameter(Mandatory)][object[]]$Applications)
    if ($Hosts.Count -eq 0 -or $Applications.Count -eq 0 -or ([long]$Hosts.Count * $Applications.Count) -gt 500) { throw 'Choose one or more hosts and applications, with at most 500 combinations.' }
    $seen=@{}
    foreach ($computer in $Hosts) {
        $name=if ($computer -is [string]) { $computer.Trim() } else { ([string](Get-PatchProperty $computer 'ComputerName')).Trim() }
        Assert-PatchHost $name
        foreach ($app in $Applications) {
            $source=if ($app -is [string]) { [pscustomobject]@{ApplicationName=$app} } else { $app }
            $clean=ConvertTo-PatchApplication $source
            $key=$name+'|'+$clean.ApplicationName
            if ($seen.ContainsKey($key)) { throw 'Duplicate host/application pair. Remove duplicate entries before capture.' };$seen[$key]=$true
            $clean | Add-Member ComputerName $name
            $clean
        }
    }
}
