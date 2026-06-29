# utr-executive-summary.ps1

$UptimeRobotApiKey = $env:UPTIMEROBOT_API_KEY
$SendGridApiKey    = $env:SENDGRID_API_KEY

$FromEmail = "itdonotreply@ehs.com"

$ToEmails = @(
    "aobrien@ehs.com"
)

$SlaTarget = 99.9

$SelectedGraphMonitorIds = @(
    "123456789",
    "987654321"
)

$ReportFolder = "C:\Temp\UptimeRobotReports"
New-Item -ItemType Directory -Path $ReportFolder -Force | Out-Null

if ([string]::IsNullOrWhiteSpace($UptimeRobotApiKey)) { throw "Missing UPTIMEROBOT_API_KEY" }
if ([string]::IsNullOrWhiteSpace($SendGridApiKey)) { throw "Missing SENDGRID_API_KEY" }

Add-Type -AssemblyName System.Windows.Forms.DataVisualization

function Get-PreviousMonthRange {
    $today = Get-Date

    $startCurrentMonth = Get-Date `
        -Year $today.Year `
        -Month $today.Month `
        -Day 1 `
        -Hour 0 `
        -Minute 0 `
        -Second 0

    $monthStart = $startCurrentMonth.AddMonths(-1)
    $monthEnd   = $startCurrentMonth.AddSeconds(-1)

    return @{
        Start = $monthStart
        End   = $monthEnd
        Label = $monthStart.ToString("MMMM yyyy")
    }
}

function Convert-ToUnixTime {
    param([datetime]$Date)

    $epoch = Get-Date "1970-01-01T00:00:00Z"
    return [int][math]::Floor(($Date.ToUniversalTime() - $epoch).TotalSeconds)
}

function Convert-StatusCode {
    param($Status)

    switch ($Status) {
        0 { "Paused" }
        1 { "Not checked yet" }
        2 { "Up" }
        8 { "Seems down" }
        9 { "Down" }
        default { "Unknown" }
    }
}

function Get-AllUptimeRobotMonitors {
    param(
        [int]$RangeStart,
        [int]$RangeEnd
    )

    $all = @()
    $offset = 0
    $limit = 50

    $responseTimeStart = $RangeEnd - (7 * 24 * 60 * 60)

    do {
        $body = @{
            api_key                   = $UptimeRobotApiKey
            format                    = "json"
            limit                     = $limit
            offset                    = $offset
            custom_uptime_ranges      = "${RangeStart}_${RangeEnd}"

            response_times            = "1"
            response_times_start_date = $responseTimeStart
            response_times_end_date   = $RangeEnd
            response_times_average    = "1440"
            response_times_limit      = "1000"
        }

        $response = Invoke-RestMethod `
            -Uri "https://api.uptimerobot.com/v2/getMonitors" `
            -Method Post `
            -Body $body `
            -ContentType "application/x-www-form-urlencoded"

        if ($response.stat -ne "ok") {
            throw "UptimeRobot API failed: $($response | ConvertTo-Json -Depth 10)"
        }

        $all += $response.monitors
        $offset += $limit

        Write-Host "Retrieved $($all.Count) monitors..."

        Start-Sleep -Milliseconds 250

    } while ($response.monitors.Count -eq $limit)

    return $all
}

function Get-UptimeRobotMonitorsById {
    param(
        [string[]]$MonitorIds,
        [int]$RangeStart,
        [int]$RangeEnd
    )

    if ($MonitorIds.Count -eq 0) {
        return @()
    }

    $responseTimeStart = $RangeEnd - (7 * 24 * 60 * 60)

    $body = @{
        api_key                   = $UptimeRobotApiKey
        format                    = "json"
        monitors                  = ($MonitorIds -join "-")
        custom_uptime_ranges      = "${RangeStart}_${RangeEnd}"

        response_times            = "1"
        response_times_start_date = $responseTimeStart
        response_times_end_date   = $RangeEnd
        response_times_average    = "1440"
        response_times_limit      = "1000"
    }

    $response = Invoke-RestMethod `
        -Uri "https://api.uptimerobot.com/v2/getMonitors" `
        -Method Post `
        -Body $body `
        -ContentType "application/x-www-form-urlencoded"

    if ($response.stat -ne "ok") {
        throw "UptimeRobot API failed: $($response | ConvertTo-Json -Depth 10)"
    }

    return $response.monitors
}

