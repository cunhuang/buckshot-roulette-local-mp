$ErrorActionPreference = "Stop"
$ws = $PSScriptRoot
$mod = Join-Path $ws "mod"
$pl = Join-Path $mod "work\patch_local"
$tool = Join-Path $mod "tools\gdre_tools.exe"
$exe = Join-Path $mod "work\run\Buckshot Roulette.exe"
$env:APPDATA = Join-Path $mod "appdata"

if (!(Test-Path -LiteralPath $exe)) { throw "Game executable not found: $exe" }
if (!(Test-Path -LiteralPath $tool)) { throw "GDRE tool not found: $tool" }

$common = @(
  "--patch-file=$pl\GlobalVariables.gd=res://scripts/GlobalVariables.gd",
  "--patch-file=$pl\fish_bridge.gd=res://scripts/fish_bridge.gd",
  "--patch-file=$pl\MP_PacketManager.gd=res://multiplayer/scripts/MP_PacketManager.gd",
  "--patch-file=$pl\MP_LobbyManager.gd=res://multiplayer/scripts/MP_LobbyManager.gd",
  "--patch-file=$pl\MP_LobbyController.gd=res://multiplayer/scripts/MP_LobbyController.gd",
  "--patch-file=$pl\MP_PacketVerification.gd=res://multiplayer/scripts/global scripts/MP_PacketVerification.gd",
  "--patch-file=$pl\MP_GameStateManager.gd=res://multiplayer/scripts/global scripts/MP_GameStateManager.gd",
  "--patch-file=$pl\MP_ItemRemover_Main.gd=res://multiplayer/scripts/global scripts/MP_ItemRemover_Main.gd",
  "--patch-file=$pl\MP_ItemManager.gd=res://multiplayer/scripts/user scripts/MP_ItemManager.gd",
  "--patch-file=$pl\MP_ItemInteraction.gd=res://multiplayer/scripts/user scripts/MP_ItemInteraction.gd",
  "--patch-file=$pl\MP_UserInstanceProperties.gd=res://multiplayer/scripts/user scripts/MP_UserInstanceProperties.gd"
)

function Build-Pack([string]$PortFile, [string]$OutputFile) {
  if (Test-Path -LiteralPath $OutputFile) { throw "Refusing to overwrite existing package: $OutputFile" }
  $gdreArgs = @("--headless", "--", "--pck-patch=$exe") + $common + @(
    "--patch-file=$pl\$PortFile=res://fish_bridge_port.txt",
    "--output=$OutputFile"
  )
  $quotedArgs = ($gdreArgs | ForEach-Object { '"' + $_.Replace('"', '\"') + '"' }) -join ' '
  $stdout = "$OutputFile.stdout.log"
  $stderr = "$OutputFile.stderr.log"
  $process = Start-Process -FilePath $tool -ArgumentList $quotedArgs -Wait -PassThru -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr
  if (Test-Path -LiteralPath $stdout) {
    $summary = Select-String -LiteralPath $stdout -Pattern 'Patched PCK file|Error:' | Select-Object -Last 10
    if ($summary) { $summary | ForEach-Object { $_.Line } }
  }
  if (Test-Path -LiteralPath $stderr) { Get-Content -LiteralPath $stderr -Tail 20 }
  if ($process.ExitCode -ne 0) { throw "GDRE failed building $OutputFile with exit code $($process.ExitCode)" }
  if (!(Test-Path -LiteralPath $OutputFile)) { throw "GDRE did not create $OutputFile" }
  Get-Item -LiteralPath $OutputFile | Select-Object Name,Length,LastWriteTime
}

$work = Join-Path $mod "work"
Build-Pack "port_a.txt" (Join-Path $work "mod_a72.pck")
Build-Pack "port_b.txt" (Join-Path $work "mod_b70.pck")


































