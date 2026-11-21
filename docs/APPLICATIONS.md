# Installed application validation

Use this mode to replace manual before/after version checks in **Control Panel > Programs and Features**. The application does not have to run a Windows service or be open during capture.

## GUI workflow

1. Start `Start-PatchValidator.ps1` with `powershell.exe -NoProfile -STA -File .\Start-PatchValidator.ps1`. Version 0.6 opens the unified scanner directly; `Start-BatchValidator.ps1` is a compatible alternate GUI entry point.
2. At **What would you like to check?**, select **Installed applications**. Choose **Single computer** or **Hosts CSV**, containing one `ComputerName` column.
3. Enter the application's exact display name as shown in Programs and Features, or choose a CSV containing only `DisplayName`. A selected CSV overrides the single-application field. **Clear file** restores typed input. An optional **Expected version** is available for a single application.
4. Click **Preview list**. Each application will be checked on each host, up to 500 combinations. **Capture before** becomes available when a valid preview creates rows. Changing mode clears the old application/service inputs, preview and credentials.
5. Configure security/HTTPS and set credentials as needed, then **Capture before**. Review each row and resolve missing, ambiguous or unavailable baseline entries before patching. Credentials remain in memory and are not included in CSVs or evidence.
6. **Save baseline** before applying patches through your normal process. Targets and mode are locked after capture; **New comparison** unlocks them. Expected version remains editable for one captured target and recalculates its result. Saved unsigned baselines are marked unverified and require Review, as in service validation. For trusted audit evidence, configure signing and independently approved signer thumbprints before capture.
7. After patching, click **Capture after**. If restarting the tool, configure the original security/HTTPS policy, **Load baseline**, and re-enter credentials. The target type, application name and connection hostname are preserved in the baseline.
8. Review the before/after registered versions and presence state, select rows for details, and **Export report**. Stop/cancellation, per-item connection errors and continuation after failures work as for services.

## Application CSV

Use [examples/applications.csv](../examples/applications.csv) as a template and replace the names with your installed applications:

```csv
DisplayName
Microsoft Edge
Notepad++ (64-bit x64)
```

No version, executable, service, credential or additional columns are required or accepted. Matching is exact and case-insensitive; wildcard characters are treated literally. Quote names containing commas. Use comma-separated UTF-8 with a header; maximum 500 data rows and 1 MiB per CSV. Duplicate host/application pairs are rejected. A file is read at Preview list time; later file edits do not change a captured plan.

## Collection and scope

The bundled `Collect-Application.ps1` reads `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall` through explicit 32-bit and 64-bit registry views (only 32-bit on a 32-bit OS). It captures `DisplayVersion`, publisher text, install location, registry view/subkey identity and match count. Hidden system components and child entries with `ParentKeyName` are excluded. Registry keys are opened read-only and disposed after use.

Microsoft documents the uninstall [DisplayName/DisplayVersion registration fields](https://learn.microsoft.com/en-us/windows/win32/msi/uninstall-registry-key) and the separate [registry views](https://learn.microsoft.com/en-us/dotnet/api/microsoft.win32.registryview). This implementation does not query `Win32_Product`, which can trigger [Windows Installer consistency checks and repairs](https://learn.microsoft.com/en-us/troubleshoot/windows-server/admin-development/windows-installer-reconfigured-all-applications). It does not execute uninstall strings, repair commands or the applications themselves.

Coverage is **machine-wide classic application registrations**. Per-user installations, Store/MSIX packages, portable applications and unregistered software are excluded. Thus an app visible under your interactive user account may not be found by this scan. A Not found result describes this inventory scope, not every possible installation on the machine. Apps with a version embedded in their display name may be renamed by an upgrade; the tool flags the old name as missing instead of guessing a replacement.

Remote collection uses the existing WinRM policy with the bundled collector and application name as a data argument. It does not require Remote Registry and does not alter TrustedHosts, listeners or firewall policy. Explicit Kerberos needs DNS names; explicit Negotiate requires certificate-validated HTTPS. Restricted/JEA endpoints must authorize the appropriate server-side collection capability; see [JEA.md](JEA.md). There is no arbitrary command execution interface.

## Interpreting results

| Observation | Result |
| --- | --- |
| Version changed and matches an explicit expected version; identity and evidence checks pass | Pass for registered version validation |
| Version changed, but no expected version was provided | Review; the difference is recorded |
| Version unchanged | Review; some patches do not update registration metadata |
| After version differs from the expected version, or a numeric version decreased | Fail |
| Previously found application no longer has an exact matching registration | Fail; investigate removal or renaming |
| Multiple matching registrations, missing version or incomplete inventory | Review; no arbitrary match is selected |
| Registry subkey/view, publisher text or install location changed | Review; legitimate upgrades can change these identifiers |
| Baseline missing or a connection failed | Review/incomplete; never Pass |

Application presence appears as Installed, Not found, Ambiguous or Unavailable. It is not a running/stopped state. Numeric versions are compared numerically; vendor suffixes are preserved and compared literally. Names-only CSVs intentionally have no expected version and therefore cannot independently confirm a particular patch.

`DisplayVersion` is installer-maintained metadata, not proof of running code or file integrity. The snapshot does not hash an executable or verify its signature. A configured executable-signature/expected-signer policy therefore produces Review for application checks rather than accepting registry Publisher text as authentication. Evidence signing still authenticates saved application evidence under the existing signer policy. No version result proves application health, restart completion or CVE remediation. Avoid collecting while an installer is actively changing registrations: registry enumeration is not an atomic transaction.

## PowerShell API

For console execution of the entry script, including CSV selection and saved before/after capture, see [COMMAND-LINE.md](COMMAND-LINE.md). The lower-level API remains available as shown below.

```powershell
Import-Module .\PatchValidator.psd1
$before = Get-PatchApplicationSnapshot -ApplicationName 'Microsoft Edge'
# Apply the patch through your normal process, then:
$after = Get-PatchApplicationSnapshot -ApplicationName 'Microsoft Edge'
Compare-PatchSnapshot $before $after

$hosts = Import-PatchHostCsv .\examples\hosts.csv
$apps = Import-PatchApplicationCsv .\examples\applications.csv
$plan = @(New-PatchApplicationPlan -Hosts $hosts -Applications $apps)
$connection = @{ Authentication = 'Kerberos' }
$captures = @($plan | ForEach-Object { Get-PatchBatchCapture -Target $_ -Connection $connection })
```

`Get-PatchApplicationSnapshot` also accepts ComputerName, Credential, UseSSL, Authentication, ConfigurationName or an existing caller-owned PSSession. Application snapshots use `SnapshotType = Application`; service snapshots retain their existing schema. Both support the existing snapshot save/read functions, batch baseline/report functions and evidence-signing controls. Compare application snapshots with Auto or DisplayVersion; service state and embedded file-version criteria do not apply. Older module versions do not understand application evidence; use version 0.5.0 or newer.
