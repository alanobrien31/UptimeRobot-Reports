$UptimeRobotApiKey = $env:UPTIMEROBOT_API_KEY

$allMonitors = @()
$offset = 0
$limit = 50

do {
    $response = Invoke-RestMethod `
        -Uri "https://api.uptimerobot.com/v2/getMonitors" `
        -Method Post `
        -Body @{
            api_key = $UptimeRobotApiKey
            format  = "json"
            limit   = $limit
            offset  = $offset
        } `
        -ContentType "application/x-www-form-urlencoded"

    $allMonitors += $response.monitors
    $offset += $limit

    Write-Host "Retrieved $($allMonitors.Count) monitors..."

} while ($response.monitors.Count -eq $limit)

$allMonitors |
    Select-Object id, friendly_name, url |
    Export-Csv "C:\Temp\UptimeRobotMonitors.csv" -NoTypeInformation

Write-Host "Exported $($allMonitors.Count) monitors to C:\Temp\UptimeRobotMonitors.csv"