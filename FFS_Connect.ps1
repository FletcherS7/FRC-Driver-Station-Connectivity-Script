echo "    _________________    __________  _   ___   ____________________"
echo "   / ____/ ____/ ___/   / ____/ __ \/ | / / | / / ____/ ____/_  __/"
echo "  / /_  / /_   \__ \   / /   / / / /  |/ /  |/ / __/ / /     / /   "
echo " / __/ / __/  ___/ /  / /___/ /_/ / /|  / /|  / /___/ /___  / /    "
echo "/_/   /_/    /____/   \____/\____/_/ |_/_/ |_/_____/\____/ /_/     "
echo "                                                                   "
echo "FFS Connect (This version from 2026-12-11)"
echo "Created by Fletcher Salesky"
#A PowerShell script that performs the most common fixes for Driver Station communication issues to the FIRST Robotics Competition Field Management System Field Network.
#Supports the FIRST Driver Station (2027+).
#Learn more about this script, get updates, and contribute at https://driverstation.dev

#Settings used by the Firewall rules.
$FirewallGroup = "Allow FRC Driver Station FMS Comms"
#All FIRST Robotics Competition Field Management System (FMS) field network addresses are in 10.0.0.0/8.
$FieldNetwork = "10.0.0.0/8"
#mDNS queries are sent to this multicast address, which is outside of 10.0.0.0/8.
$mDNSMulticast = "224.0.0.251"
#Ports from the Season Game Manual, FMS White Paper, WPIlib Docs and the FTAA/CSA Troubleshooting.
$FRCPorts = "80","443","554","1110","1115","1120","1121","1122","1130","1140","1145","1150","1160","1164","1166","1180-1190","1250","1735","1740","1741","1742","1750","5353","5800-5810","6666","8080","8888"
#FIRST Driver Station software (2027+). Its mDNS responder is built in.
$FIRSTDriverStation = "C:\Program Files\FIRST Driver Station\FirstDriverStation.exe"

#Warn if the script was not launched as admin, most of the commands below will fail without it.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin)
{
    Write-Warning "NOT RUNNING AS ADMINISTRATOR. Most of this script will fail. Close this window and run Launch_FFS_ConnectPS.bat again, accepting the admin prompt."
}

#Display current firewall settings.
Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Format-List -Property Name, Enabled

#DISABLE ALL WINDOWS FIREWALLS to allow communication to the FIRST Robotics Competition Field Management System (FMS).
try
{
    Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False -ErrorAction Stop
}
catch
{
    Write-Warning "Could not update local Windows Firewall profiles: $($_.Exception.Message)"
}

#Confirm the Windows Firewalls are actually off. Group Policy on managed devices can keep a firewall on even after it is disabled above.
#The ActiveStore is the combined result of the local settings and Group Policy, it is what Windows is really enforcing.
$activeProfiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue)
$enabledProfiles = @($activeProfiles | Where-Object { $_.Enabled -eq 'True' })
if ($activeProfiles.Count -eq 0)
{
    Write-Warning "Could not read the active Windows Firewall state. Check the Driver Station Diagnostics tab for active firewalls."
}
elseif ($enabledProfiles.Count -gt 0)
{
    $enabledProfileNames = ($enabledProfiles | ForEach-Object { $_.Name }) -join ", "
    Write-Warning "WINDOWS FIREWALL IS STILL ON for: $enabledProfileNames"
    if ($isAdmin)
    {
        Write-Warning "This device is likely managed (Group Policy), the firewall could not be disabled."
        Write-Warning "The Firewall allow rules below will still be created. If the Driver Station still can't connect, use a loaner laptop."
    }
    else
    {
        Write-Warning "The firewall could not be disabled because this script is not running as Administrator."
    }
    #Group Policy can also tell Windows to ignore locally created rules, which would make the allow rules below useless.
    $ignoresLocalRules = @($enabledProfiles | Where-Object { $_.AllowLocalFirewallRules -eq 'False' })
    if ($ignoresLocalRules.Count -gt 0)
    {
        $ignoresLocalRulesNames = ($ignoresLocalRules | ForEach-Object { $_.Name }) -join ", "
        Write-Warning "Group Policy is also set to IGNORE local firewall rules for: $ignoresLocalRulesNames. The allow rules below will have no effect on those."
    }
}
else
{
    echo "Disabled Windows Firewall"
}