function New-ResponseTimeChart {
    param(
        $Monitor,
        [string]$OutputPath
    )

    if (-not $Monitor.response_times -or $Monitor.response_times.Count -eq 0) {
        return $null
    }

    $chart = New-Object System.Windows.Forms.DataVisualization.Charting.Chart
    $chart.Width = 900
    $chart.Height = 350

    $area = New-Object System.Windows.Forms.DataVisualization.Charting.ChartArea
    $area.AxisX.LabelStyle.Format = "MM-dd"
    $area.AxisX.Title = "Date"
    $area.AxisY.Title = "Response Time ms"
    $chart.ChartAreas.Add($area)

    $series = New-Object System.Windows.Forms.DataVisualization.Charting.Series
    $series.Name = "Response Time"
    $series.ChartType = "Line"
    $series.BorderWidth = 2
    $series.XValueType = "DateTime"

    foreach ($point in $Monitor.response_times) {
        $date = ([DateTimeOffset]::FromUnixTimeSeconds([int64]$point.datetime)).LocalDateTime
        [void]$series.Points.AddXY($date, [double]$point.value)
    }

    $chart.Series.Add($series)

    $title = New-Object System.Windows.Forms.DataVisualization.Charting.Title
    $title.Text = "$($Monitor.friendly_name) - Final 7 Days Avg Response Time"
    $chart.Titles.Add($title)

    $chart.SaveImage($OutputPath, "Png")
    return $OutputPath
}

function Send-SendGridEmail {
    param(
        [string]$Subject,
        [string]$HtmlBody,
        [string]$AttachmentPath
    )

    $toRecipients = @(
        foreach ($email in $ToEmails) {
            @{ email = $email }
        }
    )

    $attachments = @()

    if ($AttachmentPath -and (Test-Path $AttachmentPath)) {
        $attachmentBytes = [IO.File]::ReadAllBytes($AttachmentPath)
        $attachmentBase64 = [Convert]::ToBase64String($attachmentBytes)

        $attachments += @{
            content     = $attachmentBase64
            type        = "text/csv"
            filename    = Split-Path $AttachmentPath -Leaf
            disposition = "attachment"
        }
    }

    $payload = @{
        personalizations = @(
            @{
                to = @($toRecipients)
            }
        )
        from = @{
            email = $FromEmail
        }
        subject = $Subject
        content = @(
            @{
                type  = "text/html"
                value = $HtmlBody
            }
        )
        attachments = @($attachments)
    } | ConvertTo-Json -Depth 20

    Invoke-RestMethod `
        -Uri "https://api.sendgrid.com/v3/mail/send" `
        -Method Post `
        -Headers @{
            Authorization = "Bearer $SendGridApiKey"
            "Content-Type" = "application/json"
        } `
        -Body $payload
}

$month = Get-PreviousMonthRange
$rangeStart = Convert-ToUnixTime $month.Start
$rangeEnd = Convert-ToUnixTime $month.End

$monitors = Get-AllUptimeRobotMonitors `
    -RangeStart $rangeStart `
    -RangeEnd $rangeEnd

$reportRows = foreach ($monitor in $monitors) {
    $uptime = [double]$monitor.custom_uptime_ranges

    $avgResponse = $null
    if ($monitor.response_times -and $monitor.response_times.Count -gt 0) {
        $avgResponse = [math]::Round((($monitor.response_times | Measure-Object value -Average).Average), 2)
    }

    [pscustomobject]@{
        Id                   = $monitor.id
        Name                 = $monitor.friendly_name
        URL                  = $monitor.url
        Status               = Convert-StatusCode $monitor.status
        QuarterUptimePercent = $uptime
        AvgResponseMsFinal7D = $avgResponse
        BelowSLA             = if ($uptime -lt $SlaTarget) { "Yes" } else { "No" }
    }
}

$totalMonitors = $reportRows.Count
$overallUptime = [math]::Round((($reportRows | Measure-Object QuarterUptimePercent -Average).Average), 3)
$belowSlaCount = ($reportRows | Where-Object { $_.QuarterUptimePercent -lt $SlaTarget }).Count

