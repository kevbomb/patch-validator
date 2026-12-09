Import-Module (Join-Path $PSScriptRoot '..\PatchValidator.psd1') -Force
function Assert-AppThrows([scriptblock]$Action) {
    $caught=$false;try { & $Action | Out-Null } catch { $caught=$true };$caught | Should Be $true
}
function New-AppFixture([switch]$After) {
    $item=[pscustomobject]@{
        SnapshotType='Application';SchemaVersion=1;CapturedAtUtc='2026-01-01T10:00:00Z';ComputerName='SERVER1'
        ComputerIdentity='11111111-1111-1111-1111-111111111111';DisplayName='Example Editor';State='Installed'
        DisplayVersion='1.0';Publisher='Example';InstallLocation='C:\Example';RegistrationId='HKLM|Registry64|Example'
        InventoryScope='Machine';MatchCount=1;SelectionReliable=$true;Notes=@()
    }
    if ($After) { $item.CapturedAtUtc='2026-01-01T11:00:00Z';$item.DisplayVersion='2.0' }
    return $item
}
# Load only bundled collector function definitions, so deterministic tests need no registry writes.
$collector=Join-Path $PSScriptRoot '..\Collect-Application.ps1'
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($collector,[ref]$tokens,[ref]$parseErrors)
foreach ($definition in $ast.FindAll({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst]},$false)) {
    . ([scriptblock]::Create($definition.Extent.Text))
}

Describe 'Installed application collection' {
    BeforeEach {
        $global:PatchAppInventory=[pscustomobject]@{Entries=@([pscustomobject]@{DisplayName='Example Editor';DisplayVersion='1.0';Publisher='Example';InstallLocation='C:\Example';RegistrationId='HKLM|Registry32|Example'});Notes=@();ComputerIdentity='11111111-1111-1111-1111-111111111111'}
        Mock Read-PatchApplicationRegistration { return $global:PatchAppInventory }
    }
    AfterEach { Remove-Variable -Scope Global -Name PatchAppInventory -ErrorAction SilentlyContinue }
    It 'captures the registered version without requiring a running process or service' {
        $s=Get-PatchApplicationCapture ' Example Editor '
        $s.State | Should Be Installed
        $s.DisplayVersion | Should Be '1.0'
        $s.RegistrationId | Should Be 'HKLM|Registry32|Example'
        $s.SelectionReliable | Should Be $true
        ($s.PSObject.Properties.Name -contains 'ServiceName') | Should Be $false
        Assert-MockCalled Read-PatchApplicationRegistration -Times 1 -Exactly -Scope It -ParameterFilter { $Name -eq 'Example Editor' }
    }
    It 'retains not-found evidence with explicit inventory coverage' {
        $global:PatchAppInventory.Entries=@()
        $s=Get-PatchApplicationCapture 'Missing'
        $s.State | Should Be 'Not found';$s.MatchCount | Should Be 0;$s.SelectionReliable | Should Be $false
        ($s.Notes -join ' ') | Should Match 'Per-user'
    }
    It 'does not choose among duplicate names in different registrations' {
        $global:PatchAppInventory.Entries=@($global:PatchAppInventory.Entries[0],$global:PatchAppInventory.Entries[0])
        $s=Get-PatchApplicationCapture 'Example Editor'
        $s.State | Should Be Ambiguous;$s.MatchCount | Should Be 2;$s.DisplayVersion | Should Be ''
    }
    It 'marks a missing registered version unreliable' {
        $global:PatchAppInventory.Entries[0].DisplayVersion=''
        $s=Get-PatchApplicationCapture 'Example Editor';$s.SelectionReliable | Should Be $false
        ($s.Notes -join ' ') | Should Match 'DisplayVersion'
    }
    It 'does not interpret partial inventory as proof of absence' {
        $global:PatchAppInventory.Entries=@();$global:PatchAppInventory.Notes=@('Inventory access denied.')
        (Get-PatchApplicationCapture 'Example Editor').State | Should Be Unavailable
    }
    It 'rejects invalid names before touching the registry' {
        Assert-AppThrows { Get-PatchApplicationCapture ' ' }
        Assert-AppThrows { Get-PatchApplicationCapture "Bad`nName" }
        Assert-MockCalled Read-PatchApplicationRegistration -Times 0 -Exactly -Scope It
    }
}

