. (Join-Path (Split-Path $PSScriptRoot -Parent) 'EvidenceSecurity.ps1')
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Diagnostics.ps1')
Describe 'Safe troubleshooting diagnostics' {
    It 'writes structured records without exception secrets or invocation arguments' {
        $failure=$null
        try { throw 'password=TEST_SECRET_DO_NOT_LOG' } catch { $failure=$_ }
        $output=@(Write-PatchDiagnostic -Event CaptureFailed -Level Error -Failure $failure)
        $output.Count | Should Be 0
        $directory=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PatchValidator\Logs'
        $path=Join-Path $directory ('patch-validator-{0}-{1}.jsonl' -f [DateTime]::UtcNow.ToString('yyyy-MM-dd'),$PID)
        $line=Get-Content -LiteralPath $path | Select-Object -Last 1
        $line.Contains('TEST_SECRET_DO_NOT_LOG') | Should Be $false
        $record=$line | ConvertFrom-Json
        $record.Event | Should Be 'CaptureFailed'
        $record.Reason | Should Match 'Authentication or authorization'
        $record.ProcessId | Should Be $PID
    }
    It 'keeps working when the log reaches the size limit' {
        Mock Test-Path { $true }
        Mock Get-Item { [pscustomobject]@{Length=6MB} }
        $warnings=@()
        $output=@(Write-PatchDiagnostic -Event CaptureCompleted -WarningVariable warnings -WarningAction SilentlyContinue)
        $output.Count | Should Be 0
        $warnings.Count | Should Be 1
    }
}
