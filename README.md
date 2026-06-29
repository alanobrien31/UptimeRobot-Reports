# UptimeRobot PowerShell Reporting Scripts

PowerShell scripts for generating UptimeRobot availability and response-time reports, with optional email delivery through SendGrid.

The scripts can be used to:

- Export all UptimeRobot monitor IDs to CSV.
- Generate an executive uptime summary for all monitors.
- Generate a selected-monitor monthly report.
- Email HTML reports using SendGrid.
- Include response-time charts for the final 7 days of the reporting period.

## Repository Contents

| Script | Purpose |
| --- | --- |
| `utr-get-monitorids.ps1` | Retrieves all UptimeRobot monitors and exports their IDs, names, and URLs to CSV. Useful for finding monitor IDs to include in reports. |
| `utr-selected-report.ps1` | Generates an HTML monthly report for a configured list of selected monitors and emails it through SendGrid. |
| `utr-executive-summary.ps1` | Generates an executive summary across all monitors, exports a CSV dataset, includes top availability and response-time tables, and emails the report through SendGrid. |

## Requirements

- Windows PowerShell
- A UptimeRobot API key
- A SendGrid API key, for scripts that send email
- Access to write files under `C:\Temp`
- .NET Windows Forms charting support via `System.Windows.Forms.DataVisualization`

## Environment Variables

Before running the scripts, set the required API keys as environment variables.

```powershell
$env:UPTIMEROBOT_API_KEY = "your-uptimerobot-api-key"
$env:SENDGRID_API_KEY = "your-sendgrid-api-key"
```

`SENDGRID_API_KEY` is only required for the email-report scripts.

## Configuration

Each report script contains configuration values near the top of the file.

### Email settings

```powershell
$FromEmail = "itdonotreply@ehs.com"

$ToEmails = @(
    "aobrien@ehs.com"
)
```

Update these before running in another environment.

### Report output folder

```powershell
$ReportFolder = "C:\Temp\UptimeRobotReports"
```

The scripts create this folder automatically if it does not already exist.

### Selected monitor IDs

`utr-selected-report.ps1` uses `$SelectedMonitorIds` to decide which monitors appear in the monthly report.

```powershell
$SelectedMonitorIds = @(
    "797803012",
    "799598911"
)
```

Use `utr-get-monitorids.ps1` to export available monitor IDs.

### Executive summary graph monitors

`utr-executive-summary.ps1` reports across all monitors, but only generates charts for the IDs listed in `$SelectedGraphMonitorIds`.

```powershell
$SelectedGraphMonitorIds = @(
    "123456789",
    "987654321"
)
```

### SLA target

The executive summary marks monitors below the configured SLA target.

```powershell
$SlaTarget = 99.9
```

## Usage

### 1. Export monitor IDs

```powershell
.\utr-get-monitorids.ps1
```

Output:

```text
C:\Temp\UptimeRobotMonitors.csv
```

The CSV includes:

- `id`
- `friendly_name`
- `url`

### 2. Generate the selected monthly report

Edit `$SelectedMonitorIds`, `$FromEmail`, and `$ToEmails` in `utr-selected-report.ps1`, then run:

```powershell
.\utr-selected-report.ps1
```

This sends an HTML email containing:

- Monitor name
- Monthly uptime percentage
- Average response time for the final 7 days of the previous month
- Embedded response-time charts

### 3. Generate the executive summary

Edit `$SelectedGraphMonitorIds`, `$SlaTarget`, `$FromEmail`, and `$ToEmails` in `utr-executive-summary.ps1`, then run:

```powershell
.\utr-executive-summary.ps1
```

This sends an HTML email containing:

- Total monitor count
- Overall average uptime
- SLA target
- Count of monitors below SLA
- Top 10 lowest uptime monitors
- Top 10 slowest monitors by average response time over the final 7 days
- Selected response-time charts
- Attached CSV export of all monitor report data

CSV output is saved to:

```text
C:\Temp\UptimeRobotReports\UptimeRobot-Executive-Summary-<Month-Year>.csv
```

## Reporting Period

Both report scripts currently calculate the previous calendar month.

For example, if the script is run in June, the reporting period is May 1 through May 31.

> Note: Some headings and variable names in `utr-executive-summary.ps1` refer to a “quarterly” summary, but the current date logic uses the previous month. Rename the headings or update the date-range function if a true quarterly report is required.

## How the Reports Work

The scripts call the UptimeRobot `getMonitors` API endpoint using `Invoke-RestMethod`.

For report scripts, the API request includes:

- `custom_uptime_ranges` for the reporting period
- `response_times = 1`
- `response_times_start_date` set to the final 7 days of the reporting period
- `response_times_average = 1440`, which requests daily average response times

Charts are generated as PNG files and embedded into the email body as Base64 images.

## Output Files

| File | Created By | Description |
| --- | --- | --- |
| `C:\Temp\UptimeRobotMonitors.csv` | `utr-get-monitorids.ps1` | Export of all monitor IDs, names, and URLs. |
| `C:\Temp\UptimeRobotReports\*.png` | Report scripts | Response-time charts for selected monitors. |
| `C:\Temp\UptimeRobotReports\UptimeRobot-Executive-Summary-<Month-Year>.csv` | `utr-executive-summary.ps1` | Full executive summary dataset. |

## Security Notes

Do not commit API keys to GitHub.

Use environment variables, CI/CD secrets, or a secure secrets manager for:

- `UPTIMEROBOT_API_KEY`
- `SENDGRID_API_KEY`

If using GitHub Actions, store these values as repository secrets.

## Suggested GitHub Actions Usage

These scripts can be scheduled in GitHub Actions using repository secrets.

Example schedule for a monthly run:

```yaml
name: UptimeRobot Monthly Report

on:
  schedule:
    - cron: "0 9 1 * *"
  workflow_dispatch:

jobs:
  report:
    runs-on: windows-latest

    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Run selected monthly report
        shell: pwsh
        env:
          UPTIMEROBOT_API_KEY: ${{ secrets.UPTIMEROBOT_API_KEY }}
          SENDGRID_API_KEY: ${{ secrets.SENDGRID_API_KEY }}
        run: .\utr-selected-report.ps1
```

## Troubleshooting

### Missing API key

If an API key is missing, the scripts throw an error such as:

```text
Missing UPTIMEROBOT_API_KEY
```

Set the required environment variable and run the script again.

### No charts generated

Charts are only created when UptimeRobot returns response-time data for the monitor.

Check that:

- The monitor ID is correct.
- Response-time data is available in UptimeRobot.
- The API plan supports the requested data.

### Email not received

Check that:

- `SENDGRID_API_KEY` is valid.
- `$FromEmail` is a verified sender in SendGrid.
- `$ToEmails` contains the correct recipients.
- The SendGrid account is not blocked, suspended, or rate limited.

## License

Add your preferred license before publishing this repository.