#Check for third-party firewalls (Norton, McAfee, Bitdefender, etc). Windows Firewall rules have no effect on them, they must be turned off by hand.
#Windows Security Center is not available on Windows Server, so catch query errors cleanly.
try
{
    $thirdPartyFirewalls = @(Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName FirewallProduct -ErrorAction Stop)
    if ($thirdPartyFirewalls.Count -gt 0)
    {
        foreach ($firewall in $thirdPartyFirewalls)
        {
            #The 0x1000 bit of productState is set when the product reports itself as turned on.
            if (($firewall.productState -band 0x1000) -ne 0)
            {
                Write-Warning "THIRD-PARTY FIREWALL IS ON: $($firewall.displayName). This script can't turn it off, disable it by hand."
            }
            else
            {
                Write-Warning "Third-party firewall installed (reports off): $($firewall.displayName). Confirm it is disabled."
            }
        }
    }
    else
    {
        echo "No third-party firewalls registered with Windows Security Center"
    }
}
catch
{
    Write-Warning "Could not query Windows Security Center for third-party firewalls. Check manually for third-party firewall software."
}

#Create a Firewall allow rule, or enable-update it if it already exists.
function Set-FRCFirewallRule
{
    param([string]$Name, [string]$DisplayName, [hashtable]$Settings)
    if (Get-NetFirewallRule -Name $Name -ErrorAction SilentlyContinue)
    {
        try
        {
            Set-NetFirewallRule -Name $Name -NewDisplayName $DisplayName -Action Allow -Enabled True -Profile Any @Settings -ErrorAction Stop
            echo "Updated and Enabled: $Name"
        }
        catch
        {
            Write-Warning "Failed to update Firewall rule '$Name': $($_.Exception.Message)"
            $script:firewallRuleErrors++
        }
    }
    else
    {
        try
        {
            New-NetFirewallRule -Name $Name -Group $FirewallGroup -DisplayName $DisplayName -Action Allow -Enabled True -Profile Any @Settings -ErrorAction Stop | Out-Null
            echo "Created: $Name"
        }
        catch
        {
            Write-Warning "Failed to create Firewall rule '$Name': $($_.Exception.Message)"
            $script:firewallRuleErrors++
        }
    }
}

#Create Firewall allow rules for FIRST Robotics Competition Field Management System (FMS) Ports.
#Create Firewall allow rules for mDNS multicast.
#Create Firewall allow rules for the FIRST Driver Station (2027+).
function Install-Firewall-Rules
{
    echo "Creating or Updating Firewall Rules"

    #FMS Ports
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_TCP_in -DisplayName "FRC Driver Station FMS Comms TCP" -Settings @{ Direction = "Inbound"; Protocol = "TCP"; RemoteAddress = $FieldNetwork; LocalPort = $FRCPorts }
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_UDP_in -DisplayName "FRC Driver Station FMS Comms UDP" -Settings @{ Direction = "Inbound"; Protocol = "UDP"; RemoteAddress = $FieldNetwork; LocalPort = $FRCPorts }
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_TCP_out -DisplayName "FRC Driver Station FMS Comms TCP" -Settings @{ Direction = "Outbound"; Protocol = "TCP"; RemoteAddress = $FieldNetwork; RemotePort = $FRCPorts }
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_UDP_out -DisplayName "FRC Driver Station FMS Comms UDP" -Settings @{ Direction = "Outbound"; Protocol = "UDP"; RemoteAddress = $FieldNetwork; RemotePort = $FRCPorts }

    #mDNS queries go out to the multicast address, not to a 10.0.0.0/8 address, so they need their own outbound rule.
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_mDNS_Multicast_out -DisplayName "FRC Driver Station FMS Comms mDNS Multicast" -Settings @{ Direction = "Outbound"; Protocol = "UDP"; RemoteAddress = $mDNSMulticast; RemotePort = "5353" }

    #FIRST Driver Station (2027+)
    #The FIRST Driver Station picks the UDP port the FMS replies to and has a built-in mDNS responder, so it is allowed by program instead of by port.
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_FIRSTDS_in -DisplayName "FRC Driver Station FMS Comms FIRST Driver Station" -Settings @{ Direction = "Inbound"; RemoteAddress = $FieldNetwork; Program = $FIRSTDriverStation }
    Set-FRCFirewallRule -Name FRC_Driver_Station_FMS_Comms_FIRSTDS_out -DisplayName "FRC Driver Station FMS Comms FIRST Driver Station" -Settings @{ Direction = "Outbound"; RemoteAddress = $FieldNetwork, $mDNSMulticast; Program = $FIRSTDriverStation }

    #Report whether the FIRST Driver Station was found at the expected path.
    if (Test-Path -LiteralPath $FIRSTDriverStation)
    {
        echo "Found FIRST Driver Station: $FIRSTDriverStation"
    }
    else
    {
        Write-Warning "FIRST Driver Station was not found at $FIRSTDriverStation. Confirm the Driver Station is installed."
    }
}

