#Requires -Version 5.1
<#
.SYNOPSIS
    Lists Microsoft Intune devices whose last successful sync is older than a threshold.

.DESCRIPTION
    Intune Stale Device Quick Check, version 1.0.0.
    Copyright (c) 2026 NonTrivial Solutions LLC.

    Reads managed device records from Microsoft Graph (commercial cloud) and writes
    review candidates to the PowerShell pipeline. By default, displays them in the console.

    SAFETY NOTES
    - This script is read-only. Every Microsoft Graph request uses GET.
    - It requests only the delegated permission DeviceManagementManagedDevices.Read.All.
    - It cannot delete, retire, wipe, sync, or otherwise change devices.
    - It writes no files and sends no telemetry.
    - It uses the standard Microsoft sign-in. It does not ask for or store passwords.
    - Output contains device names, which are internal inventory data. Do not post
      real tenant output publicly.
    - A device listed here is not necessarily unused. Check with its owner before
      taking any separate cleanup action.

.PARAMETER TenantId
    Tenant ID (GUID) or tenant domain, for example contoso.onmicrosoft.com.
    If omitted, the script prompts for it.

.PARAMETER DaysInactive
    Number of days without a successful sync. Default: 90.

.PARAMETER Platform
    Optional operating system filter, such as Windows, iOS, or macOS. Case-insensitive,
    exact match.

.PARAMETER SampleData
    Runs offline with fictional devices. No sign-in and no Graph module are needed.

.EXAMPLE
    .\Get-IntuneStaleDevices-QuickCheck.ps1 -SampleData

.EXAMPLE
    .\Get-IntuneStaleDevices-QuickCheck.ps1

.EXAMPLE
    .\Get-IntuneStaleDevices-QuickCheck.ps1 -TenantId contoso.onmicrosoft.com -DaysInactive 60 -Platform Windows

.NOTES
    Disclaimer: Informational only, not legal or compliance advice. Provided as is,
    without warranty. Does not guarantee security or compliance.
#>
[CmdletBinding()]
param(
    [string]$TenantId,

    [ValidateRange(1, 3650)]
    [int]$DaysInactive = 90,

    [string]$Platform,

    [switch]$SampleData
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# Return a hashtable field, or $null when Graph omitted it.
function Get-Field {
    param([System.Collections.IDictionary]$Record, [string]$Name)
    if ($Record.Contains($Name)) { return $Record[$Name] }
    return $null
}

# Normalize Graph timestamps to UTC. PowerShell 7 may already have converted
# JSON date strings into DateTime objects; Windows PowerShell 5.1 returns strings.
function ConvertTo-UtcDate {
    param($Value)
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetimeoffset]) { $date = $Value.UtcDateTime }
    elseif ($Value -is [datetime]) {
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) {
            $date = [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc)
        }
        else { $date = $Value.ToUniversalTime() }
    }
    else {
        $text = [string]$Value
        if ([string]::IsNullOrWhiteSpace($text)) { return $null }
        $date = [datetimeoffset]::Parse(
            $text,
            [System.Globalization.CultureInfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AssumeUniversal
        ).UtcDateTime
    }
    # Treat very early placeholder dates as missing values.
    if ($date.Year -le 2000) { return $null }
    return $date
}

# Strip control characters so a device name cannot send escape sequences to the console.
function ConvertTo-SafeText {
    param($Value)
    if ($null -eq $Value) { return '' }
    return ([string]$Value -replace '[\x00-\x1F\x7F-\x9F]', '')
}

$now = [datetime]::UtcNow
$cutoff = $now.AddDays(-$DaysInactive)
$scope = 'DeviceManagementManagedDevices.Read.All'
$baseUri = 'https://graph.microsoft.com/v1.0/deviceManagement/managedDevices'
$devices = New-Object 'System.Collections.Generic.List[object]'

