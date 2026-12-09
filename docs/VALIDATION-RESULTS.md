# Local validation records

## v0.6.1 - batch host binding - 2026-12-09

The complete suite passed **168 tests, 0 failed, 0 skipped** on Windows PowerShell 5.1.26100.9444 and PowerShell 7.6.9. GUI smoke tests passed on both runtimes. New regressions confirm that service and application snapshots from a different computer cannot produce a successful batch report and that IP-based targets produce Review. These are local automated checks; live remote target naming and IP behavior remain deployment checks.

## v0.6.0 - unified GUI and command-line workflow - 2026-11-21

The complete suite passed **165 tests, 0 failed, 0 skipped** on Windows PowerShell 5.1.26100.9444 and PowerShell 7.6.6. The new console tests cover service/application previews, CSV combinations, invalid combinations, saved before/after capture, failed-host continuation, credential isolation, explicit overwrite controls, real CMS signed validation and legacy single-snapshot adaptation.

The unified GUI smoke test passed on both runtimes through the main launcher. It exercises actual background runspaces with fixture data, service and application paths, mode/source changes, empty-CSV rejection, service criteria, cancellation, result recalculation and loaded-baseline controls. Layouts were rendered and inspected. The corrected header was inspected in a rendered preview. Full interactive and multi-monitor/DPI coverage remains a deployment check. Two diagnostic tests verify secret exclusion and nonfatal handling of the log-size cap.

Real local CLI captures on PowerShell 7 and Windows PowerShell 5.1 read Microsoft Edge's machine-wide registration before and after without patching it. Its unchanged version and unsigned baseline correctly produced Review. A native Windows PowerShell `-File` invocation confirmed process exit 2 for that result; a `-Command` wrapper can remap script exit codes. PowerShell 5.1 also completed a console CSV preview without opening the GUI. No patch was installed or service changed. Remote transport and enterprise AD/HTTPS/JEA behavior remain deployment-specific and are not established by these local checks.

## v0.5.0 - installed application checks - 2026-11-21

The complete suite passed **148 tests, 0 failed, 0 skipped** on Windows PowerShell 5.1.26100.9444 and PowerShell 7.6.6. The 28 application tests cover collection outcomes, names-only CSVs, plan limits, version comparisons, identity mismatches, missing/ambiguous registrations, evidence serialization and real ephemeral RSA/CMS signing, mutation detection and mocked secure remoting dispatch.

Both GUI smoke checks passed on both runtimes. The batch smoke test additionally exercises mode switching, single-app and CSV preview, application capture in real background runspaces with simulated data, locked controls, and before/after registered versions displayed in the grid. The application layout was rendered and inspected. This does not establish every DPI/display configuration.

A real read-only local capture of Microsoft Edge on PowerShell 7 found one machine-wide registration, a nonempty registered DisplayVersion, reliable selection and no capture notes. No application was installed, repaired or patched during this validation. An actual patch cycle and live remote application capture were not tested. Enterprise AD/HTTPS/JEA validation remains deployment-specific; application registry collection has the same bundled-script/JEA constraints described in the existing guides.

## v0.4.0 — security hardening and display-name CSV batches

Before publication, the complete suite passed **120 tests, 0 failed, 0 skipped** on Windows PowerShell 5.1.26100.9444 and PowerShell 7.6.6. Both the single-target and batch GUI smoke checks passed on both runtimes. The batch queue tests use real background runspaces with simulated results to check per-item failure continuation, before/after association, cancellation and stale-result clearing. CSV tests cover the one-column `DisplayName` format, invalid extra columns and normal parsing; signature tests use real ephemeral RSA/CMS signatures.

No live multi-server AD/HTTPS/JEA validation was performed. The real local capture recorded below belongs to the security review. This release retains its integration limitations and adds the batch validation described in [BATCH.md](BATCH.md).

## v0.3.0 security review — 2026-11-15

Base revision: `5a8a84b661b093106dc016e34c15086328220728`. Changes identify themselves as module version 0.3.0.

Executed on Windows during this review:

| Check | Result |
| --- | --- |
| `powershell.exe -NoProfile -File .\tests\Run-Tests.ps1` | Windows PowerShell 5.1.26100.9444: **101 passed, 0 failed, 0 skipped**. Includes PowerShell syntax parsing. |
| `pwsh.exe -NoProfile -File .\tests\Run-Tests.ps1` | PowerShell 7.6.6: **101 passed, 0 failed, 0 skipped**. |
| GUI `-SmokeTest` | Passed under both runtimes. Checks real control initialization, defaults, credential clearing and settings disabled during capture. |
| Layout preview | Rendered and visually inspected main window and security dialog control layout. This is not full interactive/DPI coverage. |
| Real local `Get-PatchSnapshot -ServiceName EventLog -CheckAuthenticode` | Passed on PowerShell 7: Running service, Service DLL source, reliable selection, Windows machine identity present, 64-character SHA-256, Valid Authenticode status and signer metadata, no notes. Read-only capture. |
| Git whitespace check | Passed with Windows checkout line-ending normalization. |

The local capture does not establish collection success for a non-administrator domain account.

The suite retains the original 53 scenarios (with the intentional unsigned-baseline expectation updated) and adds 48. New coverage includes actual in-memory RSA/CMS round-trips, changed payload/signature rejection, unknown signers, weak/expired signing-key rejection, preservation of output on signing failure, untrusted legacy evidence, forged trust markers/verdicts, report integrity, credential-property exclusion, metadata contradictions, optional executable signatures, remoting dispatch and security controls.

Not executed: live AD Kerberos/NTLM telemetry, real WinRM HTTPS success/failure and revocation tests, actual remote PSSession reuse, JEA endpoint deployment, enterprise certificate-store key ACLs/provider compatibility, restricted-account collection, signing-pin deployment/rotation, production storage ACLs or application-specific patch/CVE validation. Remote and executable-signature failure tests use mocks; CMS cryptographic tests use real signatures. No tests installed certificates, modified Defender/WinRM/firewall policy, patched software or controlled services.

Run the [integration checklist](INTEGRATION-TESTS.md) in an authorized test environment before production approval. Retain the resulting deployment-specific evidence separately.
