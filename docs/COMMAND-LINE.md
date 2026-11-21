# Command-line execution

Version 0.6 supports the same service/application plans, collectors, comparisons and evidence policy without opening Windows Forms. Use Windows PowerShell 5.1 or PowerShell 7 on Windows. Run `Start-PatchValidator.ps1` without `-Action` to open the unified GUI; with `-Action` to run in the console. `-STA` is only needed for the GUI.

## Select targets and preview

Choose one target option: `-ServiceName`, `-ServicesCsv`, `-ApplicationName` or `-ApplicationsCsv`. Choose `-ComputerName` (defaults to the current machine) or `-HostsCsv`. Names files contain only `DisplayName`; host files contain only `ComputerName`, using the same templates and 500-combination limit as the GUI.

```powershell
# One application on this computer. Preview does not connect or prompt for credentials.
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action Preview -ApplicationName 'Microsoft Edge'

# A list of applications on a list of hosts.
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action Preview -HostsCsv .\hosts.csv -ApplicationsCsv .\applications.csv

# One service on one server.
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action Preview -ComputerName app01.example.com -ServiceName 'Windows Event Log'

# Service lists use the same names-only format.
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action Preview -HostsCsv .\hosts.csv -ServicesCsv .\services.csv
```

For one service, `-ExpectedVersion`, `-VersionFile`, `-VersionField Auto|ProductVersion|FileVersion` and `-ExpectedState 'Same as before'|Running|Stopped|Paused` carry over from the GUI. For one application, `-ExpectedVersion` is available; the registered DisplayVersion is always used, with no service/file criteria. CSV lists retain default criteria and reject these additional settings instead of silently ignoring them.

## Before and after

```powershell
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action CaptureBefore -ApplicationName 'Microsoft Edge' -BaselinePath .\edge-baseline.json

# Apply the patch through your usual process, then:
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action CaptureAfter -BaselinePath .\edge-baseline.json -ReportPath .\edge-report.json
```

CaptureAfter takes its original hosts, item types, names and component paths from the saved baseline. Do not repeat or replace target inputs. Supply connection/security options again for remote collection. Older single-snapshot files are accepted as one-item baselines; their recorded computer name and component selection are preserved. Baseline and report paths must be different.

For a single-target baseline, you may supply an expected version during CaptureBefore or override `-ExpectedVersion` during CaptureAfter. Service VersionField/ExpectedState overrides are also allowed for one saved target. Multi-target plans retain their saved criteria. A name-only application list normally returns Review because it does not define the required patch version.

Captures run sequentially and continue after individual connection failures. A missing baseline remains visible and cannot pass. The console displays per-item states, versions and results; the JSON evidence contains detailed checks. CaptureBefore requires a baseline output path, and CaptureAfter requires a report output path. Output directories must already exist. Existing output files are preserved unless you explicitly use `-Force`. Ctrl+C interrupts a console run; an interrupted run may not have a complete output file, so rerun the relevant capture and inspect its results.

## Credentials and security

The default authentication is Kerberos, matching the GUI. Use FQDNs for explicit Kerberos. For an authorized IP/local-account connection, use certificate-validated HTTPS with Negotiate and explicit credentials:

```powershell
powershell.exe -NoProfile -File .\Start-PatchValidator.ps1 -Action CaptureBefore -ComputerName 192.0.2.25 -ServiceName 'Windows Event Log' -Authentication Negotiate -UseSSL -PromptCredential -BaselinePath .\service-baseline.json
```

`-PromptCredential` requests a credential through PowerShell; passwords are not command-line arguments. For automation, use the run account's authorized Windows identity or pass an existing PSCredential to the module function below. The tool does not save credentials. Explicit credentials must be supplied again for the after capture. `-ConfigurationName`, `-CheckAuthenticode`, `-RequireValidSignature`, `-ExpectedPublisher`, `-SigningCertificateThumbprint`, `-TrustedSignerThumbprint` and `-RequireSignedEvidence` are also supported. Executable signature policies have the same application-mode limitations as the GUI.

The unsigned examples above intentionally produce Review after loading their baseline. For authenticated audit evidence, configure an approved signing certificate and separately trusted signer thumbprints. Use `-SigningCertificateThumbprint` and `-RequireSignedEvidence` when capturing before; supply those plus `-TrustedSignerThumbprint` when capturing after. Signing keys stay in the current user's certificate store. Required signing is checked before collection. The existing [enterprise signing and transport requirements](ENTERPRISE.md) apply equally to the CLI.

## Exit codes and structured results

| Process exit code | Meaning |
| --- | --- |
| 0 | Preview completed, baseline captured without a collection Review/error, or after comparison passed |
| 1 | Invocation, evidence, configuration or output operation failed |
| 2 | Review/inconclusive, including unavailable captures or unverified evidence |
| 3 | At least one comparison failed |

**A successful CaptureBefore exit is not patch validation.** Evaluate CaptureAfter's exit code and evidence report. Use `powershell.exe -File` or `pwsh.exe -File` when relying on process exit codes; an outer PowerShell `-Command` wrapper can change their propagation. Only report a successful scheduled validation for exit 0 from CaptureAfter. Exported reports still need signature verification when consumed later.

For structured PowerShell objects and explicit control over your own script's exit behavior:

```powershell
Import-Module .\PatchValidator.psd1
$result = Invoke-PatchValidation -Action Preview -ComputerName app01.example.com -ServiceName 'Windows Event Log'
$result.Items | ForEach-Object { $_.Target }

# After a saved baseline exists:
$credential = Get-Credential
$result = Invoke-PatchValidation -Action CaptureAfter -BaselinePath .\service-baseline.json -ReportPath .\service-report.json -Credential $credential -Authentication Negotiate -UseSSL
$result.Items | Select-Object Result, Detail
# In a scheduled wrapper, propagate the result:
exit $result.ExitCode
```

`Invoke-PatchValidation` returns Action, Verdict, ExitCode, Items, BaselinePath and ReportPath. It throws on invocation/evidence/output failure; a wrapper should catch those errors and exit 1. The launcher sanitizes errors before printing them. There is no automatic log file; console redirection/transcripts are controlled by the calling environment and may record non-secret host/application metadata.
