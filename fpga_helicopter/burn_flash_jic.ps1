# 一键将 fpga_helicopter.sof 转为适配正点原子新起点 V2 (W25Q16) 的 .jic 并烧录进板载 Flash
param(
    [switch]$OnlyMakeJic
)

$ErrorActionPreference = "Stop"
$quartusBin = "C:\APPSTORE\Quatus\quartus\bin64"
$projDir    = Split-Path -Parent $MyInvocation.MyCommand.Path
$sofPath    = Join-Path $projDir "output_files\fpga_helicopter.sof"
$jicPath    = Join-Path $projDir "output_files\fpga_helicopter.jic"

if (-not (Test-Path $sofPath)) {
    throw "找不到 $sofPath，请先编译 Quartus 工程！"
}

Write-Host "[1/2] 正在生成适配 W25Q16 (EPCS16, 忽略芯片 ID 检查) 的 .jic 文件..." -ForegroundColor Cyan
& "$quartusBin\quartus_cpf.exe" -c -d EPCS16 -s EP4CE10 -o ignore_epcs_id_check=on "$sofPath" "$jicPath"
if ($LASTEXITCODE -ne 0) { throw "quartus_cpf 生成 .jic 失败！" }
Write-Host "已生成: $jicPath" -ForegroundColor Green

if ($OnlyMakeJic) { return }

Write-Host "[2/2] 正在通过 USB-Blaster (JTAG SFL) 烧录到板载 W25Q16 Flash（约需 15~30 秒，请勿断电）..." -ForegroundColor Yellow
& "$quartusBin\quartus_pgm.exe" -m JTAG -o "ipv;$jicPath"
if ($LASTEXITCODE -ne 0) { throw "烧录 .jic 失败，请检查 USB-Blaster 连接与开发板供电！" }

Write-Host "`n烧录成功！请按一次板载电源开关【断电再重新上电】，即可秒进游戏（无需再连电脑下载）！" -ForegroundColor Green