#Enable the Firewall rules to allow communications to the FIRST Robotics Competition Field Management System (FMS) field network.
$script:firewallRuleErrors = 0
Install-Firewall-Rules
if ($script:firewallRuleErrors -eq 0)
{
    echo "Firewall Opened to FRC Protocols"
}
else
{
    Write-Warning "$($script:firewallRuleErrors) firewall rule(s) failed to create or update."
}

#Display current firewall settings.
Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction SilentlyContinue | Format-List -Property Name, Enabled

#Stop Windows Update service to prevent updates during a FIRST Robotics Competition match.
try
{
    $wuService = Get-Service -Name wuauserv -ErrorAction Stop
    if ($wuService.Status -eq 'Stopped')
    {
        echo "Windows Update Service is already stopped"
    }
    else
    {
        Stop-Service -Name wuauserv -ErrorAction Stop
        echo "Windows Update Service Stopped"
    }
}
catch
{
    Write-Warning "Failed to stop Windows Update Service: $($_.Exception.Message)"
}
echo " "
echo " "
echo "Reset Ethernet adapters and disable other adapters?"
pause

#Get All Adapters
$adapters = @(Get-NetAdapter)
$adapterErrors = 0

#Disable and reset all adapters to resolve adapter issues
foreach ($adapter in $adapters)
{
    try
    {
        Disable-NetAdapter -Name $adapter.Name -Confirm:$false -ErrorAction Stop
    }
    catch
    {
        Write-Warning "Failed to disable adapter '$($adapter.Name)': $($_.Exception.Message)"
        $adapterErrors++
    }
}

#Get Physical 802.3 (Ethernet) Adapters
$physicalAdapters = @(Get-NetAdapter -Physical)
$ethernetAdapters = @($physicalAdapters | Where-Object { $_.PhysicalMediaType -like "*802.3" })
$ethernetAdapterIndices = @($ethernetAdapters | ForEach-Object { $_.ifIndex })

#Enable Physical 802.3 Adapters and Disable IPv6 on Physical 802.3 Adapters because devices connect to the FIRST Robotics Competition Field Management System (FMS) field network via Ethernet using IPv4.
if ($ethernetAdapters.Count -eq 0)
{
    Write-Warning "NO PHYSICAL ETHERNET (802.3) ADAPTERS FOUND. Plug in your Ethernet adapter/dongle and run this script again."
}
else
{
    foreach ($adapter in $ethernetAdapters)
    {
        try
        {
            Enable-NetAdapter -Name $adapter.Name -Confirm:$false -ErrorAction Stop
            Disable-NetAdapterBinding -Name $adapter.Name -ComponentID ms_tcpip6 -ErrorAction Stop
        }
        catch
        {
            Write-Warning "Failed to reset Ethernet adapter '$($adapter.Name)': $($_.Exception.Message)"
            $adapterErrors++
        }
    }
    if ($adapterErrors -eq 0)
    {
        echo "Wireless Adapters and IPv6 Disabled, Ethernet Adapters Reset"
    }
    else
    {
        Write-Warning "$adapterErrors adapter operation(s) failed. Check warnings above."
    }
}
#Show Status of Adapters
Get-NetAdapter | Format-List -Property Name,Status,AdminStatus,HardwareInterface

echo "Set Ethernet adapters to use DHCP?"
pause

