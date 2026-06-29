# utr-selected-monthly-report.ps1
#"797803012","Accelerate"
#"799598911","Chemical Management"
#"797977757","Contractor Compliance"
#"796951488","Control Of Work"
#"797698516","EHS Safety"
#"798752479","Risk"
#"800579545","Training & Learning"
#"802103996","eSuite"
#"802135579","Industrial Ergo"
#"802373995","Industrial Hygiene"
#"803358931","Accelerate OpRisk"
#"803358957","Accelerate OpRisk-EU"

$UptimeRobotApiKey = $env:UPTIMEROBOT_API_KEY
$SendGridApiKey    = $env:SENDGRID_API_KEY

$FromEmail = "itdonotreply@ehs.com"

$ToEmails = @(
    "aobrien@ehs.com"
)

$SelectedMonitorIds = @(
    "797803012",
    "799598911",
    "797977757",
    "796951488",
    "797698516",
    "798752479",
    "800579545",
    "802103996",
    "802135579",
    "802373995",
    "803358931",
    "803358957"
)

$ReportFolder = "C:\Temp\UptimeRobotReports"
New-Item -ItemType Directory -Path $ReportFolder -Force | Out-Null

if ([string]::IsNullOrWhiteSpace($UptimeRobotApiKey)) {
    throw "Missing UPTIMEROBOT_API_KEY environment variable."
}

if ([string]::IsNullOrWhiteSpace($SendGridApiKey)) {
    throw "Missing SENDGRID_API_KEY environment variable."
}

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

function Get-UptimeRobotMonitor {
    param(
        [string[]]$MonitorIds,
        [int]$RangeStart,
        [int]$RangeEnd
    )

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
    $area.AxisY.Minimum = 0
    $chart.ChartAreas.Add($area)

    $series = New-Object System.Windows.Forms.DataVisualization.Charting.Series
    $series.Name = "Response Time"
    $series.ChartType = [System.Windows.Forms.DataVisualization.Charting.SeriesChartType]::Line
    $series.BorderWidth = 2
    $series.XValueType = [System.Windows.Forms.DataVisualization.Charting.ChartValueType]::DateTime

    foreach ($point in $Monitor.response_times) {
        $date = ([DateTimeOffset]::FromUnixTimeSeconds([int64]$point.datetime)).LocalDateTime
        [void]$series.Points.AddXY($date.ToOADate(), [double]$point.value)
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
        [string]$HtmlBody
    )

    $toRecipients = @(
        foreach ($email in $ToEmails) {
            @{ email = $email }
        }
    )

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
$rangeEnd   = Convert-ToUnixTime $month.End

$monitors = Get-UptimeRobotMonitor `
    -MonitorIds $SelectedMonitorIds `
    -RangeStart $rangeStart `
    -RangeEnd $rangeEnd

$chartFiles = @()

$rows = foreach ($monitor in $monitors) {
    $safeName = $monitor.friendly_name -replace '[\\/:*?"<>|]', '_'
    $chartPath = Join-Path $ReportFolder "$safeName-response-time-final-7-days.png"

    $chart = New-ResponseTimeChart `
        -Monitor $monitor `
        -OutputPath $chartPath

    if ($chart) {
        $chartFiles += $chart
    }

    $avgResponse = $null

    if ($monitor.response_times -and $monitor.response_times.Count -gt 0) {
        $avgResponse = [math]::Round((($monitor.response_times | Measure-Object value -Average).Average), 2)
    }

    [pscustomobject]@{
        Name          = $monitor.friendly_name
        Uptime        = $monitor.custom_uptime_ranges
        AvgResponseMs = $avgResponse
    }
}

$htmlRows = foreach ($row in $rows) {
@"
<tr>
<td>$($row.Name)</td>
<td>$($row.Uptime)%</td>
<td>$($row.AvgResponseMs)</td>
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
body {
    font-family: Arial, sans-serif;
}
table {
    border-collapse: collapse;
    width: 100%;
}
th, td {
    border: 1px solid #ddd;
    padding: 8px;
}
th {
    background-color: #f2f2f2;
    text-align: left;
}
</style>
</head>
<body>

<h2>Selected UptimeRobot Monthly Report - $($month.Label)</h2>

<p>
Reporting period:
$($month.Start.ToString("yyyy-MM-dd"))
to
$($month.End.ToString("yyyy-MM-dd"))
UTC
</p>

<table>
<tr>
<th>Monitor</th>
<th>Monthly Uptime</th>
<th>Avg Response ms - Final 7 Days</th>
</tr>
$($htmlRows -join "`n")
</table>

<h2>Response Time Charts - Final 7 Days of Month</h2>
$($chartHtml -join "`n")

<p>Generated automatically via PowerShell.</p>

</body>
</html>
"@

Send-SendGridEmail `
    -Subject "Selected UptimeRobot Monthly Report - $($month.Label)" `
    -HtmlBody $html

Write-Host "Selected monthly monitor report sent for $($month.Label)."