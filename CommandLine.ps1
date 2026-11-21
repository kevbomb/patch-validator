# The command-line workflow uses the same plans, collectors, comparison and evidence policy as the GUI.
function Invoke-PatchValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Preview','CaptureBefore','CaptureAfter')][string]$Action,
        [string]$ComputerName=$env:COMPUTERNAME,[string]$HostsCsv,
        [string]$ServiceName,[string]$ServicesCsv,[string]$ApplicationName,[string]$ApplicationsCsv,
        [string]$ExpectedVersion,[string]$VersionFile,
        [ValidateSet('Auto','ProductVersion','FileVersion')][string]$VersionField='Auto',
        [ValidateSet('Same as before','Running','Stopped','Paused')][string]$ExpectedState='Same as before',
        [string]$BaselinePath,[string]$ReportPath,[switch]$Force,
        [Management.Automation.PSCredential]$Credential,[switch]$PromptCredential,[switch]$UseSSL,
        [ValidateSet('Kerberos','Negotiate','Default')][string]$Authentication='Kerberos',[string]$ConfigurationName,
        [switch]$CheckAuthenticode,[switch]$RequireValidSignature,[string]$ExpectedPublisher,
        [string]$SigningCertificateThumbprint,[string[]]$TrustedSignerThumbprint,[switch]$RequireSignedEvidence
    )
    Write-PatchDiagnostic -Event CliStarted -Stage $Action
    if($PromptCredential -and $null -ne $Credential){throw 'Choose Credential or PromptCredential, not both.'}
    $selection=@('ComputerName','HostsCsv','ServiceName','ServicesCsv','ApplicationName','ApplicationsCsv','VersionFile')
    if($Action -eq 'CaptureAfter'){
        foreach($name in $selection){if($PSBoundParameters.ContainsKey($name)){throw 'CaptureAfter uses the saved baseline targets. Do not supply new hosts, applications, services or component paths.'}}
        if(-not $BaselinePath -or -not $ReportPath){throw 'CaptureAfter requires BaselinePath and ReportPath.'}
        if([IO.Path]::GetFullPath($BaselinePath) -ieq [IO.Path]::GetFullPath($ReportPath)){throw 'The report must not overwrite the baseline.'}
        $items=@(Read-PatchBatchBaseline $BaselinePath -TrustedSignerThumbprint $TrustedSignerThumbprint -RequireSignature:$RequireSignedEvidence -AllowSingleSnapshot)
        foreach($name in @('ExpectedVersion','VersionField','ExpectedState')){
            if($PSBoundParameters.ContainsKey($name)){
                if($items.Count -ne 1){throw 'Comparison overrides require a single-target baseline. Batch criteria come from the saved plan.'}
                if($name -ne 'ExpectedVersion' -and (Get-PatchProperty $items[0].Target 'TargetType') -eq 'Application'){throw 'Application comparison uses registered DisplayVersion and has no service state.'}
                $items[0].Target.$name=$PSBoundParameters[$name]
            }
        }
    }else{
        if($HostsCsv -and $PSBoundParameters.ContainsKey('ComputerName')){throw 'Choose ComputerName or HostsCsv, not both.'}
        $chosen=@(@($ServiceName,$ServicesCsv,$ApplicationName,$ApplicationsCsv) | Where-Object {-not [string]::IsNullOrWhiteSpace($_)})
        if($chosen.Count -ne 1){throw 'Choose exactly one of ServiceName, ServicesCsv, ApplicationName or ApplicationsCsv.'}
        if(($ServicesCsv -or $ApplicationsCsv) -and @(@('ExpectedVersion','VersionFile','VersionField','ExpectedState') | Where-Object {$PSBoundParameters.ContainsKey($_)}).Count){throw 'Names-only CSVs use automatic discovery and default criteria. Use a single item for explicit version/state criteria.'}
        if(($ApplicationName -or $ApplicationsCsv) -and @(@('VersionFile','VersionField','ExpectedState') | Where-Object {$PSBoundParameters.ContainsKey($_)}).Count){throw 'Application scans use registered versions and do not accept service/file settings.'}
        $hosts=if($HostsCsv){@(Import-PatchHostCsv $HostsCsv)}else{@($ComputerName)}
        if($ApplicationName -or $ApplicationsCsv){
            $apps=if($ApplicationsCsv){@(Import-PatchApplicationCsv $ApplicationsCsv)}else{@([pscustomobject]@{ApplicationName=$ApplicationName;ExpectedVersion=$ExpectedVersion})}
            $targets=@(New-PatchApplicationPlan -Hosts $hosts -Applications $apps)
        }else{
            $services=if($ServicesCsv){@(Import-PatchServiceCsv $ServicesCsv)}else{@([pscustomobject]@{ServiceName=$ServiceName;ExpectedVersion=$ExpectedVersion;VersionFile=$VersionFile;VersionField=$VersionField;ExpectedState=$ExpectedState})}
            $targets=@(New-PatchBatchPlan -Hosts $hosts -Services $services)
        }
        $items=@($targets | ForEach-Object {[pscustomobject]@{Target=$_;Before=$null;After=$null;Report=$null;Result='Pending';Detail='Ready for before capture.'}})
    }
    if($Action -eq 'Preview'){
        Write-PatchDiagnostic -Event CliCompleted -Stage $Action -Result Preview
        return [pscustomobject]@{Action=$Action;Verdict='Preview';ExitCode=0;Items=$items;BaselinePath=$null;ReportPath=$null}
    }
    if($Action -eq 'CaptureBefore' -and -not $BaselinePath){throw 'CaptureBefore requires BaselinePath so the baseline is retained before patching.'}
    $destination=if($Action -eq 'CaptureBefore'){$BaselinePath}else{$ReportPath}
    $full=[IO.Path]::GetFullPath($destination)
    if(-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($full))){throw 'The output directory must already exist.'}
    if((Test-Path -LiteralPath $full) -and -not $Force){throw 'The output file already exists. Choose a new path or deliberately use Force to replace it.'}
    $certificate=$null;$entered=$null
    try{
        if($SigningCertificateThumbprint){$certificate=Get-PatchSigningCertificate $SigningCertificateThumbprint}
        if($RequireSignedEvidence -and $null -eq $certificate){throw 'Signed evidence requires a signing certificate for this output.'}
        if($null -ne $certificate){Assert-PatchCertificate $certificate -Signing}
        if($PromptCredential){$entered=Get-Credential -Message 'Credentials for Patch Validator remote collection';if($null -eq $entered){throw 'Credential entry was cancelled.'};$Credential=$entered}
        $connection=@{Authentication=$Authentication;UseSSL=$UseSSL;ConfigurationName=$ConfigurationName;CheckAuthenticode=[bool]($CheckAuthenticode -or $RequireValidSignature -or $ExpectedPublisher)}
        if($null -ne $Credential){$connection.Credential=$Credential}
        $index=0
        foreach($item in $items){
            $index++
            Write-Progress -Activity 'Patch Validator' -Status ($Action+': '+$index+' of '+$items.Count) -PercentComplete ([int](100*$index/$items.Count))
            if($Action -eq 'CaptureAfter' -and $null -eq $item.Before){$item.Result='Review';$item.Detail='Baseline capture is unavailable; after capture skipped.';continue}
            $capture=Get-PatchBatchCapture -Target $item.Target -Connection $connection
            if($null -eq $capture.Snapshot){$item.Result='Error';$item.Detail=$capture.Error;continue}
            if($Action -eq 'CaptureBefore'){
                $item.Before=$capture.Snapshot;$item.Result='Captured';$item.Detail='Baseline collected.'
                if(-not $capture.Snapshot.SelectionReliable){$item.Result='Review';$item.Detail='Baseline collection requires review.'}
            }else{
                $item.After=$capture.Snapshot
                try{
                    $item.Report=Compare-PatchSnapshot $item.Before $item.After -ExpectedVersion $item.Target.ExpectedVersion -VersionField $item.Target.VersionField -ExpectedState $item.Target.ExpectedState -RequireSignedBaseline:$RequireSignedEvidence -RequireValidSignature:$RequireValidSignature -ExpectedPublisher $ExpectedPublisher
                    $item.Result=$item.Report.Verdict;$item.Detail=$item.Report.Summary
                }catch{$item.Report=$null;$item.Result='Review';$item.Detail=Get-PatchErrorMessage $_}
            }
        }
        if($Action -eq 'CaptureBefore'){
            Save-PatchBatchBaseline -Items $items -Path $full -SigningCertificate $certificate -RequireSignature:$RequireSignedEvidence
            $verdict=if(@($items | Where-Object Result -ne 'Captured').Count){'Review'}else{'Captured'}
        }else{
            Save-PatchBatchReport -Items $items -Path $full -SigningCertificate $certificate -RequireSignature:$RequireSignedEvidence -RequireSignedBaseline:$RequireSignedEvidence -RequireValidSignature:$RequireValidSignature -ExpectedPublisher $ExpectedPublisher
            $verdict=if(@($items | Where-Object Result -eq 'Fail').Count){'Fail'}elseif(@($items | Where-Object Result -ne 'Pass').Count){'Review'}else{'Pass'}
        }
        $logIndex=0; foreach($logItem in $items){$logIndex++;Write-PatchDiagnostic -Event ItemCompleted -Stage $Action -Item $logIndex -Result $logItem.Result}
        Write-PatchDiagnostic -Event CliCompleted -Stage $Action -Result $verdict
        $exitCode=if($verdict -eq 'Fail'){3}elseif($verdict -eq 'Review'){2}else{0}
        [pscustomobject]@{Action=$Action;Verdict=$verdict;ExitCode=$exitCode;Items=$items;BaselinePath=$BaselinePath;ReportPath=$ReportPath}
    }finally{
        Write-Progress -Activity 'Patch Validator' -Completed
        if($null -ne $entered){$entered.Password.Dispose()};$Credential=$null
        if($null -ne $certificate){$certificate.Dispose()}
    }
}
