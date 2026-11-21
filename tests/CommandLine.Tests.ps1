Import-Module (Join-Path $PSScriptRoot '..\PatchValidator.psd1') -Force
function Assert-CliThrows([scriptblock]$Action){$caught=$false;try{& $Action | Out-Null}catch{$caught=$true};$caught | Should Be $true}
function New-CliSnapshot([switch]$After){
    $s=[pscustomobject]@{SnapshotType='Application';SchemaVersion=1;CapturedAtUtc='2026-01-01T10:00:00Z';ComputerName='SERVER1';ComputerIdentity='11111111-1111-1111-1111-111111111111';DisplayName='Example Editor';State='Installed';DisplayVersion='1.0';Publisher='Example';InstallLocation='C:\Example';RegistrationId='HKLM|Registry64|Example';InventoryScope='Machine';MatchCount=1;SelectionReliable=$true;Notes=@()}
    if($After){$s.CapturedAtUtc='2026-01-01T11:00:00Z';$s.DisplayVersion='2.0'};return $s
}
Describe 'Console launcher without desktop initialization' {
    It 'executes a preview from an MTA process without requiring GUI STA mode' {
        $launcher=Join-Path $PSScriptRoot '..\Start-PatchValidator.ps1'
        $native=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $output=& $native -NoProfile -MTA -File $launcher -Action Preview -ComputerName fixture.invalid -ApplicationName 'Example Editor' 2>&1
        $LASTEXITCODE | Should Be 0
        ($output -join ' ') | Should Match 'Example Editor'
        ($output -join ' ') | Should Match 'exit code 0'
    }
}
Describe 'Command-line planning and input validation' {
    BeforeEach {Mock Get-PatchBatchCapture -ModuleName PatchValidator {throw 'Preview must never collect'};Mock Get-Credential -ModuleName PatchValidator {throw 'Preview must never prompt'}}
    It 'previews one application without collecting or prompting for credentials' {
        $r=Invoke-PatchValidation -Action Preview -ComputerName server -ApplicationName 'Example Editor' -ExpectedVersion 2.0 -PromptCredential
        $r.ExitCode | Should Be 0;$r.Items.Count | Should Be 1;$r.Items[0].Target.ApplicationName | Should Be 'Example Editor'
        Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 0 -Exactly -Scope It
        Assert-MockCalled Get-Credential -ModuleName PatchValidator -Times 0 -Exactly -Scope It
    }
    It 'previews a service with all service-specific comparison settings' {
        $r=Invoke-PatchValidation -Action Preview -ComputerName server -ServiceName EventLog -VersionFile 'C:\example.dll' -VersionField FileVersion -ExpectedState Running -ExpectedVersion 2.0
        $r.Items[0].Target.VersionFile | Should Be 'C:\example.dll';$r.Items[0].Target.VersionField | Should Be FileVersion;$r.Items[0].Target.ExpectedState | Should Be Running
    }
    It 'combines CSV hosts with names-only application and service files' {
        $hosts=Join-Path $TestDrive 'hosts.csv';$names=Join-Path $TestDrive 'names.csv'
        [IO.File]::WriteAllText($hosts,"ComputerName`na`nb");[IO.File]::WriteAllText($names,"DisplayName`nOne`nTwo")
        (Invoke-PatchValidation -Action Preview -HostsCsv $hosts -ApplicationsCsv $names).Items.Count | Should Be 4
        (Invoke-PatchValidation -Action Preview -HostsCsv $hosts -ServicesCsv $names).Items.Count | Should Be 4
    }
    It 'rejects conflicting selections and application-inapplicable settings' {
        Assert-CliThrows {Invoke-PatchValidation -Action Preview -ComputerName a -HostsCsv x -ServiceName EventLog}
        Assert-CliThrows {Invoke-PatchValidation -Action Preview -ServiceName EventLog -ApplicationName App}
        Assert-CliThrows {Invoke-PatchValidation -Action Preview -ApplicationName App -VersionFile x}
        Assert-CliThrows {Invoke-PatchValidation -Action Preview -ServicesCsv x -ExpectedVersion 1.0}
        Assert-CliThrows {Invoke-PatchValidation -Action Preview}
    }
    It 'requires a baseline path for before and a distinct report path for after' {
        Assert-CliThrows {Invoke-PatchValidation -Action CaptureBefore -ServiceName EventLog}
        Assert-CliThrows {Invoke-PatchValidation -Action CaptureAfter -BaselinePath x -ReportPath x}
        Assert-CliThrows {Invoke-PatchValidation -Action CaptureAfter -BaselinePath x -ReportPath y -ComputerName a}
        Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 0 -Exactly -Scope It
    }
}
Describe 'Command-line capture and evidence workflow' {
    BeforeEach {
        $global:PatchCliSnapshot=New-CliSnapshot
        $id=[Guid]::NewGuid().ToString();$path=Join-Path $TestDrive ($id+'-baseline.json');$report=Join-Path $TestDrive ($id+'-report.json')
        Mock Get-PatchBatchCapture -ModuleName PatchValidator {
            param($Target,$Connection)
            if($Target.ComputerName -eq 'failed'){return [pscustomobject]@{Snapshot=$null;Error='Connection failed.'}}
            [pscustomobject]@{Snapshot=$global:PatchCliSnapshot;Error=$null}
        }
    }
    AfterEach {Remove-Variable -Scope Global -Name PatchCliSnapshot -ErrorAction SilentlyContinue}
    It 'captures a baseline and exports an unsigned comparison as Review' {
        $r=Invoke-PatchValidation -Action CaptureBefore -ComputerName server -ApplicationName 'Example Editor' -ExpectedVersion 2.0 -BaselinePath $path
        $r.Verdict | Should Be Captured;$r.ExitCode | Should Be 0
        $global:PatchCliSnapshot=New-CliSnapshot -After
        $r=Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report
        $r.Verdict | Should Be Review;$r.ExitCode | Should Be 2;$r.Items[0].After.DisplayVersion | Should Be '2.0'
        (Read-PatchBatchReport $report).Verdict | Should Be Review
    }
    It 'returns Fail for a known version mismatch and allows a single-target override' {
        Invoke-PatchValidation -Action CaptureBefore -ComputerName server -ApplicationName 'Example Editor' -ExpectedVersion 3.0 -BaselinePath $path | Out-Null
        $global:PatchCliSnapshot=New-CliSnapshot -After
        $r=Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report
        $r.ExitCode | Should Be 3;$r.Verdict | Should Be Fail
        $r=Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report -ExpectedVersion 2.0 -Force
        $r.ExitCode | Should Be 2
    }
    It 'retains failed targets and continues collecting other computers' {
        $hosts=Join-Path $TestDrive 'hosts.csv';[IO.File]::WriteAllText($hosts,"ComputerName`nfailed`nserver")
        $r=Invoke-PatchValidation -Action CaptureBefore -HostsCsv $hosts -ApplicationName 'Example Editor' -BaselinePath $path
        $r.ExitCode | Should Be 2;$r.Items[0].Result | Should Be Error;$r.Items[1].Result | Should Be Captured
        $global:PatchCliSnapshot=New-CliSnapshot -After
        $r=Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report
        $r.Items[0].Result | Should Be Review;($null -ne $r.Items[1].After) | Should Be $true
        Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 3 -Exactly -Scope It
    }
    It 'requires explicit Force before replacing output files' {
        [IO.File]::WriteAllText($path,'Keep me')
        Assert-CliThrows {Invoke-PatchValidation -Action CaptureBefore -ApplicationName 'Example Editor' -BaselinePath $path}
        [IO.File]::ReadAllText($path) | Should Be 'Keep me'
        Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 0 -Exactly -Scope It
    }
    It 'passes credentials and security settings only to the connection and preserves caller credentials' {
        $credential=New-Object Management.Automation.PSCredential('EXAMPLE\fixture',(ConvertTo-SecureString 'DummyPassword' -AsPlainText -Force))
        try {
            Invoke-PatchValidation -Action CaptureBefore -ComputerName server -ApplicationName 'Example Editor' -BaselinePath $path -Credential $credential -UseSSL -Authentication Negotiate -ConfigurationName Endpoint | Out-Null
            Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 1 -Scope It -ParameterFilter {$Connection.Credential.UserName -eq 'EXAMPLE\fixture' -and $Connection.UseSSL -and $Connection.Authentication -eq 'Negotiate' -and $Connection.ConfigurationName -eq 'Endpoint'}
            $credential.Password.Length | Should Be 13
            ([IO.File]::ReadAllText($path)).Contains('DummyPassword') | Should Be $false
            ([IO.File]::ReadAllText($path)).Contains('EXAMPLE') | Should Be $false
        }finally{$credential.Password.Dispose()}
    }
    It 'enforces required signing before contacting targets' {
        Assert-CliThrows {Invoke-PatchValidation -Action CaptureBefore -ApplicationName 'Example Editor' -BaselinePath $path -RequireSignedEvidence}
        Assert-MockCalled Get-PatchBatchCapture -ModuleName PatchValidator -Times 0 -Exactly -Scope It
    }
    It 'loads older single snapshots only when explicitly enabled and retains trust status' {
        Save-PatchSnapshot (New-CliSnapshot) $path
        Assert-CliThrows {Read-PatchBatchBaseline $path}
        $loaded=@(Read-PatchBatchBaseline $path -AllowSingleSnapshot)
        $loaded.Count | Should Be 1;$loaded[0].Before.EvidenceVerification | Should Be Unsigned
        $loaded[0].Target.ApplicationName | Should Be 'Example Editor'
        $global:PatchCliSnapshot=New-CliSnapshot -After
        (Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report -ExpectedVersion 2.0).ExitCode | Should Be 2
    }
    It 'returns Pass only for trusted evidence meeting all criteria' {
        $key=New-Object Security.Cryptography.RSACng(2048)
        $request=New-Object Security.Cryptography.X509Certificates.CertificateRequest('CN=CLI Test',$key,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $cert=$request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-1),[DateTimeOffset]::UtcNow.AddHours(1))
        $global:PatchCliCert=$cert
        Mock Get-PatchSigningCertificate -ModuleName PatchValidator {return [Security.Cryptography.X509Certificates.X509Certificate2]::new($global:PatchCliCert)}
        try{
            Invoke-PatchValidation -Action CaptureBefore -ComputerName server -ApplicationName 'Example Editor' -ExpectedVersion 2.0 -BaselinePath $path -RequireSignedEvidence -SigningCertificateThumbprint $cert.Thumbprint | Out-Null
            $global:PatchCliSnapshot=New-CliSnapshot -After
            $r=Invoke-PatchValidation -Action CaptureAfter -BaselinePath $path -ReportPath $report -RequireSignedEvidence -SigningCertificateThumbprint $cert.Thumbprint -TrustedSignerThumbprint $cert.Thumbprint
            $r.ExitCode | Should Be 0;$r.Verdict | Should Be Pass
            (Read-PatchBatchReport $report -TrustedSignerThumbprint $cert.Thumbprint -RequireSignature).Verdict | Should Be Pass
        }finally{$cert.Dispose();$key.Dispose();Remove-Variable -Scope Global -Name PatchCliCert -ErrorAction SilentlyContinue}
    }
    It 'adapts older single-service baselines without losing the selected component or trust state' {
        $snapshot=[pscustomobject]@{SchemaVersion=1;CapturedAtUtc='2026-01-01T10:00:00Z';ComputerName='SERVER1';ComputerIdentity='11111111-1111-1111-1111-111111111111';ServiceName='EventLog';DisplayName='Windows Event Log';State='Running';StartMode='Auto';ProcessId=100;ProcessStartedAtUtc='2026-01-01T09:00:00Z';ExecutablePath='C:\Windows\System32\svchost.exe';VersionPath='C:\Windows\System32\wevtsvc.dll';VersionSource='Service DLL';ProductName='Windows';CompanyName='Microsoft';ProductVersion='1.0';FileVersion='1.0';FileSha256=('A'*64);FileModifiedAtUtc='2026-01-01T08:00:00Z';SelectionReliable=$true;Notes=@()}
        Save-PatchSnapshot $snapshot $path
        $loaded=@(Read-PatchBatchBaseline $path -AllowSingleSnapshot)
        $loaded[0].Target.ServiceName | Should Be EventLog;$loaded[0].Target.VersionFile | Should Be $snapshot.VersionPath
        $loaded[0].Before.EvidenceVerification | Should Be Unsigned
        Assert-CliThrows {Read-PatchBatchBaseline $path -AllowSingleSnapshot -RequireSignature}
    }
}
