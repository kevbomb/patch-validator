#requires -Version 5.1
[CmdletBinding()]
param(
    [switch]$SmokeTest, [string]$PreviewPath,
    [ValidateSet('Kerberos','Negotiate','Default')][string]$Authentication = 'Kerberos',
    [string]$ConfigurationName,
    [switch]$CheckAuthenticode, [switch]$RequireValidSignature, [string]$ExpectedPublisher,
    [string]$SigningCertificateThumbprint, [string[]]$TrustedSignerThumbprint,
    [switch]$RequireSignedEvidence,
    [ValidateSet('Preview','CaptureBefore','CaptureAfter')][string]$Action,
    [string]$ComputerName,[string]$HostsCsv,[string]$ServiceName,[string]$ServicesCsv,
    [string]$ApplicationName,[string]$ApplicationsCsv,[string]$ExpectedVersion,[string]$VersionFile,
    [ValidateSet('Auto','ProductVersion','FileVersion')][string]$VersionField,
    [ValidateSet('Same as before','Running','Stopped','Paused')][string]$ExpectedState,
    [string]$BaselinePath,[string]$ReportPath,[switch]$Force,[switch]$UseSSL,
    [Management.Automation.PSCredential]$Credential,[switch]$PromptCredential
)

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Patch Validator requires Windows.' }
. (Join-Path $PSScriptRoot 'Diagnostics.ps1')
if($Action){
    if($SmokeTest -or $PreviewPath){throw 'SmokeTest and PreviewPath are GUI diagnostics; do not combine them with Action.'}
    Import-Module (Join-Path $PSScriptRoot 'PatchValidator.psd1')
    try{
        $result=Invoke-PatchValidation @PSBoundParameters
        $result.Items | ForEach-Object {
            $name=if($_.Target.PSObject.Properties.Name -contains 'ApplicationName'){$_.Target.ApplicationName}else{$_.Target.ServiceName}
            $old='';$new=''
            if($_.Before){$old=if($_.Before.PSObject.Properties.Name -contains 'DisplayVersion'){$_.Before.DisplayVersion}elseif($_.Target.VersionField -eq 'FileVersion' -or -not $_.Before.ProductVersion){$_.Before.FileVersion}else{$_.Before.ProductVersion}}
            if($_.After){$new=if($_.After.PSObject.Properties.Name -contains 'DisplayVersion'){$_.After.DisplayVersion}elseif($_.Target.VersionField -eq 'FileVersion' -or -not $_.After.ProductVersion){$_.After.FileVersion}else{$_.After.ProductVersion}}
            $oldState=if($_.Before){$_.Before.State}else{''};$newState=if($_.After){$_.After.State}else{''}
            [pscustomobject]@{Computer=$_.Target.ComputerName;Item=$name;BeforeState=$oldState;BeforeVersion=$old;AfterState=$newState;AfterVersion=$new;Result=$_.Result;Detail=$_.Detail}
        }
        Write-Information ('Patch Validator: '+$result.Verdict+'; exit code '+$result.ExitCode) -InformationAction Continue
        exit $result.ExitCode
    }catch{
        Write-PatchDiagnostic -Event CliError -Level Error -Stage $Action -Failure $_
        # Avoid printing raw remoting exceptions or credentials into redirected console logs.
        Write-Error (Get-PatchErrorMessage $_) -ErrorAction Continue
        exit 1
    }
}
foreach($name in @('ComputerName','HostsCsv','ServiceName','ServicesCsv','ApplicationName','ApplicationsCsv','ExpectedVersion','VersionFile','VersionField','ExpectedState','BaselinePath','ReportPath','Force','UseSSL','Credential','PromptCredential')){
    if($PSBoundParameters.ContainsKey($name)){throw 'Supply Action Preview, CaptureBefore or CaptureAfter for command-line scan options.'}
}
$security = [pscustomobject]@{
    Authentication=$Authentication;ConfigurationName=$ConfigurationName
    CheckAuthenticode=[bool]($CheckAuthenticode -or $RequireValidSignature -or $ExpectedPublisher)
    RequireValidSignature=[bool]$RequireValidSignature;ExpectedPublisher=$ExpectedPublisher
    SigningCertificateThumbprint=$SigningCertificateThumbprint;TrustedSignerThumbprint=@($TrustedSignerThumbprint)
    RequireSignedEvidence=[bool]$RequireSignedEvidence
}


& (Join-Path $PSScriptRoot 'Start-BatchValidator.ps1') -Security $security -SmokeTest:$SmokeTest -PreviewPath $PreviewPath
