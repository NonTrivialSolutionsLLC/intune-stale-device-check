# Intune Stale Device Quick Check

Version 1.0.0 | By NonTrivial Solutions LLC

A read-only PowerShell script that lists Microsoft Intune managed devices that haven't synced within a chosen number of days. The default threshold is 90 days.

The script retrieves device ID, device name, operating system, last sync time, and enrollment time. It follows all Microsoft Graph result pages and returns objects to the PowerShell pipeline. It doesn't collect user names or serial numbers.

**Read-only:** every Microsoft Graph request is a GET. The script doesn't delete, retire, wipe, sync, or modify devices, and it writes no files.

## Prerequisites

- PowerShell 7 (recommended). The script is also written for Windows PowerShell 5.1; see the testing notes.
- A Microsoft 365 commercial cloud tenant with Microsoft Intune.
- The Microsoft Graph authentication module:

```powershell
Install-Module Microsoft.Graph.Authentication -Scope CurrentUser -Repository PSGallery
```

- Delegated Microsoft Graph permission **DeviceManagementManagedDevices.Read.All**. The first sign-in may require administrator consent.
- An account with an Intune role that can read managed devices, such as **Intune Read Only Operator**. Scope tags may limit which devices the account can see.

## Usage

Review the script before running it. To try it offline without installing the Graph module:

```powershell
.\Get-IntuneStaleDevices-QuickCheck.ps1 -SampleData | Format-Table -AutoSize
```

To check a tenant, start a fresh PowerShell session and run:

```powershell
.\Get-IntuneStaleDevices-QuickCheck.ps1 | Format-Table -AutoSize
```

1. Enter your tenant ID or tenant domain, for example `contoso.onmicrosoft.com`. If a Graph session already exists, the script displays its tenant ID and lets you press Enter to choose that tenant.
2. Complete the standard Microsoft sign-in if prompted.
3. Review the displayed tenant ID, account, and permissions.
4. Type **Y** to read the devices, or anything else to cancel.

Live checks require an interactive session because the script asks you to confirm the tenant.

Other examples:

```powershell
# Windows devices without a successful sync in more than 60 days
.\Get-IntuneStaleDevices-QuickCheck.ps1 -TenantId contoso.onmicrosoft.com -DaysInactive 60 -Platform Windows | Format-Table -AutoSize

# Keep results in memory and count them by operating system
$findings = @(& .\Get-IntuneStaleDevices-QuickCheck.ps1 -SampleData)
$findings | Group-Object OperatingSystem | Select-Object Count, Name

Get-Help .\Get-IntuneStaleDevices-QuickCheck.ps1 -Full
```

## Sample output

Fictional devices with the default 90-day threshold:

```text
Status          DeviceName     OperatingSystem LastSyncUTC DaysSinceSync DeviceId
------          ----------     --------------- ----------- ------------- --------
NeverSynced     DEMO-DEVICE-04 macOS                                     00000000-0000-0000-0000-000000000004
Stale           DEMO-DEVICE-02 Windows         2026-08-17  135           00000000-0000-0000-0000-000000000002
Stale           DEMO-DEVICE-03 iOS             2026-09-21  100           00000000-0000-0000-0000-000000000003
UnknownSyncTime DEMO-DEVICE-06 Windows                                   00000000-0000-0000-0000-000000000006

Checked 6 devices; 4 listed for review (threshold: 90 days). No device changes were made.
```

Sample dates change with the date you run the script.

| Status | Meaning |
| --- | --- |
| `Stale` | The last successful sync is older than the threshold. |
| `NeverSynced` | No sync is recorded, and the device wasn't enrolled within the threshold period. |
| `UnknownSyncTime` | The last sync value couldn't be read. Review the device manually. |

All dates are UTC.

## Safety and privacy

- The script requests only `DeviceManagementManagedDevices.Read.All`. It reuses an existing connection only when the requested tenant ID matches and the connection has that delegated permission. If a session has broader permissions, the script warns you and still sends only GET requests.
- A new sign-in replaces any existing Microsoft Graph context in the current PowerShell session. The script disconnects a session it opened when it finishes. A reused session remains connected.
- The script uses Microsoft's standard sign-in, doesn't store credentials, and sends no telemetry.
- If any page fails or a paging link points somewhere unexpected, the script stops without returning a partial report.
- Output contains internal device inventory data. Don't share real results publicly.
- If you independently pipe the output to `Export-Csv`, you're creating a file yourself. Store it securely and sanitize text before opening it in spreadsheet software.
- A listed device isn't necessarily unused. Spare devices and devices belonging to staff on leave can be offline for long periods. Check with the owner before taking any separate action. Deleting an Intune device can trigger a retire or wipe action.

## Troubleshooting

- **Consent or authorization error:** ask an administrator to consent to `DeviceManagementManagedDevices.Read.All`, and verify your Intune role.
- **Fewer devices than expected:** confirm the tenant ID and check the account's Intune scope tags and the value of `-Platform`.
- **Script blocked by Windows:** after reviewing the file, run `Unblock-File .\Get-IntuneStaleDevices-QuickCheck.ps1`.

## Related tools

- [Free Intune Stale Device Check](https://gumroad.com/l/dpvmgbp?utm_source=github&utm_medium=readme&utm_campaign=intune-stale-device-check): a packaged report with CSV export, logging, and spreadsheet formula protection. Entering $0 downloads the full script.
- [Intune Admin PowerShell Toolkit](https://gumroad.com/l/xowthg?utm_source=github&utm_medium=readme&utm_campaign=intune-stale-device-check): additional compliance, inventory, BitLocker, and endpoint administration reports.

## Testing and changelog

Version 1.0.0 was tested on PowerShell 7.4 with fictional sample data and mocked Microsoft Graph responses. It hasn't been tested against a live tenant or on Windows PowerShell 5.1.

**1.0.0 - December 30, 2026:** Initial release.

## License

MIT License. Copyright (c) 2026 NonTrivial Solutions LLC.

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## Disclosure and disclaimer

NonTrivial Solutions publishes the linked tools, including the paid toolkit linked above. Prepared with AI assistance.

This script and its documentation are informational only, not legal or compliance advice. Provided as is, without warranty. They don't guarantee security, compliance, or license savings. NonTrivial Solutions isn't affiliated with Microsoft.