if ($SampleData) {
    # Fictional records only. No network connection is made in this mode.
    function New-SampleDevice {
        param([string]$Number, [string]$Os, $Sync, [string]$Enrolled)
        return @{
            id              = "00000000-0000-0000-0000-0000000000$Number"
            deviceName      = "DEMO-DEVICE-$Number"
            operatingSystem = $Os
            lastSyncDateTime = $Sync
            enrolledDateTime = $Enrolled
        }
    }
    $old = $now.AddDays(-400).ToString('o')
    $devices.Add((New-SampleDevice '01' 'Windows' $now.AddDays(-3).ToString('o') $old))
    $devices.Add((New-SampleDevice '02' 'Windows' $now.AddDays(-($DaysInactive + 45)).ToString('o') $old))
    $devices.Add((New-SampleDevice '03' 'iOS' $now.AddDays(-($DaysInactive + 10)).ToString('o') $old))
    $devices.Add((New-SampleDevice '04' 'macOS' $null $old))
    $devices.Add((New-SampleDevice '05' 'Windows' $null $now.AddHours(-1).ToString('o')))
    $devices.Add((New-SampleDevice '06' 'Windows' 'not-a-date' $old))
}
else {
    if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Authentication)) {
        throw 'Microsoft.Graph.Authentication is not installed. Run: Install-Module Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery'
    }
    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop

    $context = Get-MgContext
    # Offer the current session only after showing which tenant it belongs to.
    if ([string]::IsNullOrWhiteSpace($TenantId)) {
        if ($context -and $context.TenantId) {
            Write-Host "Current Graph tenant: $($context.TenantId)"
            $TenantId = Read-Host 'Enter the tenant ID or domain to check (press Enter to use the current tenant)'
            if ([string]::IsNullOrWhiteSpace($TenantId)) { $TenantId = [string]$context.TenantId }
        }
        else {
            $TenantId = Read-Host 'Enter the tenant ID or domain to check (for example, contoso.onmicrosoft.com)'
        }
    }
    $TenantId = $TenantId.Trim()
    $isGuid = $TenantId -match '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$'
    $isDomain = $TenantId -match '^(?=.{1,253}$)([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$'
    if (-not ($isGuid -or $isDomain)) {
        throw 'Enter a specific tenant ID (GUID) or tenant domain.'
    }

    $connectedHere = $false
    try {
        $reuse = $false
        if ($context -and $isGuid -and ([string]$context.TenantId -eq $TenantId) -and
            ([string]$context.AuthType -eq 'Delegated') -and
            (@($context.Scopes) -contains $scope) -and
            ([string]$context.Environment -eq 'Global')) {
            $reuse = $true
        }

        if (-not $reuse) {
            if ($context) {
                Write-Host 'A new sign-in will replace the Microsoft Graph context in this PowerShell session.'
            }
            # Request only the read-only delegated scope. Keep this context in the current process.
            Connect-MgGraph -TenantId $TenantId -Scopes $scope -ContextScope Process -Environment Global -NoWelcome | Out-Null
            $connectedHere = $true
        }

        $context = Get-MgContext
        if (-not $context) { throw 'No Microsoft Graph connection is available.' }
        if ([string]$context.AuthType -ne 'Delegated' -or [string]$context.Environment -ne 'Global') {
            throw 'Use a delegated sign-in to Microsoft Graph in the commercial cloud.'
        }
        if ($isGuid -and ([string]$context.TenantId -ne $TenantId)) {
            throw 'The connected tenant does not match the requested tenant ID.'
        }
        if (@($context.Scopes) -notcontains $scope) {
            throw "The connection does not have $scope. An administrator may need to grant consent."
        }

        Write-Host "Connected tenant: $($context.TenantId)"
        Write-Host "Account:          $($context.Account)"
        Write-Host "Permissions:      $(@($context.Scopes) -join ', ')"
        # Security note: existing consent can include broader permissions. This script
        # still sends only GET requests, but a dedicated read-only session is preferable.
        $extra = @($context.Scopes | Where-Object {
            $_ -and $_ -ne $scope -and $_ -notin @('openid', 'profile', 'email', 'offline_access', 'User.Read')
        })
        if ($extra.Count -gt 0) {
            Write-Warning 'This session has additional permissions. This script will still send only GET requests.'
        }

        $answer = Read-Host 'Read Intune devices from this tenant? Type Y to continue'
        if ($answer -ne 'Y') { throw 'Canceled before reading any devices.' }

        # Request only the fields needed for this check. User names and serial numbers are omitted.
        $uri = $baseUri + '?$select=id,deviceName,operatingSystem,lastSyncDateTime,enrolledDateTime'
        $visited = New-Object 'System.Collections.Generic.HashSet[string]'
        while ($uri) {
            # Only follow paging links to the same managed-devices endpoint.
            $parsed = $null
            if (-not [uri]::TryCreate([string]$uri, [System.UriKind]::Absolute, [ref]$parsed)) {
                throw 'Microsoft Graph returned an invalid paging link.'
            }
            if ($parsed.Scheme -ne 'https' -or $parsed.Host -ne 'graph.microsoft.com' -or
                -not $parsed.IsDefaultPort -or $parsed.UserInfo -or
                $parsed.AbsolutePath -ne '/v1.0/deviceManagement/managedDevices') {
                throw 'Microsoft Graph returned an unexpected paging link. Stopped without producing a report.'
            }
            if (-not $visited.Add([string]$uri)) {
                throw 'Microsoft Graph repeated a paging link. Stopped without producing a report.'
            }

            # SAFETY: GET is the only HTTP method used by this script.
            $page = Invoke-MgGraphRequest -Method GET -Uri $uri -OutputType Hashtable -ErrorAction Stop
            if ($null -eq $page -or -not ($page -is [System.Collections.IDictionary]) -or
                -not $page.Contains('value') -or $null -eq $page['value']) {
                throw 'Microsoft Graph returned an unexpected response. Stopped without producing a report.'
            }
            foreach ($item in @($page['value'])) { $devices.Add($item) }
            # Use the next link exactly as returned; do not build paging URLs yourself.
            $uri = Get-Field -Record $page -Name '@odata.nextLink'
        }
    }
    finally {
        # End only the session this script opened. A reused session is left connected.
        if ($connectedHere) {
            Disconnect-MgGraph -ErrorAction Continue | Out-Null
        }
    }
}

