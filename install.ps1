#Requires -Version 7.0

<#
.SYNOPSIS
Preview or explicitly apply one local RepoAgent installation.
.DESCRIPTION
PowerShell 7.4+ composes setup-v5 repository Agent-variable enrollment and private Docker startup.
Saved enrollment state retains its original setup version and approval location.
Inputs override saved launch choices; missing required inputs prompt unless
-NonInteractive. Without -Apply there are no image builds, containers or writes.
Existing own-App options remain available with -Authentication OwnApp.
.EXAMPLE
.\install.ps1 -Repository owner/repo -BrokerOrigin https://broker.example -Instance demo -NonInteractive
.EXAMPLE
.\install.ps1 -Repository owner/repo -BrokerOrigin https://broker.example -Instance demo -NonInteractive -Apply
.EXAMPLE
.\install.ps1 -Authentication OwnApp -Repository owner/repo -AppId 123 -KeyPath C:\keys\app.pem -Apply
.EXAMPLE
.\install.ps1 -Action Settings -Repository owner/repo -Setting REPOAGENT_MAX_ACTIVE_SESSIONS=4 -Apply
.EXAMPLE
.\install.ps1 -Action Settings -Repository owner/repo -MoveSettings -Apply
#>
[CmdletBinding()]
param(
    [ValidateSet('Install', 'Enroll', 'Revoke', 'Uninstall', 'Update', 'Reauthorize', 'Settings')][string]$Action = 'Install',
    [ValidateSet('Broker', 'OwnApp')][string]$Authentication,
    [string]$BrokerOrigin,
    [string]$StateDirectory,
    [ValidateSet('polling', 'webhook', 'polling-clone', 'webhook-clone', 'polling-settings', 'webhook-settings', 'polling-clone-settings', 'webhook-clone-settings', 'polling-images', 'webhook-images', 'polling-clone-images', 'webhook-clone-images', 'polling-settings-images', 'webhook-settings-images', 'polling-clone-settings-images', 'webhook-clone-settings-images')][string]$EnrollmentProfile,
    [switch]$Clone,
    # Read REPOAGENT_ repository settings: selects the explicit repository-settings profile
    # (runtime v3, Agent variables read) for Broker, or the direct-App flag for OwnApp.
    [switch]$RepositorySettings,
    [switch]$ImagePublishing,
    [string]$ApprovalStatePath,
    [string]$EnrollmentFile,
    [string]$GitHubEnvironment,
    [string]$ApprovalVariable,
    [ValidateSet('ActionsVariable', 'AgentVariable')][string]$ApprovalLocation,
    [string]$ExpectedValueSha256,
    [string]$ExpectedRepositoryId,
    [string]$ExpectedEnvironmentId,
    [switch]$Apply,
    [string]$Image,
    [switch]$Rollback,
    [string]$ImageManifest,
    [string]$DerivedDockerfile,
    [string[]]$BuildArg = @(),
    [string]$Repository,
    [string]$AppId,
    [Alias('DeviceId')][string]$EnrollmentId,
    [ValidateSet(4, 5)][int]$ControllerEnrollmentVersion = 5,
    [string]$KeyPath,
    [string]$CodexAuthPath,
    [string]$Instance = $(if ($env:REPOAGENT_INSTANCE) { $env:REPOAGENT_INSTANCE } else { 'default' }),
    [string]$InstallationId,
    [string]$MentionUser,
    [string]$DashboardCategory,
    [string]$Model,
    [ValidateSet('polling', 'fixed-url', 'quick-tunnel')][string]$Mode,
    [string]$PublicUrl,
    [string]$ListenPort,
    [string]$ReconcileInterval,
    [ValidateSet('live', 'cached', 'disabled')][string]$WebSearch,
    [ValidateSet('disabled', 'selected', 'all')][string]$ConnectedApps,
    [string[]]$AllowedApp,
    [switch]$DeviceLogin,
    [switch]$SkipBuild,
    [switch]$NoStart,
    [string[]]$Setting = @(),
    [string[]]$ClearSetting = @(),
    # Moves REPOAGENT_ settings from Actions variables to Agent variables (ADR 0012).
    [switch]$MoveSettings,
    [switch]$NonInteractive
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
if ($Action -eq 'Reauthorize') {
    Import-Module "$PSScriptRoot/scripts/local-runtime.psm1" -DisableNameChecking
    $options = @{}; foreach ($key in $PSBoundParameters.Keys) { $options[$key] = $PSBoundParameters[$key] }
    $options.Instance = $Instance
    Invoke-LocalReauthorization $options
    exit 0
}
if ($Action -eq 'Update') {
    Import-Module "$PSScriptRoot/scripts/local-runtime.psm1" -DisableNameChecking
    $options = @{} + $PSBoundParameters
    $options.Instance = $Instance
    Invoke-LocalUpdate $options
    exit 0
}
if ($Image -or $Rollback) { throw 'Image and Rollback require Action Update.' }
if ($Action -eq 'Settings') {
    # Post-installation repository configuration through host gh; no instance, Docker or enrollment state is used.
    & "$PSScriptRoot/scripts/repository-settings.ps1" -Repository $Repository -Setting $Setting -ClearSetting $ClearSetting `
        -Move:$MoveSettings -Apply:$Apply -NonInteractive:$NonInteractive
    exit $LASTEXITCODE
}
if ($Setting.Count -or $ClearSetting.Count -or $MoveSettings) { throw 'Setting, ClearSetting and MoveSettings require Action Settings.' }
if ($Action -in @('Install','Enroll')) {
    $selectedState = if ($StateDirectory) { $StateDirectory } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) ".repoagent/instances/$Instance" }
    if (Test-Path -LiteralPath (Join-Path $selectedState 'lifecycle.json')) { throw 'Selected instance is disabled or has unresolved lifecycle intent; use inspection or Uninstall retry.' }
    if ($Apply) {
        Import-Module "$PSScriptRoot/scripts/local-runtime.psm1" -DisableNameChecking
        $null = Initialize-LocalRuntime $Instance $(if ($env:REPOAGENT_IMAGE) { $env:REPOAGENT_IMAGE } else { 'repoagent:local' }) $false $false $selectedState
        Assert-LocalRuntimeAction $Action @()
    }
}
if ($Action -eq 'Enroll') {
    if ($GitHubEnvironment -or $ExpectedEnvironmentId) { throw 'Enroll uses a repository variable; Environment inputs are only for explicit legacy revoke.' }
    $enrollOptions = @{}
    if ($PSBoundParameters.ContainsKey('ControllerEnrollmentVersion')) { $enrollOptions.ControllerEnrollmentVersion = $ControllerEnrollmentVersion }
    if ($EnrollmentProfile) { $enrollOptions.Profile = $EnrollmentProfile }
    if ($ImagePublishing) {
        if ($EnrollmentProfile -and -not $EnrollmentProfile.EndsWith('-images', [StringComparison]::Ordinal)) { throw 'ImagePublishing requires an image enrollment profile.' }
        if (-not $EnrollmentProfile) { $enrollOptions.Profile = 'polling' + $(if ($Clone) { '-clone' } else { '' }) + $(if ($RepositorySettings) { '-settings' } else { '' }) + '-images' }
    }
    if ($ApprovalLocation) { $enrollOptions.ApprovalLocation = $ApprovalLocation }
    & "$PSScriptRoot/scripts/enroll-controller.ps1" @enrollOptions -Repository $Repository -BrokerOrigin $BrokerOrigin `
        -StateDirectory $StateDirectory -ApprovalVariable $ApprovalVariable `
        -Apply:$Apply -NonInteractive:$NonInteractive
    exit $LASTEXITCODE
}
if ($Action -eq 'Revoke') {
    $revokeOptions = @{}
    if ($ApprovalLocation) { $revokeOptions.ApprovalLocation = $ApprovalLocation }
    & "$PSScriptRoot/scripts/revoke-approval.ps1" @revokeOptions -Repository $Repository `
        -GitHubEnvironment $GitHubEnvironment -ApprovalVariable $ApprovalVariable `
        -ExpectedValueSha256 $ExpectedValueSha256 -ExpectedRepositoryId $ExpectedRepositoryId `
        -ExpectedEnvironmentId $ExpectedEnvironmentId -ApprovalStatePath $ApprovalStatePath `
        -EnrollmentFile $EnrollmentFile -Apply:$Apply -NonInteractive:$NonInteractive
    exit $LASTEXITCODE
}
if ($Action -eq 'Uninstall') {
    Import-Module "$PSScriptRoot/scripts/local-runtime.psm1" -DisableNameChecking
    try {
        $options = @{} + $PSBoundParameters
        $options.Instance = $Instance
        $outcome = Invoke-LocalUninstall $options
        $outcome | ConvertTo-Json -Depth 8 -Compress
        if ($outcome.result -eq 'partial') { exit 1 }
        exit 0
    } catch { Write-Warning 'Selected uninstall is unconfirmed. Preserve state and inspect ownership/binding before retrying.'; exit 1 }
}
$provided = $PSBoundParameters
$cli = Join-Path $PSScriptRoot 'repoagent.ps1'
$stage = 'validate the selected plan'
$diagnostic = 'Check the selected inputs and private saved state; nothing is repaired automatically.'
$oldInstance = $env:REPOAGENT_INSTANCE
$oldImage = $env:REPOAGENT_IMAGE
$oldStateDirectory = $env:REPOAGENT_STATE_DIRECTORY
$promptedRequired = $false
function Stop-Install([string]$Message) { $script:diagnostic = $Message; throw 'Installation stopped.' }
function Setting([string]$Name, [string]$Default = '', [switch]$Required) {
    $field = $Name.Substring(0, 1).ToLowerInvariant() + $Name.Substring(1)
    $value = if ($provided.ContainsKey($Name)) { [string]$provided[$Name] }
        elseif ($saved -and $saved.Contains($field)) { [string]$saved[$field] }
        else { $Default }
    if (-not $value -and $Required -and -not $NonInteractive) { $script:promptedRequired = $true; $value = Read-Host "Supply -$Name" }
    if (-not $value -and $Required) { Stop-Install "Supply -$Name, or use the original instance/state directory to resume." }
    if ($value -match '[\p{Cc}]') { Stop-Install "-$Name cannot contain control characters." }
    return $value
}
function Select-RepositoryContext {
    if ($promptedRequired -and -not $NonInteractive -and -not $provided.ContainsKey('Clone') -and -not $saved -and -not $approval -and
        -not (Test-Path -LiteralPath $enrollmentPath) -and -not (Test-Path -LiteralPath (Join-Path $StateDirectory 'recovery.json'))) {
        $answer = Read-Host 'Clone this repository for context and trust its instructions/configuration? [y/N]'
        $script:resolvedClone = $answer -in @('y', 'yes')
    }
}
function Input-File([string]$Path) {
    if ($Path -match '[,\r\n]' -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Install 'Selected input file is missing or has a path containing commas/newlines.' }
    $full = (Resolve-Path -LiteralPath $Path).ProviderPath
    $item = Get-Item -LiteralPath $full -Force
    while ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { Stop-Install 'Selected input paths cannot traverse links.' }
        $item = if ($item -is [IO.DirectoryInfo]) { $item.Parent } else { $item.Directory }
    }
    return $full
}
function Invoke-Runtime([string[]]$Arguments) {
    $global:LASTEXITCODE = 0
    & $cli @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { Stop-Install 'Runtime operation failed. Private enrollment and instance data are retained; retry the same installation.' }
}
function Show-Binding($Binding) {
    # Only bounded public identity fields are suitable for a transcript. The native
    # consumer remains responsible for validating the frozen credential itself.
    Assert-Text $Binding.enrollmentId '\A[A-Za-z0-9_-]{1,128}\z'
    Assert-Id $Binding.appId; Assert-Id $Binding.installationId
    Write-Host "Saved controller enrollment: $($Binding.enrollmentId); App: $($Binding.appId); installation: $($Binding.installationId); authorization is checked on Apply."
}
function Read-Document([string]$Path) {
    return Read-OperatorJson ([Text.Encoding]::UTF8.GetString((Read-PrivateFileBytes $Path))) -ControllerDocument
}
try {
    if ($PSVersionTable.PSVersion -lt [version]'7.4') { Stop-Install 'Guided Install requires PowerShell 7.4 or later for checked durable host state.' }
    if ($Instance -cnotmatch '^[a-z0-9][a-z0-9-]{0,40}$') { Stop-Install 'Instance must have 1–41 lowercase letters, digits or hyphens, starting with a letter or digit.' }
    if ($GitHubEnvironment -or $ExpectedEnvironmentId -or $EnrollmentFile -or $ApprovalStatePath) { Stop-Install 'Install uses its selected state directory. Use Enroll/Revoke or the supplied-enrollment runtime commands for those inputs.' }
    Import-Module "$PSScriptRoot/scripts/controller-enrollment.psm1" -DisableNameChecking
    Import-Module "$PSScriptRoot/scripts/private-file.psm1"
    . "$PSScriptRoot/scripts/image-input.ps1"
    if (-not $StateDirectory) { $StateDirectory = Join-Path ([Environment]::GetFolderPath('UserProfile')) ".repoagent/instances/$Instance" }
    $StateDirectory = [IO.Path]::GetFullPath($StateDirectory)
    if ($StateDirectory -match '[,\p{Cc}]') { Stop-Install 'State directory cannot contain commas or control characters.' }
    $launchPath = Join-Path $StateDirectory 'launch.json'
    $enrollmentPath = Join-Path $StateDirectory 'enrollment.json'
    $saved = if (Test-Path -LiteralPath $launchPath) { Read-Document $launchPath } else { $null }
    $fields = @('schemaVersion','instance','stateDirectory','authentication','repository','brokerOrigin','approvalVariable','enrollmentProfile',
        'imageManifest','imageManifestSha256','derivedDockerfile','derivedDockerfileSha256','runtimeImageId','appId','keyPath','installationId',
        'mentionUser','model','mode','publicUrl','listenPort','reconcileInterval','webSearch','codexAuthPath')
    if ($saved) {
        # Old launch records remain loadable; their tool-update choice is ignored.
        if ($saved.Contains('connectedApps')) { $fields += 'connectedApps' }
        if ($saved.Contains('allowedApps')) { $fields += 'allowedApps' }
        if ($saved.Contains('toolUpdates')) { $fields += 'toolUpdates' }
        if ($saved.Contains('clone')) { $fields += 'clone' }
        if ($saved.Contains('imagePublishing')) { $fields += 'imagePublishing' }
        if ($saved.Contains('repositorySettings')) { $fields += 'repositorySettings' }
        if ($saved.Contains('dashboardCategory')) { $fields += 'dashboardCategory' }
        if ($saved.Contains('launchState')) { $fields += 'launchState' }
        Assert-Fields $saved $fields
        if ($saved.Contains('allowedApps') -and ($saved.allowedApps -isnot [array] -or @($saved.allowedApps | Where-Object { $_ -isnot [string] -or $_ -match '[\p{Cc}]' }).Count)) { Stop-Install 'Invalid saved app allowlist; inspect the original state.' }
        if ($saved.schemaVersion -ne 1 -or $saved.instance -cne $Instance -or -not $(if ($IsWindows) { [StringComparer]::OrdinalIgnoreCase.Equals($saved.stateDirectory, $StateDirectory) } else { [StringComparer]::Ordinal.Equals($saved.stateDirectory, $StateDirectory) })) { Stop-Install 'Saved launch coordinates differ from the selected instance/state directory.' }
        foreach ($field in $fields | Where-Object { $_ -notin @('schemaVersion','launchState','allowedApps') }) {
            if ($saved[$field] -isnot [string] -or $saved[$field] -match '[\p{Cc}]') { Stop-Install 'Invalid saved launch choice; inspect the original state without discarding recovery files.' }
        }
    }
    # Older launch records have no clone selection and remain non-clone. This is
    # launch intent only; credential versions/profiles remain owned by enrollment.
    $savedClone = $saved -and $saved.Contains('clone') -and $saved.clone -ceq 'true'
    if ($saved -and $saved.Contains('clone') -and $saved.clone -cnotin @('true','false')) { Stop-Install 'Invalid saved clone selection.' }
    $resolvedClone = if ($provided.ContainsKey('Clone')) { [bool]$Clone } else { [bool]$savedClone }
    if ($saved -and $resolvedClone -ne [bool]$savedClone) { Stop-Install 'Changing clone authority requires a fresh instance and enrollment.' }
    # Likewise, older records have no repository-settings choice. Reading settings is a separate
    # authority (the explicit v3 broker profile or the direct-App flag); it is never added in place.
    $savedSettings = $saved -and $saved.Contains('repositorySettings') -and $saved.repositorySettings -ceq 'true'
    if ($saved -and $saved.Contains('repositorySettings') -and $saved.repositorySettings -cnotin @('true','false')) { Stop-Install 'Invalid saved repository-settings selection.' }
    $resolvedSettings = if ($provided.ContainsKey('RepositorySettings')) { [bool]$RepositorySettings } else { [bool]$savedSettings }
    if ($saved -and $resolvedSettings -ne [bool]$savedSettings) { Stop-Install 'Changing repository-settings authority requires a fresh instance and enrollment.' }
    $savedImages = $saved -and $saved.Contains('imagePublishing') -and $saved.imagePublishing -ceq 'true'
    if ($saved -and $saved.Contains('imagePublishing') -and $saved.imagePublishing -cnotin @('true','false')) { Stop-Install 'Invalid saved image-publishing selection.' }
    $resolvedImages = if ($provided.ContainsKey('ImagePublishing')) { [bool]$ImagePublishing } else { [bool]$savedImages }
    if ($saved -and $resolvedImages -ne [bool]$savedImages) { Stop-Install 'Changing image-publishing authority requires a fresh instance and enrollment.' }
    $Authentication = Setting Authentication $(if ($AppId -or $KeyPath) { 'OwnApp' } else { 'Broker' })
    if ($Authentication -notin @('Broker','OwnApp')) { Stop-Install 'Authentication must be Broker or OwnApp.' }
    $approvalPath = Join-Path $StateDirectory 'approval.json'
    $approval = if (Test-Path -LiteralPath $approvalPath) { Read-Document $approvalPath } else { $null }
    if ($approval) {
        if ($Authentication -ne 'Broker') { Stop-Install 'Existing controller enrollment requires Broker authentication; choose a fresh instance for OwnApp.' }
        # The enrollment command remains responsible for validating/recovering its document.
        foreach ($pair in @(@('Repository','repository'),@('BrokerOrigin','brokerOrigin'),@('ApprovalVariable','approvalVariable'),@('EnrollmentProfile','profile'))) {
            if (-not $provided.ContainsKey($pair[0]) -and (-not $saved -or -not $saved[$pair[0]])) { Set-Variable $pair[0] $approval[$pair[1]] }
        }
    }
    $Repository = Setting Repository $Repository -Required
    $Mode = Setting Mode 'polling'
    $resolvedProfile = ''
    $BrokerOrigin = Setting BrokerOrigin $BrokerOrigin
    # Saved names are reused; fresh setup v5 uses REPOAGENT_APPROVAL in Agent variables.
    $ApprovalVariable = Setting ApprovalVariable $(if ($ApprovalVariable) { $ApprovalVariable } else { (Get-ApprovalLocation -Location $ApprovalLocation).DefaultVariable })
    $AppId = Setting AppId
    $KeyPath = Setting KeyPath
    $InstallationId = Setting InstallationId
    $MentionUser = Setting MentionUser 'repoagent'
    $DashboardCategory = Setting DashboardCategory
    if ($DashboardCategory -and ($DashboardCategory.Length -gt 100 -or -not $DashboardCategory.Trim())) { Stop-Install 'DashboardCategory must name an existing Discussion category of at most 100 printable characters.' }
    $Model = Setting Model 'gpt-6.1-sol'
    $WebSearch = Setting WebSearch 'live'
    $ConnectedApps = Setting ConnectedApps 'disabled'
    $AllowedApp = if ($provided.ContainsKey('AllowedApp')) { @($provided.AllowedApp) }
        elseif ($ConnectedApps -eq 'selected' -and $saved -and $saved.Contains('allowedApps')) { @($saved.allowedApps) } else { @() }
    if ($ConnectedApps -cnotin @('disabled','selected','all') -or (($ConnectedApps -eq 'selected') -ne ($AllowedApp.Count -gt 0))) { Stop-Install 'ConnectedApps must be disabled, selected with AllowedApp, or all without AllowedApp.' }
    foreach ($app in $AllowedApp) {
        if ($app -ceq '_default' -or $app -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_-]{0,199}\z') { Stop-Install 'AllowedApp must contain stable app IDs (letters, digits, underscores or hyphens; maximum 200 characters).' }
    }
    $AllowedApp = @($AllowedApp | Sort-Object -Unique -CaseSensitive)
    $appPolicySource = if ($provided.ContainsKey('ConnectedApps') -or $provided.ContainsKey('AllowedApp')) { 'explicit' }
        elseif ($saved -and $saved.Contains('connectedApps')) { 'retained' } else { 'defaulted' }
    $PublicUrl = Setting PublicUrl
    $ListenPort = Setting ListenPort '8080'
    $ReconcileInterval = Setting ReconcileInterval '300'
    if ($Repository -cnotmatch '^[A-Za-z0-9_.-]{1,100}/[A-Za-z0-9_.-]{1,100}$' -or @($Repository.Split('/') | Where-Object { $_ -in @('.','..') }).Count) { Stop-Install 'Repository must be OWNER/REPO.' }
    if ($Mode -notin @('polling','fixed-url','quick-tunnel') -or $WebSearch -notin @('live','cached','disabled')) { Stop-Install 'Invalid runtime mode or web search choice.' }
    if (-not $Model -or ($MentionUser -and $MentionUser -cnotmatch '^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*$')) { Stop-Install 'Supply a model and a valid optional mention login without @.' }
    [long]$parsedInstallation = 0
    if ($InstallationId -and ($InstallationId -notmatch '^[1-9][0-9]*$' -or -not [long]::TryParse($InstallationId, [ref]$parsedInstallation))) { Stop-Install 'InstallationId must be a positive integer.' }
    if ($ListenPort -notmatch '^[0-9]{1,5}$' -or [int]$ListenPort -notin 1..65535 -or $ReconcileInterval -notmatch '^[1-9][0-9]{0,8}$') { Stop-Install 'ListenPort must be 1–65535 and ReconcileInterval a positive integer.' }
    if ($Mode -eq 'fixed-url') { $PublicUrl = Setting PublicUrl -Required; $PublicUrl = Get-BrokerOrigin $PublicUrl }
    if ($Authentication -eq 'Broker') {
        if ($KeyPath -or $provided.ContainsKey('AppId')) { Stop-Install 'Broker and own-App key/App selectors cannot be combined.' }
        $BrokerOrigin = Setting BrokerOrigin $BrokerOrigin -Required
        $BrokerOrigin = Get-BrokerOrigin $BrokerOrigin
        Select-RepositoryContext
        $expectedProfile = if ($resolvedClone) { if ($Mode -eq 'polling') { 'polling-clone' } else { 'webhook-clone' } } else { 'polling' }
        if ($resolvedSettings) { $expectedProfile += '-settings' }
        if ($resolvedImages) { $expectedProfile += '-images' }
        $resolvedProfile = Setting EnrollmentProfile $(if ($EnrollmentProfile) { $EnrollmentProfile } else { $expectedProfile })
        if ($resolvedProfile -cne $expectedProfile -or (-not $resolvedClone -and $Mode -ne 'polling')) {
            Stop-Install 'Mode and clone selection must match the enrollment profile; ordinary guided setup supports polling only.'
        }
        if (($resolvedClone -or $resolvedSettings -or $resolvedImages) -and $approval -and $approval.profile -cne $expectedProfile) { Stop-Install 'Changing clone, repository-settings or image-publishing authority requires a fresh instance and enrollment.' }
        $ApprovalVariable = $ApprovalVariable.ToUpperInvariant()
        $enrollOptions = @{ Repository=$Repository; BrokerOrigin=$BrokerOrigin; ApprovalVariable=$ApprovalVariable; Profile=$resolvedProfile; StateDirectory=$StateDirectory; NonInteractive=$true }
        if ($PSBoundParameters.ContainsKey('ControllerEnrollmentVersion')) { $enrollOptions.ControllerEnrollmentVersion = $ControllerEnrollmentVersion }
        if ($ApprovalLocation) { $enrollOptions.ApprovalLocation = $ApprovalLocation }
        $global:LASTEXITCODE = 0
        & "$PSScriptRoot/scripts/enroll-controller.ps1" @enrollOptions | Out-Host
        if ($LASTEXITCODE -ne 0) { Stop-Install 'Controller enrollment plan failed. Check the selected coordinates/private state; no runtime work was attempted.' }
    } else {
        if ($BrokerOrigin -or $provided.ContainsKey('ApprovalVariable') -or $provided.ContainsKey('EnrollmentProfile') -or $provided.ContainsKey('ApprovalLocation')) { Stop-Install 'OwnApp cannot use broker enrollment selectors.' }
        $AppId = Setting AppId -Required; $KeyPath = Input-File (Setting KeyPath -Required)
        Select-RepositoryContext
        if ($AppId -cnotmatch '^(?:[0-9]+|Iv[A-Za-z0-9.]+)$') { Stop-Install 'Supply an App ID or client ID, not a token.' }
        $ApprovalVariable = ''; $resolvedProfile = ''
    }
    foreach ($field in @('authentication','repository','brokerOrigin','appId','keyPath')) {
        $selected = Get-Variable $field -ValueOnly
        if ($saved -and $saved[$field] -cne $selected) { Stop-Install 'Changing saved repository, authentication or App binding requires a fresh instance.' }
    }
    $ImageManifest = Input-File (Setting ImageManifest (Join-Path $PSScriptRoot 'image/default.json'))
    $software = Read-ImageInput $ImageManifest
    $manifestHash = (Get-FileHash -LiteralPath $ImageManifest -Algorithm SHA256).Hash.ToLowerInvariant()
    $DerivedDockerfile = Setting DerivedDockerfile
    if ($DerivedDockerfile) { $DerivedDockerfile = Input-File $DerivedDockerfile }
    if ($BuildArg.Count -and -not $DerivedDockerfile) { Stop-Install 'BuildArg requires DerivedDockerfile.' }
    $derivedHash = if ($DerivedDockerfile) { (Get-FileHash -LiteralPath $DerivedDockerfile -Algorithm SHA256).Hash.ToLowerInvariant() } else { '' }
    if ($saved -and ($saved.imageManifestSha256 -cne $manifestHash -or $saved.derivedDockerfileSha256 -cne $derivedHash)) { Stop-Install 'Image inputs changed since the saved plan. Choose a fresh instance for different image choices.' }
    $runtimeImageId = if ($saved) { $saved.runtimeImageId } else { '' }
    if ($runtimeImageId -and $runtimeImageId -cnotmatch '^sha256:[a-f0-9]{64}$') { Stop-Install 'Invalid saved immutable image ID.' }
    $image = if ($runtimeImageId) { $runtimeImageId } elseif ($oldImage) { $oldImage } else { 'repoagent:local' }
    $hasCredentials = $false
    $dockerReady = $false
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        $os = & docker info --format '{{.OSType}}' 2>$null
        $dockerReady = $LASTEXITCODE -eq 0 -and $os -eq 'linux'
    }
    if ($dockerReady) {
        if ((& docker inspect --format '{{.State.Running}}' "repoagent-$Instance" 2>$null) -eq 'true' -and $Apply) { Stop-Install 'Stop this instance with repoagent.ps1 before applying; its data will be retained.' }
        # Read only: owned labels recover an interrupted launch-ID save without creating mounts.
        foreach ($storage in @('config','credentials','workspace','history','state','tools','enrollment')) {
            $name = "repoagent-$Instance-$storage"
            $names = @(& docker volume ls --filter "name=^$name`$" --format '{{.Name}}')
            if ($LASTEXITCODE -ne 0) { Stop-Install 'Cannot inspect selected Docker storage.' }
            if ($names -notcontains $name) { continue }
            if ($storage -eq 'config' -and -not $saved -and -not $provided.ContainsKey('MentionUser')) {
                # A volume-only legacy setup has no host setting to read during preview.
                $MentionUser = ''
            }
            if ($storage -eq 'credentials') { $hasCredentials = $true }
            $labels = (& docker volume inspect --format '{{json .Labels}}' $name) | ConvertFrom-Json -AsHashtable
            if ($LASTEXITCODE -ne 0) { Stop-Install 'Cannot inspect selected volume ownership.' }
            if ($Authentication -eq 'Broker') {
                if (-not $labels -or $labels['io.repoagent.owner'] -ne 'private-runtime-v1' -or $labels['io.repoagent.instance'] -cne $Instance -or $labels['io.repoagent.storage'] -cne $storage -or $labels['io.repoagent.image'] -cnotmatch '^sha256:[a-f0-9]{64}$') { Stop-Install 'Conflicting or legacy Docker storage; choose a fresh instance.' }
                $storageImage = if ($saved.launchState) { $saved.launchState.storageOriginImage } else { $runtimeImageId }
                if ($storageImage -and $storageImage -cne $labels['io.repoagent.image']) { Stop-Install 'Saved image conflicts with owned Docker storage.' }
                if (-not $saved.launchState) { $runtimeImageId = $labels['io.repoagent.image']; $image = $runtimeImageId }
            } elseif ($labels -and $labels['io.repoagent.owner'] -eq 'private-runtime-v1') { Stop-Install 'Broker storage cannot be used for OwnApp.' }
        }
    }
    if ($Apply -and -not $dockerReady) { Stop-Install 'Start Docker Desktop with Linux containers, then retry.' }
    $build = -not $SkipBuild -and -not $runtimeImageId
    if (-not $build -and $dockerReady) {
        $id = & docker image inspect --format '{{.Id}}' $image 2>$null
        if ($LASTEXITCODE -ne 0 -or $id -cnotmatch '^sha256:[a-f0-9]{64}$') { Stop-Install 'Selected existing controller image is unavailable; build it first or omit SkipBuild on a fresh instance.' }
        $runtimeImageId = $id; $image = $id
    }
    $authHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex' }
    $detectedAuth = Join-Path $authHome 'auth.json'
    $CodexAuthPath = Setting CodexAuthPath $(if (Test-Path -LiteralPath $detectedAuth -PathType Leaf) { $detectedAuth } else { '' })
    if (-not $CodexAuthPath -and -not $hasCredentials -and -not $DeviceLogin) { $CodexAuthPath = Setting CodexAuthPath '' -Required }
    if ($DeviceLogin) { $CodexAuthPath = '-' }
    if ($CodexAuthPath -and $CodexAuthPath -ne '-' -and (-not $hasCredentials -or $provided.ContainsKey('CodexAuthPath'))) { $CodexAuthPath = Input-File $CodexAuthPath }
    if (-not $hasCredentials -and (-not $CodexAuthPath -or $CodexAuthPath -eq '-') -and -not $DeviceLogin) { Stop-Install 'Supply -CodexAuthPath for an existing sign-in, or explicitly select interactive -DeviceLogin.' }
    if ($NonInteractive -and $DeviceLogin) { Stop-Install 'DeviceLogin requires interactive Apply; supply CodexAuthPath or reuse container credentials.' }
    $baseImage = if ($software.Contains('baseImage')) { $software.baseImage.reference } else {
        $match = [regex]::Match((Get-Content "$PSScriptRoot/scripts/compose-image.py" -Raw), "(?m)^RUNTIME = '([^']+)'\r?$")
        if (-not $match.Success) { Stop-Install 'Cannot read the maintained base image selection.' }; $match.Groups[1].Value
    }
    $plan = [ordered]@{ imagePublishing=$(if ($resolvedImages) { 'true' } else { 'false' }); clone=$(if ($resolvedClone) { 'true' } else { 'false' }); repositorySettings=$(if ($resolvedSettings) { 'true' } else { 'false' }); schemaVersion=1; instance=$Instance; stateDirectory=$StateDirectory; authentication=$Authentication; repository=$Repository;
        brokerOrigin=$BrokerOrigin; approvalVariable=$ApprovalVariable; enrollmentProfile=$resolvedProfile; imageManifest=$ImageManifest;
        imageManifestSha256=$manifestHash; derivedDockerfile=$DerivedDockerfile; derivedDockerfileSha256=$derivedHash; runtimeImageId=$runtimeImageId;
        appId=$AppId; keyPath=$KeyPath; installationId=$InstallationId; mentionUser=$MentionUser; model=$Model; mode=$Mode; publicUrl=$PublicUrl;
        listenPort=$ListenPort; reconcileInterval=$ReconcileInterval; webSearch=$WebSearch; connectedApps=$ConnectedApps; allowedApps=@($AllowedApp); codexAuthPath=$CodexAuthPath;
        dashboardCategory=$DashboardCategory }
    if ($saved.launchState) {
        if ($Apply) { Assert-LocalRuntimeAction Install @() $plan }
        $plan['launchState'] = $saved.launchState
    }
    Write-Host "Instance: $Instance; repository: $Repository; authentication: $Authentication; mode: $Mode"
    Write-Host "Mention account: $(if ($MentionUser) { "@$MentionUser" } else { 'disabled' })."
    Write-Host "Dashboard: $(if ($DashboardCategory) { $DashboardCategory } else { 'disabled' })."
    if ($resolvedImages) { Write-Host "Image publishing: explicit repository-wide Contents write. The asset branch does not restrict token authority. Fresh instance and approval required." }
    if ($resolvedClone) {
        Write-Host "Repository context: $resolvedProfile; Contents $(if ($resolvedImages) { 'write' } else { 'read' }), Discussions write$(if ($Mode -ne 'polling') { ', repository hooks write' }). Fresh instance and approval required."
        Write-Host 'Persistent checkout: /workspace/repository. Trust this exact repository root for agent instructions, project configuration and local skills.'
    }
    if ($resolvedSettings) {
        if ($Authentication -eq 'Broker') { Write-Host "Repository settings: $resolvedProfile uses the enrollment's exact variables-read policy (fresh setup v5: Agent variables, runtime v3). Fresh instance and approval required." }
        else { Write-Host 'Repository settings: the runtime token adds Agent variables read for REPOAGENT_ settings; the App installation must grant Agent variables: read.' }
    }
    Write-Host "Host launch/recovery state: $StateDirectory"
    Write-Host "Image: $(if ($runtimeImageId) { $runtimeImageId } else { 'pending build' }); base: $baseImage; platform: linux/amd64; maintained compatibility: Ubuntu 26.04."
    Write-Host "Manifest: $ImageManifest; SHA256: $manifestHash; controller source: $($software.controller.source)."
    if ($DerivedDockerfile) { Write-Host "Derived Dockerfile: $DerivedDockerfile; SHA256: $derivedHash." }
    Write-Host "Connected apps: $ConnectedApps ($appPolicySource); allowed app IDs: $($AllowedApp -join ', '). Changes apply on restart."
    if ($ConnectedApps -eq 'all') { Write-Host 'All current and future connected apps may act as the Codex account owner in response to repository participants.' }
    Write-Host "Software: Codex $($software.agent.version), gh $($software.githubCli.version); tools: $($software.tools | ConvertTo-Json -Compress); model: $Model; tools stay pinned to the image."
    Write-Host 'Download/build size and duration are unknown; depend on cache, selected base and tools. Full source/ABI build validation occurs on Apply.'
    Write-Host "Container: repoagent-$Instance. Retain config, credentials, workspace, history, state and tools volumes; broker enrollment volume is read-only at runtime."
    foreach ($storage in @('config','credentials','workspace','history','state','tools') + $(if ($Authentication -eq 'Broker') { @('enrollment') } else { @() })) {
        $destination = if ($storage -eq 'workspace') { '/workspace' } else { "/data/$storage" }
        Write-Host "  repoagent-$Instance-$storage -> $destination $(if ($storage -in @('config','enrollment')) { '(runtime read-only)' })"
    }
    if ($Authentication -eq 'OwnApp') { Write-Host "App: $AppId; expected installation: $(if ($InstallationId) { $InstallationId } else { 'discovered during check' }); read-only PEM mount: /run/secrets/github-app.pem" }
    Write-Host 'Runtime mounts no host home, host gh credentials, recovery journal or Docker socket. Only selected Codex auth.json is imported; host history/sign-in are preserved.'
    if ($Authentication -eq 'Broker') {
        if (Test-Path -LiteralPath $enrollmentPath) {
            $binding = Read-Document $enrollmentPath
            Show-Binding $binding
        } else { Write-Host 'Controller enrollment and App installation: pending; no identity has been allocated.' }
    }
    if (-not $Apply) { Write-Host 'Read-only preview. Rerun with -Apply to enroll, prepare the image, configure, verify and start.'; exit 0 }
    $stage = 'save launch coordinates'
    $missing = [Collections.Generic.Stack[string]]::new()
    $parent = $StateDirectory
    while (-not (Test-Path -LiteralPath $parent)) { $missing.Push($parent); $parent = [IO.Path]::GetDirectoryName($parent) }
    foreach ($directory in $missing) { $null = Initialize-PrivateDirectory $directory }
    $null = Initialize-PrivateDirectory $StateDirectory
    Write-PrivateJson $launchPath $plan
    if ($Authentication -eq 'Broker') {
        $stage = 'enroll or resume the same controller'
        & "$PSScriptRoot/scripts/enroll-controller.ps1" @enrollOptions -Apply | Out-Host
        if ($LASTEXITCODE -ne 0) { Stop-Install 'Controller enrollment is incomplete. Retain this state and retry the same command; no runtime was started.' }
        $binding = Read-Document $enrollmentPath
        if ($InstallationId -and $InstallationId -cne [string]$binding.installationId) { Stop-Install 'Expected installation differs from the enrolled binding; no runtime started.' }
        $AppId = [string]$binding.appId; $InstallationId = [string]$binding.installationId
        Write-Host "Bound controller enrollment: $($binding.enrollmentId); App: $AppId; installation: $InstallationId."
        $plan.appId = $AppId; $plan.installationId = $InstallationId
        Write-PrivateJson $launchPath $plan
    }
    $env:REPOAGENT_INSTANCE = $Instance
    $env:REPOAGENT_STATE_DIRECTORY = $StateDirectory
    $env:REPOAGENT_IMAGE = $image
    if ($build) {
        $stage = 'build the selected image'
        $options = @{ Manifest=$ImageManifest }
        if ($DerivedDockerfile) { $options.DerivedDockerfile = $DerivedDockerfile }
        if ($BuildArg.Count) { $options.BuildArg = $BuildArg }
        & "$PSScriptRoot/scripts/build-image.ps1" @options | Out-Host
        if ($LASTEXITCODE -ne 0) { Stop-Install 'Image build failed; enrollment is retained for retry.' }
        $runtimeImageId = & docker image inspect --format '{{.Id}}' $image
        if ($LASTEXITCODE -ne 0 -or $runtimeImageId -cnotmatch '^sha256:[a-f0-9]{64}$') { Stop-Install 'Cannot resolve the built immutable controller image.' }
    }
    $env:REPOAGENT_IMAGE = $runtimeImageId
    $plan.runtimeImageId = $runtimeImageId
    Write-PrivateJson $launchPath $plan
    $stage = 'configure and privately import enrollment'
    $configuration = @('configure', '--repository', $Repository, '--app-id', $AppId, "--mention-user=$MentionUser", "--model=$Model", '--mode', $Mode, '--web-search', $WebSearch, '--connected-apps', $ConnectedApps)
    foreach ($app in $AllowedApp) { $configuration += @('--allowed-app', $app) }
    if ($DashboardCategory) { $configuration += "--dashboard-category=$DashboardCategory" }
    if ($resolvedClone) { $configuration += '--clone' }
    if ($resolvedSettings) { $configuration += '--repository-settings' }
    if ($resolvedImages) { $configuration += '--image-publishing' }
    if ($InstallationId) { $configuration += @('--installation-id', $InstallationId) }
    $configuration += @('--listen-port', $ListenPort, '--reconcile-interval', $ReconcileInterval, "--public-url=$PublicUrl")
    if ($Authentication -eq 'Broker') { $configuration += @('--broker-url', $BrokerOrigin, '--enrollment-file', $enrollmentPath) }
    else {
        & docker run --rm --mount "type=bind,src=$KeyPath,dst=/run/secrets/github-app.pem,readonly" --entrypoint sh $runtimeImageId -c 'test -r /run/secrets/github-app.pem'
        if ($LASTEXITCODE -ne 0) { Stop-Install 'Docker UID1000 cannot read the selected PEM; check permissions/file sharing.' }
        $configuration += @('--key-path', $KeyPath)
    }
    Invoke-Runtime $configuration
    $stage = 'check Codex sign-in'
    $reuseCredentials = $false
    if ($hasCredentials -and -not $DeviceLogin -and -not $provided.ContainsKey('CodexAuthPath')) {
        # A volume may exist after failed configure/import. Only successful login
        # establishes reusable credentials; never replace a working refresh cache.
        $global:LASTEXITCODE = 0
        try { & $cli login --non-interactive | Out-Host; $reuseCredentials = $LASTEXITCODE -eq 0 } catch { $reuseCredentials = $false }
    }
    if (-not $reuseCredentials) {
        if ($CodexAuthPath -and $CodexAuthPath -ne '-') { Invoke-Runtime @('import-codex-auth', (Input-File $CodexAuthPath)) }
        if ($DeviceLogin) { Invoke-Runtime @('login') } else { Invoke-Runtime @('login','--non-interactive') }
    }
    $stage = 'verify runtime authorization'
    Invoke-Runtime @('check')
    if ($NoStart) { Write-Host 'Verified; selected runtime remains stopped (-NoStart).' }
    else { $stage = 'start the selected runtime'; Invoke-Runtime @('start'); Write-Host 'Selected runtime is ready.' }
    Write-Host "Resume: ./install.ps1 -Instance '$Instance' -StateDirectory '$($StateDirectory.Replace("'", "''"))' -NonInteractive -Apply"
    Write-Host "Lifecycle: set REPOAGENT_INSTANCE=$Instance and REPOAGENT_IMAGE=$runtimeImageId; use ./repoagent.ps1 logs --follow, stop, start or restart."
    Write-Host 'Image publication is separate: scripts/publish-image.ps1. This result establishes local readiness only.'
} catch {
    Write-Warning "Could not $stage. $diagnostic"
    Write-Host "Selected instance: $Instance. Retain the original state directory and rerun the same inputs with -Apply."
    exit 1
} finally {
    $env:REPOAGENT_INSTANCE = $oldInstance
    $env:REPOAGENT_IMAGE = $oldImage
    $env:REPOAGENT_STATE_DIRECTORY = $oldStateDirectory
}