#Refresh Physical 802.3 (Ethernet) Adapters in case a USB Ethernet adapter was plugged in before continuing.
$previousEthernetIndices = $ethernetAdapterIndices
$physicalAdapters = @(Get-NetAdapter -Physical)
$ethernetAdapters = @($physicalAdapters | Where-Object { $_.PhysicalMediaType -like "*802.3" })
$ethernetAdapterIndices = @($ethernetAdapters | ForEach-Object { $_.ifIndex })
if ($ethernetAdapters.Count -eq 0)
{
    Write-Warning "Still no physical Ethernet (802.3) adapters found; skipping Ethernet DHCP configuration."
}
else
{
    foreach ($adapter in $ethernetAdapters)
    {
        if ($previousEthernetIndices -notcontains $adapter.ifIndex)
        {
            try
            {
                Disable-NetAdapterBinding -Name $adapter.Name -ComponentID ms_tcpip6 -ErrorAction Stop
                echo "Disabled IPv6 on newly detected Ethernet adapter '$($adapter.Name)'"
            }
            catch
            {
                Write-Warning "Failed to disable IPv6 on '$($adapter.Name)': $($_.Exception.Message)"
            }
        }
    }
}

#Set Physical 802.3 Adapters to use DHCP
foreach ($adapter in $ethernetAdapters)
{
    netsh interface ip set address $adapter.Name dhcp
    netsh interface ip set dns $adapter.Name dhcp
}

#Remove Static IPv4 addresses on Physical 802.3 Adapters (For when a static address was added alongside DHCP or saved while unplugged)
foreach ($store in @("ActiveStore", "PersistentStore"))
{
    $IPAddresses = @(Get-NetIPAddress -AddressFamily IPv4 -PolicyStore $store -ErrorAction SilentlyContinue)
    foreach ($IPAddress in $IPAddresses)
    {
        if (($IPAddress.SuffixOrigin -eq 'Manual') -and ($ethernetAdapterIndices -contains $IPAddress.InterfaceIndex))
        {
            try
            {
                Remove-NetIPAddress -InterfaceIndex $IPAddress.InterfaceIndex -IPAddress $IPAddress.IPAddress -PolicyStore $store -Confirm:$false -ErrorAction Stop
                echo "Removed Static IP $($IPAddress.IPAddress) from $($IPAddress.InterfaceAlias) ($store)"
            }
            catch
            {
                Write-Warning "Failed to remove Static IP $($IPAddress.IPAddress) from $($IPAddress.InterfaceAlias) ($store): $($_.Exception.Message)"
            }
        }
    }
}

#Helper functions to check whether an IPv4 route overlaps 10.0.0.0/8 (FRC Field Network) or 224.0.0.0/4 (IPv4 Multicast / mDNS).
#A default route (0.0.0.0/0) overlaps both and is also matched.
function ConvertTo-IPv4UInt32
{
    param([string]$IPString)
    $parsed = $null
    if (-not [System.Net.IPAddress]::TryParse($IPString, [ref]$parsed))
    {
        return $null
    }
    if ($parsed.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork)
    {
        return $null
    }
    $bytes = $parsed.GetAddressBytes()
    [Array]::Reverse($bytes)
    return [BitConverter]::ToUInt32($bytes, 0)
}

function Test-IPv4NetMaskImpactsFRC
{
    param([uint32]$RouteIp, [uint32]$RouteMask)
    $routeNet = $RouteIp -band $RouteMask

    #10.0.0.0/8 (FRC Field Network)
    $frcNet = ConvertTo-IPv4UInt32 "10.0.0.0"
    $frcMask = ConvertTo-IPv4UInt32 "255.0.0.0"
    $frcCommon = $RouteMask -band $frcMask
    if (($routeNet -band $frcCommon) -eq ($frcNet -band $frcCommon))
    {
        return $true
    }

    #224.0.0.0/4 (IPv4 Multicast, including mDNS 224.0.0.251)
    $multicastNet = ConvertTo-IPv4UInt32 "224.0.0.0"
    $multicastMask = ConvertTo-IPv4UInt32 "240.0.0.0"
    $multicastCommon = $RouteMask -band $multicastMask
    if (($routeNet -band $multicastCommon) -eq ($multicastNet -band $multicastCommon))
    {
        return $true
    }

    return $false
}

