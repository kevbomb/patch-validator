@{
    RootModule = 'PatchValidator.psm1'
    ModuleVersion = '0.6.1'
    GUID = 'd54bb3b4-4a59-4f86-bdd2-5909b9abced1'
    Author = 'Patch Validator contributors'
    Description = 'Read-only Windows service and installed application snapshots for before/after patch validation.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @('Get-PatchSnapshot', 'Compare-PatchSnapshot', 'Save-PatchSnapshot', 'Read-PatchSnapshot', 'Save-PatchReport', 'Read-PatchReport', 'Get-PatchSigningCertificate', 'Get-PatchErrorMessage', 'Import-PatchHostCsv', 'Import-PatchServiceCsv', 'New-PatchBatchPlan', 'Get-PatchBatchCapture', 'Save-PatchBatchBaseline', 'Read-PatchBatchBaseline', 'Compare-PatchBatchTarget', 'Save-PatchBatchReport', 'Read-PatchBatchReport', 'Get-PatchApplicationSnapshot', 'Import-PatchApplicationCsv', 'New-PatchApplicationPlan', 'Invoke-PatchValidation')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