$results = New-Object 'System.Collections.Generic.List[object]'
$checked = 0
foreach ($device in $devices) {
    $os = ConvertTo-SafeText (Get-Field $device 'operatingSystem')
    if ($Platform -and $os -ne $Platform) { continue }
    $checked++

    $status = ''
    $lastSync = $null
    try {
        $lastSync = ConvertTo-UtcDate (Get-Field $device 'lastSyncDateTime')
    }
    catch {
        # Keep unreadable records visible so an administrator can review them.
        $status = 'UnknownSyncTime'
    }

    if ($status -eq 'UnknownSyncTime') {
        # No date-based classification is possible.
    }
    elseif ($null -eq $lastSync) {
        $enrolled = $null
        try { $enrolled = ConvertTo-UtcDate (Get-Field $device 'enrolledDateTime') } catch { $enrolled = $null }
        # Give recently enrolled devices the same grace period as synced devices.
        if ($enrolled -and $enrolled -ge $cutoff) { continue }
        $status = 'NeverSynced'
    }
    elseif ($lastSync -lt $cutoff) {
        $status = 'Stale'
    }
    else {
        continue
    }

    $days = $null
    $syncText = ''
    if ($lastSync) {
        $days = [int][math]::Floor(($now - $lastSync).TotalDays)
        $syncText = $lastSync.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    }

    $results.Add([pscustomobject][ordered]@{
        Status          = $status
        DeviceName      = ConvertTo-SafeText (Get-Field $device 'deviceName')
        OperatingSystem = $os
        LastSyncUTC     = $syncText
        DaysSinceSync   = $days
        DeviceId        = ConvertTo-SafeText (Get-Field $device 'id')
    })
}

# Emit results only after every page has been read successfully.
$results | Sort-Object -Property Status, @{ Expression = 'DaysSinceSync'; Descending = $true }, DeviceName

Write-Host ("Checked {0} devices; {1} listed for review (threshold: {2} days). No device changes were made." -f $checked, $results.Count, $DaysInactive)
