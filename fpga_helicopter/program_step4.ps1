param(
    [string]$QuartusBin = "C:\APPSTORE\Quatus\quartus\bin64"
)

$ErrorActionPreference = "Stop"
$quartusPgm = Join-Path $QuartusBin "quartus_pgm.exe"
$sof = Join-Path $PSScriptRoot "output_files\fpga_helicopter.sof"

if (-not (Test-Path -LiteralPath $quartusPgm -PathType Leaf)) {
    throw "Quartus Programmer not found: $quartusPgm. Pass -QuartusBin with the Quartus bin64 folder."
}
if (-not (Test-Path -LiteralPath $sof -PathType Leaf)) {
    throw "SOF file not found: $sof. Compile the fpga_helicopter project first."
}

$hardwareOutput = @(& $quartusPgm -l 2>&1)
$hardwareExit = $LASTEXITCODE
$hardwareLines = @($hardwareOutput | ForEach-Object { $_.ToString() })
if ($hardwareExit -ne 0) {
    $hardwareLines | ForEach-Object { Write-Host $_ }
    throw "Quartus could not enumerate JTAG hardware (exit $hardwareExit)."
}

$cables = @(
    foreach ($line in $hardwareLines) {
        if ($line -match '^\s*\d+\)\s+(.+?)\s*$') {
            $Matches[1]
        }
    }
)
if ($cables.Count -eq 0) {
    throw "No JTAG hardware detected. Connect the board's USB-Blaster/JTAG programming cable to this PC, then rerun this script."
}

Write-Host "Detected JTAG hardware:"
for ($i = 0; $i -lt $cables.Count; $i++) {
    Write-Host ("  [{0}] {1}" -f ($i + 1), $cables[$i])
}

$selection = 1
if ($cables.Count -gt 1) {
    $answer = Read-Host "Select the board cable number"
    if ($answer -notmatch '^\d+$' -or [int]$answer -lt 1 -or [int]$answer -gt $cables.Count) {
        throw "Invalid cable selection."
    }
    $selection = [int]$answer
}
$cable = $cables[$selection - 1]

Write-Host "Programming $sof via $cable ..."
$programOutput = @(& $quartusPgm -c $cable -m JTAG -o "p;$sof" 2>&1)
$programExit = $LASTEXITCODE
$programOutput | ForEach-Object { Write-Host $_ }
if ($programExit -ne 0) {
    throw "Programming/verification failed (quartus_pgm exit $programExit)."
}
Write-Host "FPGA configuration completed successfully."
