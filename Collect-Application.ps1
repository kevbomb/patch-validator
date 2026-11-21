#requires -Version 5.1
[CmdletBinding()] param([Parameter(Mandatory)][string]$ApplicationName)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2.0

function Read-PatchApplicationRegistration([string]$Name) {
    $entries=New-Object 'System.Collections.Generic.List[object]'
    $notes=New-Object 'System.Collections.Generic.List[string]'
    $identity=''
    $views=if ([Environment]::Is64BitOperatingSystem) { @('Registry64','Registry32') } else { @('Registry32') }
    foreach ($view in $views) {
        $root=$null;$uninstall=$null
        try {
            $root=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,[Microsoft.Win32.RegistryView]::$view)
            if (-not $identity) {
                $crypto=$root.OpenSubKey('SOFTWARE\Microsoft\Cryptography',$false)
                try { if ($null -ne $crypto) { $identity=[string]$crypto.GetValue('MachineGuid','') } } finally { if ($null -ne $crypto) { $crypto.Dispose() } }
            }
            $uninstall=$root.OpenSubKey('SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',$false)
            if ($null -eq $uninstall) { continue }
            foreach ($subkey in $uninstall.GetSubKeyNames()) {
                $key=$null
                try {
                    $key=$uninstall.OpenSubKey($subkey,$false)
                    if ($null -eq $key) { throw 'Registration disappeared during capture.' }
                    $displayName=[string]$key.GetValue('DisplayName','')
                    # Match literally; asterisk/brackets in names are never patterns.
                    if ($displayName.Trim() -ine $Name -or $key.GetValue('SystemComponent',0) -eq 1 -or $key.GetValue('ParentKeyName','')) { continue }
                    $entry=[ordered]@{DisplayName=$displayName.Trim();RegistrationId=('HKLM|'+$view+'|'+$subkey)}
                    foreach ($field in @('DisplayVersion','Publisher','InstallLocation')) {
                        $entry[$field]=[string]$key.GetValue($field,'',[Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                        if ($entry[$field].Length -gt 8192) { throw 'Registration metadata exceeds the size limit.' }
                    }
                    $entries.Add([pscustomobject]$entry)
                } catch {
                    if (-not $notes.Contains('Some application registrations could not be read; inventory may be incomplete.')) { $notes.Add('Some application registrations could not be read; inventory may be incomplete.') }
                } finally { if ($null -ne $key) { $key.Dispose() } }
            }
        } catch { $notes.Add(('Unable to read the machine-wide '+$view+' application inventory.')) }
        finally { if ($null -ne $uninstall) { $uninstall.Dispose() };if ($null -ne $root) { $root.Dispose() } }
    }
    if (-not $identity) { $notes.Add('Windows machine identity could not be read.') }
    [pscustomobject]@{Entries=@($entries.ToArray());Notes=@($notes.ToArray());ComputerIdentity=$identity}
}

function Get-PatchApplicationCapture([string]$Name) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name.Length -gt 256 -or $Name -match '[\x00-\x1f]') { throw 'Enter one exact application display name, up to 256 characters.' }
    $Name=$Name.Trim()
    $inventory=Read-PatchApplicationRegistration $Name
    $matches=@($inventory.Entries)
    $notes=@($inventory.Notes)
    $state=if ($notes.Count) { 'Unavailable' } elseif ($matches.Count -eq 0) { 'Not found' } elseif ($matches.Count -gt 1) { 'Ambiguous' } else { 'Installed' }
    $version='';$publisher='';$location='';$registration=''
    if ($matches.Count -eq 1) {
        $version=$matches[0].DisplayVersion;$publisher=$matches[0].Publisher
        $location=$matches[0].InstallLocation;$registration=$matches[0].RegistrationId
        if ([string]::IsNullOrWhiteSpace($version)) { $notes+='The application has no registered DisplayVersion.' }
    } elseif ($matches.Count -gt 1) { $notes+='Multiple registrations have this display name. No version was selected.' }
    else { $notes+='No matching machine-wide registration was found. Per-user, Store and portable applications are outside this scan.' }
    [pscustomobject][ordered]@{
        SnapshotType='Application';SchemaVersion=1;CapturedAtUtc=[DateTime]::UtcNow.ToString('o')
        ComputerName=$env:COMPUTERNAME;ComputerIdentity=$inventory.ComputerIdentity
        DisplayName=$Name;State=$state;DisplayVersion=$version;Publisher=$publisher
        InstallLocation=$location;RegistrationId=$registration;InventoryScope='Machine';MatchCount=$matches.Count
        SelectionReliable=($state -eq 'Installed' -and $notes.Count -eq 0);Notes=$notes
    }
}

Get-PatchApplicationCapture $ApplicationName
