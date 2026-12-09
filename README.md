# Patch Validator

Compare Windows services and installed applications before and after patching.
PowerShell GUI and command-line workflows support one computer or a CSV host list,
and one service/application or a CSV of display names. Collection is read-only:
Patch Validator does not install patches, change services, or configure WinRM.

**Version 0.6.1** binds batch evidence to the selected host. The unified GUI,
application inventory, command-line actions, automatically sized title, and
local troubleshooting logs were added in version 0.6.0.

## Requirements and launch

Use Windows PowerShell 5.1 or PowerShell 7 on Windows. The GUI requires a desktop
session. Follow your organization's script execution/signing policy.

The current development version is on `feature/security-and-csv-batch`
([pull request #1](https://github.com/kevbomb/patch-validator/pull/1)).

```powershell
git clone --branch feature/security-and-csv-batch https://github.com/kevbomb/patch-validator.git
cd patch-validator
powershell.exe -NoProfile -STA -File .\Start-PatchValidator.ps1
# PowerShell 7:
pwsh.exe -NoProfile -STA -File .\Start-PatchValidator.ps1
```

For an existing checkout, save your evidence and close the app, then switch to
the development branch and run `git pull --ff-only`. Reopen the app afterward.

## GUI workflow

1. Choose **Services** or **Installed applications**.
2. Choose **Single computer** or **Hosts CSV**, then **Single item** or **Names CSV**.
3. For a single item, optionally enter the expected patched version. Service mode also provides expected state, version field, and an optional component EXE/DLL path.
4. Click **1. Preview list**. Capture before becomes available after valid rows appear.
5. Configure security/credentials as needed. Click **2. Capture before**, review the results, and **Save baseline**.
6. Apply the patch through your normal process. Click **3. Capture after**, then **Export report**. After restarting the app, load the saved baseline and re-enter credentials first.

Select a row for evidence details. **Stop** cancels collection while retaining
completed results. Close the window normally rather than interrupting its console
with Ctrl+C. Use **New comparison** to change captured targets. Single-item
comparison criteria can be edited while idle and recalculate existing results.

| Input | Required CSV header | Example |
| --- | --- | --- |
| Computers | `ComputerName` | [hosts.csv](examples/hosts.csv) |
| Services | `DisplayName` | [services.csv](examples/services.csv) |
| Applications | `DisplayName` | [applications.csv](examples/applications.csv) |

Use exact display names and UTF-8 comma-separated files; quote names containing
commas. Every selected item is checked on every host, up to 500 combinations.
Names-only lists discover versions automatically but do not specify a target
patched version.

## Command line

The same launcher accepts `-Action` without opening the GUI.

```powershell
.\Start-PatchValidator.ps1 -Action Preview -ApplicationName 'Microsoft Edge'
.\Start-PatchValidator.ps1 -Action CaptureBefore -ApplicationName 'Microsoft Edge' -BaselinePath .\edge-baseline.json
# Apply the patch, then:
.\Start-PatchValidator.ps1 -Action CaptureAfter -BaselinePath .\edge-baseline.json -ReportPath .\edge-report.json
```

Use `-ServiceName` / `-ServicesCsv` or `-ApplicationName` / `-ApplicationsCsv`,
with `-ComputerName` / `-HostsCsv`. `-PromptCredential` prompts securely.
CaptureAfter reuses saved targets. Existing output files require explicit `-Force`.

Exit codes: **0** successful action, **1** execution/configuration error,
**2** Review/incomplete, **3** failed comparison. Before-capture success is not
patch-validation success. See the [CLI guide](docs/COMMAND-LINE.md) for signing,
expected versions, credentials, scripting and the module API.

## Results and limits

- **Pass:** available evidence satisfies the configured version and applicable service/restart checks.
- **Fail:** an expectation was not met, such as a target mismatch, version decrease, or unexpected service state.
- **Review:** evidence cannot confirm success, including a missing target version, unchanged metadata, ambiguous inventory, or an unverified saved baseline.

Unsigned saved baselines produce **Review** after loading. Configure evidence
signing and approved signer pins when authenticated audit evidence is required.
Batch results compare the selected host with the snapshot computer name. A
selected FQDN may match its short Windows computer name. IP-based targets can
still be captured, but their batch reports are **Review** because the snapshot
does not establish a binding between the computer name and selected IP address.

Application scans read machine-wide Programs and Features registrations in both
32-bit and 64-bit views. They exclude per-user, Store/MSIX, and portable apps.
Service scans discover executable or ServiceDll versions; generic wrappers may
need an explicit version file. No result proves application health or CVE
remediation. See [applications](docs/APPLICATIONS.md) and [batch usage](docs/BATCH.md).

## Remote access and credentials

The GUI and CLI default to Kerberos: use a server FQDN and an existing WinRM
configuration. For IP/local-account access, select Negotiate, supply credentials,
and use HTTPS with a valid matching server certificate. Default authentication
is an explicit legacy option. The app does not change TrustedHosts, listeners,
firewalls, or certificate checks.

Credentials are held in memory as PSCredential/SecureString and excluded from
baselines, reports, and application logs. Re-enter them after reopening the app.
Managed memory and external process/session recording are outside these
protections. Read the [enterprise guide](docs/ENTERPRISE.md) for transport,
signing and deployment policy.

## Troubleshooting logs

Both interfaces automatically write JSON Lines files under the Windows account
running the tool:

```text
%LOCALAPPDATA%\PatchValidator\Logs\patch-validator-YYYY-MM-DD-PID.jsonl
```

Open the folder:
```powershell
explorer.exe "$env:LOCALAPPDATA\PatchValidator\Logs"
```

Logs contain UTC timestamps, process ID, PowerShell version, workflow stages,
capture timings, results, and sanitized error categories. They exclude passwords,
credential objects, usernames, command arguments, raw exceptions, target names,
and snapshot contents. Match item numbers to the preview list; retain exported
reports for target/version evidence. Logs are not sent anywhere automatically.

Files remain until manually deleted. Each daily per-process file is capped at
approximately 5 MB; a final record may cross the limit. A logging failure emits
a console warning without stopping validation. External PowerShell transcripts
or session recording are separate from these logs.

## Documentation and testing

- [Command-line guide](docs/COMMAND-LINE.md)
- [Application scans](docs/APPLICATIONS.md) and [CSV batches](docs/BATCH.md)
- [Security review](SECURITY-REVIEW.md), [enterprise deployment](docs/ENTERPRISE.md), and [optional JEA design](docs/JEA.md)
- [Integration checklist](docs/INTEGRATION-TESTS.md), [validation record](docs/VALIDATION-RESULTS.md), and [changelog](CHANGELOG.md)

```powershell
powershell.exe -NoProfile -File .\tests\Run-Tests.ps1
powershell.exe -NoProfile -STA -File .\Start-PatchValidator.ps1 -SmokeTest
```

The suite requires Pester 3.4/4.x. **168 tests passed on PowerShell 5.1 and 7**.
GUI smoke tests passed, and the corrected header was inspected in a rendered
preview. Remote tests use mocks; live AD/HTTPS/JEA and full DPI coverage remain
deployment checks. No test installs patches or changes services.

Only generic CSV templates belong in Git. Operational lists, exported evidence,
logs, and generated previews should stay in approved local storage.