function Test-IPv4RouteImpactsFRC
{
    param([string]$Destination, [string]$Mask)
    $routeIp = ConvertTo-IPv4UInt32 $Destination
    $routeMask = ConvertTo-IPv4UInt32 $Mask
    if (($null -eq $routeIp) -or ($null -eq $routeMask))
    {
        return $false
    }
    return Test-IPv4NetMaskImpactsFRC -RouteIp $routeIp -RouteMask $routeMask
}

function Test-IPv4PrefixImpactsFRC
{
    param([string]$DestinationPrefix)
    $parts = $DestinationPrefix -split "/"
    if ($parts.Count -ne 2)
    {
        return $false
    }
    $routeIp = ConvertTo-IPv4UInt32 $parts[0]
    $prefixLength = 0
    if (($null -eq $routeIp) -or (-not [int]::TryParse($parts[1], [ref]$prefixLength)) -or ($prefixLength -lt 0) -or ($prefixLength -gt 32))
    {
        return $false
    }
    if ($prefixLength -eq 0)
    {
        $maskInt = [uint32]0
    }
    else
    {
        $maskInt = [uint32](([int64]0xFFFFFFFFL -shl (32 - $prefixLength)) -band [int64]0xFFFFFFFFL)
    }
    return Test-IPv4NetMaskImpactsFRC -RouteIp $routeIp -RouteMask $maskInt
}

#Remove Static IPv4 routes on Physical 802.3 Adapters that impact 10.0.0.0/8 or multicast (including 0.0.0.0/0 default routes).
#Routes that were added by hand (route add, New-NetRoute, or a static gateway) have the Protocol NetMgmt, routes Windows makes itself are Local.
#The DHCP gateway route is also NetMgmt, it comes back when the DHCP lease is renewed below.
#Both ActiveStore and PersistentStore are removed explicitly so routes saved on an unplugged adapter are also cleared.
$removedRoutes = @()
foreach ($store in @("ActiveStore", "PersistentStore"))
{
    $storeRoutes = @(Get-NetRoute -AddressFamily IPv4 -PolicyStore $store -ErrorAction SilentlyContinue | Where-Object { ($_.Protocol -eq 'NetMgmt') -and ($ethernetAdapterIndices -contains $_.InterfaceIndex) -and (Test-IPv4PrefixImpactsFRC $_.DestinationPrefix) })
    foreach ($route in $storeRoutes)
    {
        $routeId = "$($route.DestinationPrefix) via $($route.NextHop) on $($route.InterfaceAlias) ($store)"
        try
        {
            Remove-NetRoute -InterfaceIndex $route.InterfaceIndex -DestinationPrefix $route.DestinationPrefix -NextHop $route.NextHop -PolicyStore $store -Confirm:$false -ErrorAction Stop
            $removedRoutes += $routeId
            echo "Removed Static Route $routeId"
        }
        catch
        {
            Write-Warning "Failed to remove Static Route ${routeId}: $($_.Exception.Message)"
        }
    }
}

#Remove Persistent routes added with "route -p add" that impact 10.0.0.0/8 or multicast.
#These are saved in the registry and are not tied to one adapter. Unrelated persistent routes are left alone.
#The registry value names are in the form Destination,Mask,Gateway,Metric
$persistentRoutesKey = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\PersistentRoutes"
$persistentRoutes = @((Get-Item -LiteralPath $persistentRoutesKey -ErrorAction SilentlyContinue).Property | Where-Object { $_ })
foreach ($persistentRoute in $persistentRoutes)
{
    $routeParts = @($persistentRoute -split "," | ForEach-Object { $_.Trim() })
    if ($routeParts.Count -lt 3)
    {
        continue
    }
    if (-not (Test-IPv4RouteImpactsFRC -Destination $routeParts[0] -Mask $routeParts[1]))
    {
        echo "Skipped unrelated Persistent Static Route $persistentRoute"
        continue
    }
    route.exe delete $routeParts[0] mask $routeParts[1] $routeParts[2] 2>&1 | Out-Null
    #Remove the saved route from the registry if route delete left it behind.
    try
    {
        $remainingValues = @((Get-Item -LiteralPath $persistentRoutesKey -ErrorAction SilentlyContinue).Property)
        if ($remainingValues -contains $persistentRoute)
        {
            Remove-ItemProperty -LiteralPath $persistentRoutesKey -Name $persistentRoute -ErrorAction Stop
        }
        $removedRoutes += $persistentRoute
        echo "Removed Persistent Static Route $persistentRoute"
    }
    catch
    {
        Write-Warning "PERSISTENT STATIC ROUTE COULD NOT BE REMOVED: $persistentRoute ($($_.Exception.Message))"
    }
}