$top10LowestUptime = $reportRows |
    Sort-Object QuarterUptimePercent |
    Select-Object -First 10

$top10Slowest = $reportRows |
    Where-Object { $_.AvgResponseMsFinal7D -ne $null } |
    Sort-Object AvgResponseMsFinal7D -Descending |
    Select-Object -First 10

$csvPath = Join-Path $ReportFolder "UptimeRobot-Executive-Summary-$($month.Label.Replace(' ', '-')).csv"
$reportRows | Export-Csv -Path $csvPath -NoTypeInformation

$graphMonitors = Get-UptimeRobotMonitorsById `
    -MonitorIds $SelectedGraphMonitorIds `
    -RangeStart $rangeStart `
    -RangeEnd $rangeEnd

$chartFiles = @()

foreach ($monitor in $graphMonitors) {
    $safeName = $monitor.friendly_name -replace '[\\/:*?"<>|]', '_'
    $chartPath = Join-Path $ReportFolder "$safeName-response-time-final-7-days.png"

    $chart = New-ResponseTimeChart `
        -Monitor $monitor `
        -OutputPath $chartPath

    if ($chart) {
        $chartFiles += $chart
    }
}

$lowestUptimeRows = foreach ($row in $top10LowestUptime) {
@"
<tr>
<td>$($row.Name)</td>
<td>$($row.URL)</td>
<td>$($row.QuarterUptimePercent)%</td>
<td>$($row.Status)</td>
</tr>
"@
}

$slowestRows = foreach ($row in $top10Slowest) {
@"
<tr>
<td>$($row.Name)</td>
<td>$($row.URL)</td>
<td>$($row.AvgResponseMsFinal7D)</td>
<td>$($row.QuarterUptimePercent)%</td>
</tr>
"@
}

$chartHtml = foreach ($chartFile in $chartFiles) {
    $base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($chartFile))
    $fileName = Split-Path $chartFile -Leaf

@"
<h3>$fileName</h3>
<img src="data:image/png;base64,$base64" style="max-width:900px;width:100%;border:1px solid #ddd;" />
<br />
"@
}

$html = @"
<html>
<head>
<style>
body { font-family: Arial, sans-serif; }
.summary-box { padding: 12px; border: 1px solid #ddd; background-color: #f8f8f8; margin-bottom: 20px; }
table { border-collapse: collapse; width: 100%; margin-bottom: 25px; }
th, td { border: 1px solid #ddd; padding: 8px; }
th { background-color: #f2f2f2; text-align: left; }
</style>
</head>
<body>

<h2>UptimeRobot Executive Quarterly Summary - $($month.Label)</h2>
<p>Reporting period: $($month.Start.ToString("yyyy-MM-dd")) to $($month.End.ToString("yyyy-MM-dd")) UTC</p>

<div class="summary-box">
<p><strong>Total monitors:</strong> $totalMonitors</p>
<p><strong>Overall uptime:</strong> $overallUptime%</p>
<p><strong>SLA target:</strong> $SlaTarget%</p>
<p><strong>Monitors below SLA:</strong> $belowSlaCount</p>
</div>

<h3>Top 10 Lowest Uptime Monitors</h3>
<table>
<tr>
<th>Monitor</th>
<th>URL</th>
<th>Quarter Uptime</th>
<th>Status</th>
</tr>
$($lowestUptimeRows -join "`n")
</table>

<h3>Top 10 Slowest Average Response Time - Final 7 Days of Quarter</h3>
<table>
<tr>
<th>Monitor</th>
<th>URL</th>
<th>Avg Response ms</th>
<th>Quarter Uptime</th>
</tr>
$($slowestRows -join "`n")
</table>

<h3>Selected Monitor Graphs - Final 7 Days of Quarter</h3>
$($chartHtml -join "`n")

<p>The full monitor dataset is attached as a CSV.</p>
<p>Generated automatically via PowerShell.</p>

</body>
</html>
"@

Send-SendGridEmail `
    -Subject "UptimeRobot Executive Monthly Audit - $($month.Label)" `
    -HtmlBody $html `
    -AttachmentPath $csvPath

Write-Host "Executive summary sent for $($month.Label)."
Write-Host "CSV exported to $csvPath"