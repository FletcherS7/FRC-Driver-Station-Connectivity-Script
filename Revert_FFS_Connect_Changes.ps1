# Created by Fletcher Salesky
# This Script undoes the changes made by FFS Connect (This version from 2026-12-11)
#Learn more about this script, get updates, and contribute at https://driverstation.dev

#Warn if the script was not launched as admin, most of the commands below will fail without it.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin)
{
    Write-Warning "NOT RUNNING AS ADMINISTRATOR. Most of this script will fail. Close this window and run Launch_Revert_FFS_Connect_ChangesPS.bat again, accepting the admin prompt."
}

#Display current firewall settings
Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Format-List -Property Name, Enabled

#Enable ALL WINDOWS FIREWALLS
try
{
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True -ErrorAction Stop
    echo "Enabled Windows Firewall"
}
catch
{
    Write-Warning "Failed to enable Windows Firewall: $($_.Exception.Message)"
}

#Disable Field Network comms rules
#Every rule FFS Connect creates is in this group (including legacy NI rules and FIRST Driver Station 2027+ rules).
$rules = @(Get-NetFirewallRule -Group "Allow FRC Driver Station FMS Comms" -ErrorAction SilentlyContinue)
if ($rules.Count -gt 0)
{
    try
    {
        $rules | Disable-NetFirewallRule -ErrorAction Stop
        echo "Disabled $($rules.Count) FFS Connect Firewall Rules"
    }
    catch
    {
        Write-Warning "Failed to disable FFS Connect Firewall Rules: $($_.Exception.Message)"
    }
}
else
{
    echo "No FFS Connect Firewall Rules found"
}

#Display current firewall settings
Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Format-List -Property Name, Enabled

#Start Windows updates
try
{
    Set-Service -Name wuauserv -Status Running -ErrorAction Stop
    echo "Windows Update Service Started"
}
catch
{
    Write-Warning "Failed to start Windows Update Service: $($_.Exception.Message)"
}

#Get Adapters
$adapters = @(Get-NetAdapter)
$adapterErrors = 0

#Enable all adapters
foreach ($adapter in $adapters)
{
    try
    {
        Enable-NetAdapter -Name $adapter.Name -Confirm:$false -ErrorAction Stop
    }
    catch
    {
        Write-Warning "Failed to enable adapter '$($adapter.Name)': $($_.Exception.Message)"
        $adapterErrors++
    }
}

#Enable IPv6 on Physical 802.3 Adapters (matching FFS_Connect.ps1)
$physicalEthernetAdapters = @(Get-NetAdapter -Physical | Where-Object { $_.PhysicalMediaType -like "*802.3" })
foreach ($adapter in $physicalEthernetAdapters)
{
    try
    {
        Enable-NetAdapterBinding -Name $adapter.Name -ComponentID ms_tcpip6 -ErrorAction Stop
    }
    catch
    {
        Write-Warning "Failed to enable IPv6 on '$($adapter.Name)': $($_.Exception.Message)"
        $adapterErrors++
    }
}
if ($adapterErrors -eq 0)
{
    echo "Adapters Enabled, IPv6 Enabled"
}
else
{
    Write-Warning "$adapterErrors adapter operation(s) failed. Check warnings above."
}
#Show Status of Adapters
Get-NetAdapter | Format-List -Property Name,Status,AdminStatus,HardwareInterface
