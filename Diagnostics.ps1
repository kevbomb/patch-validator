# Structured diagnostics: never pass credentials, arguments, snapshots or raw exceptions.
function Write-PatchDiagnostic {
    param(
        [Parameter(Mandatory)][ValidateSet('GuiStarted','GuiClosed','GuiError','CliStarted','CliCompleted','CliError','CaptureStarted','CaptureCompleted','CaptureFailed','ItemCompleted','StopRequested')][string]$Event,
        [ValidateSet('Info','Warning','Error')][string]$Level='Info',
        [ValidateSet('','Preview','CaptureBefore','CaptureAfter','Before','After')][string]$Stage='',
        [ValidateSet('','Pending','Captured','Review','Error','Pass','Fail','Preview')][string]$Result='',
        [int]$Item=0,[long]$DurationMs=0,$Failure
    )
    try {
        $directory=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PatchValidator\Logs'
        [void][IO.Directory]::CreateDirectory($directory)
        $path=Join-Path $directory ('patch-validator-{0}-{1}.jsonl' -f [DateTime]::UtcNow.ToString('yyyy-MM-dd'),$PID)
        if((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -ge 5MB){throw 'Log size limit reached.'}
        $reason=''
        if($null -ne $Failure){$reason=Get-PatchErrorMessage $Failure}
        $record=[ordered]@{Utc=[DateTime]::UtcNow.ToString('o');ProcessId=$PID;PowerShell=$PSVersionTable.PSVersion.ToString();Event=$Event;Level=$Level;Stage=$Stage;Result=$Result;Item=$Item;DurationMs=$DurationMs;Reason=$reason}
        $line=ConvertTo-Json -InputObject $record -Compress
        [IO.File]::AppendAllText($path,$line+[Environment]::NewLine,(New-Object Text.UTF8Encoding($false)))
    } catch {
        # Logging must not turn a successful capture into a failure or print sensitive errors.
        Write-Warning 'Patch Validator could not write diagnostics. Check LocalAppData disk space, permissions, or the 5 MB daily per-process log limit.' -WarningAction Continue
    }
}