Describe 'Application CSV and target planning' {
    It 'supports one app or a list across one or many hosts' {
        @(New-PatchApplicationPlan @('one') @('App')).Count | Should Be 1
        $plan=@(New-PatchApplicationPlan @('one','two') @('App A','App B'))
        $plan.Count | Should Be 4;$plan[2].ComputerName | Should Be two;$plan[2].ApplicationName | Should Be 'App A'
        $plan[0].TargetType | Should Be Application
    }
    It 'reads a names-only CSV with quoted commas and Unicode' {
        $path=Join-Path $TestDrive 'apps.csv'
        [IO.File]::WriteAllText($path,"DisplayName`r`n`"Editor, Pro`"`r`nApp $([char]0x00e9)`r`n",(New-Object Text.UTF8Encoding($true)))
        $apps=@(Import-PatchApplicationCsv $path)
        $apps.Count | Should Be 2;$apps[0].ApplicationName | Should Be 'Editor, Pro'
        $apps[1].ApplicationName | Should Be ('App '+[char]0x00e9)
        $apps[0].ExpectedVersion | Should Be ''
    }
    It 'rejects extra columns, duplicates and unsupported headers' {
        $path=Join-Path $TestDrive 'apps.csv'
        foreach ($csv in @("DisplayName,ExpectedVersion`nApp,2.0","Name`nApp","DisplayName,DisplayName`nApp,App",'DisplayName')) {
            [IO.File]::WriteAllText($path,$csv);Assert-AppThrows { Import-PatchApplicationCsv $path }
        }
        Assert-AppThrows { New-PatchApplicationPlan @('a','A') @('App') }
        Assert-AppThrows { New-PatchApplicationPlan @('a') @('APP','app') }
    }
    It 'bounds batch size and rejects invalid hosts and empty names' {
        Assert-AppThrows { New-PatchApplicationPlan @('a') @(1..501 | ForEach-Object { 'App'+$_ }) }
        Assert-AppThrows { New-PatchApplicationPlan @('https://a') @('App') }
        Assert-AppThrows { New-PatchApplicationPlan @('a') @(' ') }
    }
}

Describe 'Application version comparison' {
    BeforeEach { $before=New-AppFixture;$after=New-AppFixture -After }
    It 'confirms the expected registered version without inventing service checks' {
        $report=Compare-PatchSnapshot $before $after -ExpectedVersion 2.0
        $report.Verdict | Should Be Pass;$report.VersionField | Should Be DisplayVersion
        @($report.Checks | Where-Object Check -eq 'Service state').Count | Should Be 0
    }
    It 'records a change but requires review when no target version is supplied' { (Compare-PatchSnapshot $before $after).Verdict | Should Be Review }
    It 'fails a target mismatch and a numeric downgrade' {
        (Compare-PatchSnapshot $before $after -ExpectedVersion 3.0).Verdict | Should Be Fail
        $after.DisplayVersion='0.9';(Compare-PatchSnapshot $before $after -ExpectedVersion 0.9).Verdict | Should Be Fail
    }
    It 'requires review for an unchanged version even if the target matches' {
        $after.DisplayVersion='1.0';(Compare-PatchSnapshot $before $after -ExpectedVersion 1.0).Verdict | Should Be Review
    }
    It 'compares vendor version strings literally and numeric versions numerically' {
        $after.DisplayVersion='2.0.0.0';(Compare-PatchSnapshot $before $after -ExpectedVersion 2.0).Verdict | Should Be Pass
        $after.DisplayVersion='2.0-beta';(Compare-PatchSnapshot $before $after -ExpectedVersion 2.0).Verdict | Should Be Fail
        (Compare-PatchSnapshot $before $after -ExpectedVersion '2.0-beta').Verdict | Should Be Pass
    }
    It 'distinguishes missing registrations from unavailable inventory' {
        $after.State='Not found';$after.MatchCount=0;$after.SelectionReliable=$false;$after.DisplayVersion='';$after.RegistrationId=''
        (Compare-PatchSnapshot $before $after).Verdict | Should Be Fail
        $after.State='Unavailable';(Compare-PatchSnapshot $before $after).Verdict | Should Be Review
    }
    It 'requires review when the registration or publisher changes' {
        $after.RegistrationId='HKLM|Registry64|NewProductCode';(Compare-PatchSnapshot $before $after -ExpectedVersion 2.0).Verdict | Should Be Review
        $after=New-AppFixture -After;$after.Publisher='Different';(Compare-PatchSnapshot $before $after -ExpectedVersion 2.0).Verdict | Should Be Review
    }
    It 'does not treat registry publisher text as an Authenticode signer' {
        (Compare-PatchSnapshot $before $after -ExpectedVersion 2.0 -RequireValidSignature).Verdict | Should Be Review
        (Compare-PatchSnapshot $before $after -ExpectedVersion 2.0 -ExpectedPublisher Example).Verdict | Should Be Review
    }
    It 'rejects mismatched application names, machine identity and old after captures' {
        $after.DisplayName='Other';Assert-AppThrows { Compare-PatchSnapshot $before $after }
        $after=New-AppFixture -After;$after.ComputerIdentity='22222222-2222-2222-2222-222222222222';Assert-AppThrows { Compare-PatchSnapshot $before $after }
        $after=New-AppFixture;Assert-AppThrows { Compare-PatchSnapshot $before $after }
    }
    It 'rejects inconsistent or malformed application evidence and service-specific criteria' {
        $after.MatchCount=2;Assert-AppThrows { Compare-PatchSnapshot $before $after }
        $after=New-AppFixture -After;$after.CapturedAtUtc='invalid';Assert-AppThrows { Compare-PatchSnapshot $before $after }
        $after=New-AppFixture -After;Assert-AppThrows { Compare-PatchSnapshot $before $after -VersionField FileVersion }
        Assert-AppThrows { Compare-PatchSnapshot $before $after -ExpectedState Running }
        $after.SnapshotType='Unsupported';Assert-AppThrows { Compare-PatchSnapshot $before $after }
    }
}