#Confirm the Static routes impacting 10.0.0.0/8 or multicast are gone from both stores.
foreach ($store in @("ActiveStore", "PersistentStore"))
{
    $remainingRoutes = @(Get-NetRoute -AddressFamily IPv4 -PolicyStore $store -ErrorAction SilentlyContinue | Where-Object { ($_.Protocol -eq 'NetMgmt') -and ($ethernetAdapterIndices -contains $_.InterfaceIndex) -and (Test-IPv4PrefixImpactsFRC $_.DestinationPrefix) })
    foreach ($route in $remainingRoutes)
    {
        Write-Warning "STATIC ROUTE COULD NOT BE REMOVED ($store): $($route.DestinationPrefix) via $($route.NextHop) on $($route.InterfaceAlias)"
    }
}
if ($removedRoutes.Count -eq 0)
{
    echo "No FRC-impacting Static Routes found"
}
if ($ethernetAdapters.Count -gt 0)
{
    echo "Ethernet Adapters set to use DHCP"
}
#Flush DNS
try
{
    Clear-DnsClientCache -ErrorAction Stop
    echo "DNS Cache Flushed"
}
catch
{
    Write-Warning "Failed to flush DNS cache: $($_.Exception.Message)"
}
#Release all DHCP leases
ipconfig /release
ipconfig /release6
echo "All DHCP Leases Released"

#Ask to open Network Adapters Control Panel to allow Static IP setting instead of using DHCP
$confirmation = "$(Read-Host 'Open Network Adapters Control Panel to set Static IP? [Y/N]')".Trim()
while (($confirmation -ne "n") -and ($confirmation -ne "no"))
{
    if (($confirmation -eq "y") -or ($confirmation -eq "yes"))
    {
        control ncpa.cpl
        echo "Opened ncpa.cpl"
        echo ""
        echo ""
        Start-Sleep -s 2
        exit
    }
    $confirmation = "$(Read-Host 'Open Network Adapters Control Panel to set Static IP? Must Answer [Y or N]')".Trim()
}

if ($ethernetAdapters.Count -gt 0)
{
    echo "Getting IP Address with DHCP"

    #Renew DHCP for Physical 802.3 Adapters
    foreach ($adapter in $ethernetAdapters)
    {
        ipconfig /renew $adapter.Name
    }
    echo "Ethernet Adapter DHCP Lease Renewed"

    Start-Sleep -s 2
}

#Set Ethernet Connection Profile(s) to Private
$ethernetProfiles = @()
if ($ethernetAdapterIndices.Count -gt 0)
{
    $ethernetProfiles = @(Get-NetConnectionProfile -InterfaceIndex $ethernetAdapterIndices -ErrorAction SilentlyContinue)
}
if ($ethernetProfiles.Count -eq 0)
{
    echo "No active Ethernet network profile found to set as Private (connect to the field network first if unplugged)"
}
else
{
    foreach ($profile in $ethernetProfiles)
    {
        if ($profile.NetworkCategory -eq 'DomainAuthenticated')
        {
            echo "Network profile '$($profile.Name)' on $($profile.InterfaceAlias) is DomainAuthenticated (cannot change to Private)"
        }
        elseif ($profile.NetworkCategory -eq 'Private')
        {
            echo "Network profile '$($profile.Name)' on $($profile.InterfaceAlias) is already Private"
        }
        else
        {
            try
            {
                Set-NetConnectionProfile -InterfaceIndex $profile.InterfaceIndex -NetworkCategory Private -ErrorAction Stop
                echo "Set Network Category as Private for '$($profile.Name)' on $($profile.InterfaceAlias)"
            }
            catch
            {
                Write-Warning "Failed to set Network Category as Private on $($profile.InterfaceAlias): $($_.Exception.Message)"
            }
        }
    }
}

Start-Sleep -s 2
