param(
 [Parameter(Mandatory=$true)][string]$Fqdn,
 [string]$ExpectedPrivateIp,
 [int]$Port=443
)
$ErrorActionPreference='Stop'
$failed=$false
$records=@()
$private=@()
function Test-PrivateIPv4([string]$ip) {
 $b=[System.Net.IPAddress]::Parse($ip).GetAddressBytes()
 return ($b[0] -eq 10 -or ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or ($b[0] -eq 192 -and $b[1] -eq 168))
}
Write-Host "DNS lookup: $Fqdn"
try {
 $records=@(Resolve-DnsName -Name $Fqdn -Type A -ErrorAction Stop | Where-Object Type -eq 'A' | Select-Object -ExpandProperty IPAddress -Unique)
 if ($records.Count -eq 0) { throw 'No IPv4 A records returned.' }
 $private=@($records | Where-Object { Test-PrivateIPv4 $_ })
 if ($private.Count -eq 0) { Write-Error "No RFC1918 private IP returned. Results: $($records -join ', ')"; $failed=$true }
 else { Write-Host "Private IP result: $($private -join ', ')" }
 if ($ExpectedPrivateIp -and $private -notcontains $ExpectedPrivateIp) { Write-Error "Expected IP $ExpectedPrivateIp was not returned."; $failed=$true }
} catch { Write-Error "DNS lookup failed: $($_.Exception.Message)"; $failed=$true }
$targets=if ($private.Count -gt 0) {$private} else {$records}
foreach ($ip in $targets) {
 $tcp=[System.Net.Sockets.TcpClient]::new()
 try {
  $ar=$tcp.BeginConnect($ip,$Port,$null,$null)
  if (-not $ar.AsyncWaitHandle.WaitOne([TimeSpan]::FromSeconds(5))) { throw 'Connection timed out after 5 seconds.' }
  $tcp.EndConnect($ar)
  Write-Host "TCP $ip port $Port succeeded."
 } catch { Write-Error "TCP $ip port $Port failed: $($_.Exception.Message)"; $failed=$true }
 finally { $tcp.Dispose() }
}
$rg=$env:AZURE_RESOURCE_GROUP
$pe=$env:AZURE_PRIVATE_ENDPOINT_NAME
if ($rg -or $pe) {
 if (-not ($rg -and $pe)) { Write-Error 'Set both AZURE_RESOURCE_GROUP and AZURE_PRIVATE_ENDPOINT_NAME.'; $failed=$true }
 elseif (-not (Get-Command az -ErrorAction SilentlyContinue)) { Write-Error 'Azure CLI is not installed.'; $failed=$true }
 else {
  $json=& az network private-endpoint show --name $pe --resource-group $rg --query "{provisioningState:provisioningState,connections:privateLinkServiceConnections[].privateLinkServiceConnectionState.status,manualConnections:manualPrivateLinkServiceConnections[].privateLinkServiceConnectionState.status}" --output json 2>$null
  if ($LASTEXITCODE -ne 0) { Write-Error 'Azure CLI query failed. Check az login, subscription and Reader access.'; $failed=$true }
  else {
   $obj=$json | ConvertFrom-Json
   $states=@(@($obj.connections)+@($obj.manualConnections) | Where-Object { $_ })
   Write-Host "Provisioning: $($obj.provisioningState); connection state(s): $($states -join ', ')"
   if ($obj.provisioningState -ne 'Succeeded' -or $states.Count -eq 0 -or @($states | Where-Object {$_ -ne 'Approved'}).Count -gt 0) { Write-Error 'Endpoint is not fully provisioned and approved.'; $failed=$true }
  }
 }
} else { Write-Host 'Azure CLI check skipped. Set both optional Azure environment variables to enable it.' }
if ($failed) { throw 'Private Endpoint validation found failures. Review the messages above.' }
Write-Host 'Private Endpoint checks completed successfully.'