Describe 'Application evidence persistence' {
    BeforeEach {
        $path=Join-Path $TestDrive 'application.json';$before=New-AppFixture;$after=New-AppFixture -After
        $target=@(New-PatchApplicationPlan @('server1.example.com') @([pscustomobject]@{ApplicationName='Example Editor';ExpectedVersion='2.0'}))[0]
        $items=@([pscustomobject]@{Target=$target;Before=$before;After=$after})
    }
    It 'round trips application snapshots and batch baselines without losing registration identity' {
        Save-PatchSnapshot $before $path;$loaded=Read-PatchSnapshot $path
        $loaded.SnapshotType | Should Be Application;$loaded.RegistrationId | Should Be $before.RegistrationId
        $loaded.EvidenceVerification | Should Be Unsigned
        Save-PatchBatchBaseline $items $path;$loaded=@(Read-PatchBatchBaseline $path)
        $loaded[0].Target.ApplicationName | Should Be 'Example Editor';$loaded[0].Target.ComputerName | Should Be server1.example.com
        (Compare-PatchSnapshot $loaded[0].Before $after -ExpectedVersion 2.0).Verdict | Should Be Review
    }
    It 'whitelists application evidence and reports without credential properties' {
        $before | Add-Member Credential 'DummySecret';$target | Add-Member Password 'DummySecret'
        Save-PatchBatchBaseline $items $path;([IO.File]::ReadAllText($path)).Contains('DummySecret') | Should Be $false
        Save-PatchBatchReport $items $path;([IO.File]::ReadAllText($path)).Contains('DummySecret') | Should Be $false
        (Get-Content $path -Raw | ConvertFrom-Json).Verdict | Should Be Pass
        (Read-PatchBatchReport $path).Verdict | Should Be Review
    }
    It 'exports single application comparison reports with DisplayVersion' {
        $report=Compare-PatchSnapshot $before $after -ExpectedVersion 2.0
        Save-PatchReport $report $path
        $loaded=Read-PatchReport $path;$loaded.VersionField | Should Be DisplayVersion;$loaded.Before.DisplayName | Should Be 'Example Editor'
    }
    It 'retains failed application captures and rejects a mismatched target baseline' {
        $items[0].Before=$null;Save-PatchBatchBaseline $items $path
        $loaded=@(Read-PatchBatchBaseline $path);$loaded.Count | Should Be 1;($null -eq $loaded[0].Before) | Should Be $true
        Save-PatchBatchReport $loaded $path;(Read-PatchBatchReport $path).Verdict | Should Be Review
        $items[0].Before=$before;$target.ApplicationName='Wrong application';Assert-AppThrows { Save-PatchBatchBaseline $items $path }
        Save-PatchBatchReport $items $path;(Get-Content $path -Raw | ConvertFrom-Json).Verdict | Should Be Review
    }
    It 'prevents a Pass when the application snapshots belong to another host' {
        $items[0].Before.ComputerName='SERVER2'
        $items[0].After.ComputerName='SERVER2'
        Save-PatchBatchReport $items $path
        (Get-Content $path -Raw | ConvertFrom-Json).Verdict | Should Be Review
    }
    It 'verifies signed application evidence and detects changes after loading' {
        $key=New-Object Security.Cryptography.RSACng(2048)
        $request=New-Object Security.Cryptography.X509Certificates.CertificateRequest('CN=Application Test',$key,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $cert=$request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-1),[DateTimeOffset]::UtcNow.AddHours(1))
        try {
            Save-PatchBatchBaseline $items $path -SigningCertificate $cert -RequireSignature
            $loaded=@(Read-PatchBatchBaseline $path -TrustedSignerThumbprint $cert.Thumbprint -RequireSignature)
            $loaded[0].Before.EvidenceVerification | Should Be Verified;$loaded[0].After=$after
            Save-PatchBatchReport $loaded $path -SigningCertificate $cert -RequireSignature -RequireSignedBaseline
            (Read-PatchBatchReport $path -TrustedSignerThumbprint $cert.Thumbprint -RequireSignature).Verdict | Should Be Pass
            $loaded[0].Before.DisplayVersion='0.9'
            (Compare-PatchSnapshot $loaded[0].Before $after -ExpectedVersion 2.0).Verdict | Should Be Fail
            Assert-AppThrows { Save-PatchBatchBaseline $loaded $path -SigningCertificate $cert }
        } finally { $cert.Dispose();$key.Dispose() }
    }
}

