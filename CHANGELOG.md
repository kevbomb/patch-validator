# Changelog

## 0.6.1

- Bind service and application batch snapshots to the selected computer before accepting a successful result. A selected FQDN can match the short Windows computer name in the snapshot.
- Mark IP-based batch reports for Review because a snapshot computer name alone cannot prove which IP address was contacted.
- Add regression tests for cross-host evidence and IP targets; 168 tests pass on Windows PowerShell 5.1 and PowerShell 7.

## 0.6.0

- Fix title clipping by measuring the header text in an automatic layout.
- Add local structured diagnostics for GUI and CLI stages, capture timing, results and sanitized errors. Exclude credentials and raw exception data; logging failures do not stop validation.

- Open the combined service/application scanner directly from the main launcher. Add prominent check-type and single/CSV selectors, conditional service fields, numbered capture actions, a larger results grid, result colors/counts and collection progress.
- Preserve expected service state, product/file version selection and optional component paths. Allow a single captured target's expected version/state criteria to be adjusted and compared again without rescanning.
- Load earlier single-service and application snapshots in the unified workflow, preserving evidence verification; new GUI/CLI saves use batch evidence even for one target.
- Add console `Preview`, `CaptureBefore` and `CaptureAfter` actions with single/CSV hosts and services/applications, credential prompting, existing security/signing options, explicit output replacement and documented exit codes. Export `Invoke-PatchValidation` for structured automation.
- Keep service/application collectors shared between GUI and CLI. Extend regression coverage to 165 tests, retain both PowerShell runtimes, and document command-line use.
- Ignore the local `App List` directory in addition to the existing operational-list folders.

## 0.5.0

- Add **Installed applications** to the batch GUI: one application or a names-only `DisplayName` CSV, independently of one computer or a hosts CSV.
- Read machine-wide 32/64-bit Programs and Features registration data using read-only registry access. Do not invoke Windows Installer, uninstall commands, or application executables. Per-user, Store and portable apps are outside this inventory.
- Capture registered versions, presence, match count, publisher text and registration identity. Flag duplicates, missing versions, partial inventory and identity changes for review; do not invent service/process checks for applications.
- Preserve credential, transport, cancellation, evidence signing and baseline/report workflows. Application snapshots have an explicit type; existing service baselines remain compatible. Registry publisher text never satisfies executable signer policy.
- Include the application CSV template, guide and 28 new tests. All 148 tests and both GUI smoke checks passed on PowerShell 5.1 and 7.6.6. A real local Microsoft Edge registration capture succeeded; live remote application collection still requires deployment validation.

## 0.4.0

This release combines enterprise security hardening and CSV batch validation. It preserves the single-computer/service GUI and read-only collector.

### Batch validation

- Select one computer or a `ComputerName` CSV, independently of one service or a `DisplayName` CSV. Service files contain display names only.
- Preview all host/service combinations before enabling Capture before. Iterate sequentially with progress, per-item results, cancellation and continuation after capture failures.
- Save/load batch baselines and export signed or unsigned batch reports using the existing evidence policy. Missing captures remain visible and cannot produce Pass.
- Include generic CSV templates and detailed workflow documentation. Local operational lists are excluded from Git.

### Security hardening

- Explicit Kerberos without an NTLM retry; HTTPS Negotiate with normal certificate validation; existing authorized remoting sessions and endpoint selection.
- RSA/SHA-256 CMS signatures for evidence, with separately configured trusted signer pins. Reject malformed or modified signatures and mark unsigned/untrusted imported evidence unverified.
- Optional Authenticode collection and exact expected-publisher policy; unsigned internal applications require Review rather than being labeled malicious.
- Machine/component identity checks, contradictory hash/version detection, missing-evidence safeguards and stronger export/credential handling.
- Enterprise jump-server, key/storage, optional JEA design and integration-test guides.

### Compatibility and limitations

- The GUI defaults to Kerberos; module Default authentication remains available for existing callers. IP/local-account connections can use Negotiate with verified HTTPS. Legacy Default is a deliberate policy choice.
- Old JSON baselines remain readable but unsigned imports produce Review. Older captures without machine identity also need Review. Signed JSON files contain a CMS envelope and must be read with the verification functions.
- Display-name-only service lists have no expected target version, so they cannot confirm a specific patch. The single-service workflow retains expected-version/component selection.
- Evidence pins are explicit trust, without automatic revocation or trusted timestamps. Authenticode trusts the collecting Windows system's policy. No result proves CVE remediation or application health.
- The collector is not directly compatible with NoLanguage JEA; the supplied guide describes a restricted server-side wrapper.

Validation: 120 Pester tests and both GUI smoke checks passed on Windows PowerShell 5.1 and PowerShell 7.6.6. Real enterprise remoting/TLS/JEA integration remains a deployment check. See [validation records](docs/VALIDATION-RESULTS.md).

## 0.2.0

Initial Windows Forms client, read-only local/remote service collection, credential entry, JSON snapshots/reports, version/hash comparison and process restart checks.