Describe 'Application remote transport and failure isolation' {
    BeforeEach {
        $global:PatchAppRemoteArguments=$null
        Mock Invoke-Command -ModuleName PatchValidator { param($ComputerName,$ScriptBlock,$ArgumentList,$Authentication,$UseSSL,$SessionOption,$Credential,$ConfigurationName);$global:PatchAppRemoteArguments=$PSBoundParameters }
    }
    AfterEach { Remove-Variable -Scope Global -Name PatchAppRemoteArguments -ErrorAction SilentlyContinue }
    It 'uses the bundled application collector with names passed as data over the existing secure connection' {
        Get-PatchApplicationSnapshot 'Editor $(not-code)' -ComputerName server.example.com -Authentication Negotiate -UseSSL -ConfigurationName Endpoint
        $a=$global:PatchAppRemoteArguments
        $a.ArgumentList.Count | Should Be 1;$a.ArgumentList[0] | Should Be 'Editor $(not-code)'
        $a.ScriptBlock.ToString().Contains('Read-PatchApplicationRegistration') | Should Be $true
        $a.ScriptBlock.ToString().Contains('Editor $(not-code)') | Should Be $false
        $a.Authentication | Should Be Negotiate;$a.ConfigurationName | Should Be Endpoint
        $a.SessionOption.SkipCACheck | Should Be $false;$a.SessionOption.SkipCNCheck | Should Be $false
    }
    It 'retains Kerberos IP and Negotiate HTTPS restrictions for application scans' {
        Assert-AppThrows { Get-PatchApplicationSnapshot App -ComputerName 192.0.2.1 -Authentication Kerberos }
        Assert-AppThrows { Get-PatchApplicationSnapshot App -ComputerName server.example.com -Authentication Negotiate }
        Assert-MockCalled Invoke-Command -ModuleName PatchValidator -Times 0 -Exactly -Scope It
    }
    It 'returns a sanitized application failure without leaking credentials' {
        Mock Get-PatchApplicationSnapshot -ModuleName PatchValidator { throw 'password=DummySecret access denied' }
        $target=@(New-PatchApplicationPlan @('server.example.com') @('App'))[0]
        $result=Get-PatchBatchCapture $target -Connection @{CheckAuthenticode=$true;Authentication='Kerberos'}
        ($null -eq $result.Snapshot) | Should Be $true;$result.Error.Contains('DummySecret') | Should Be $false
        Assert-MockCalled Get-PatchApplicationSnapshot -ModuleName PatchValidator -Times 1 -Exactly -Scope It
    }
}
