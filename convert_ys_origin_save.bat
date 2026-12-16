<# :
@echo off
rem Ys Origin save converter: Nintendo Switch <-> PC. See README.md.
rem The top section is batch. The rest of this file is PowerShell.
setlocal
set "YSO_SELF=%~f0"
set "YSO_DIR=%~dp0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "& ([ScriptBlock]::Create((Get-Content -LiteralPath $env:YSO_SELF -Raw)))"
echo.
pause
exit /b
#>

$ErrorActionPreference = 'Stop'

$PcSize     = 8136          # 0x1FC8: size of a PC save
$SwitchSize = 8140          # PC size plus four zero bytes
$Mask32     = [uint64]4294967295
$CrcPoly    = [uint64]3988292384   # 0xEDB88320, standard CRC-32
$Latin1     = [Text.Encoding]::GetEncoding(28591)

# Map ID -> area name, as listed in the PC executable. The leading spaces are intentional.
$Areas = @{
    27  = " 1F - Search Party's Base"
    36  = " 4F - Wailing Blue"
    38  = " 5F - Beast's Chamber"
    49  = " 6F - Flooded Prison"
    61  = " 9F - Arthropod's Chamber"
    62  = " 7F - Flooded Prison 2"
    70  = " 8F - Flooded Prison 3"
    72  = "10F - Guilty Fire"
    78  = "11F - Guilty Fire 2"
    86  = "13F - Construct's Chamber"
    87  = "12F - Devil's Corridor"
    99  = "14F - Silent Sands"
    119 = "17F - Creeper's Chamber"
    128 = "Rado's Annex"
    129 = "18F - Blighted Blood"
    139 = "20F - Blighted Blood 2"
    143 = "21F - Mantid's Chamber"
    153 = "22F - Demonic Core"
    158 = "23F - Demonic Core 2"
    164 = "25F - Devil's Throne"
    166 = "24F - Hall of Reflection"
    172 = "Tower Summit"
}

function Read-U32([byte[]]$Data, [int]$Offset) {
    [BitConverter]::ToUInt32($Data, $Offset)
}

$CrcTable = New-Object 'uint64[]' 256
for ($n = 0; $n -lt 256; $n++) {
    [uint64]$c = $n
    for ($bit = 0; $bit -lt 8; $bit++) {
        if ($c -band [uint64]1) { $c = ($c -shr 1) -bxor $CrcPoly } else { $c = $c -shr 1 }
    }
    $CrcTable[$n] = $c
}

function Get-Crc32([byte[]]$Data, [int]$Start, [int]$Length) {
    [uint64]$crc = $Mask32
    for ($i = $Start; $i -lt $Start + $Length; $i++) {
        $index = [int](($crc -bxor [uint64]$Data[$i]) -band [uint64]255)
        $crc = ($crc -shr 8) -bxor $CrcTable[$index]
    }
    $crc -bxor $Mask32
}

# Scrambles ($Sign = 1) or descrambles ($Sign = -1) bytes $Start to $End-1 in place.
function Invoke-Scramble([byte[]]$Data, [int]$Start, [int]$End, [uint64]$Key, [int]$Sign) {
    if ($Key -eq 0) { return }
    for ($i = $Start; $i -lt $End; $i++) {
        $Key = ($Key * [uint64]15625) -band $Mask32
        $k = [int](($Key -shr 16) -band [uint64]255)
        $Data[$i] = [byte](([int]$Data[$i] + $Sign * $k + 256) % 256)
    }
}

# Checks a file and returns its platform plus a descrambled copy, or a problem.
function Read-Save([byte[]]$Data) {
    if ($Data.Length -ne $PcSize -and $Data.Length -ne $SwitchSize) { return @{ Problem = "unexpected file size ($($Data.Length) bytes)" } }
    if ((Read-U32 $Data 0) -ne 0x004F7359) { return @{ Problem = 'missing the YsO signature' } }
    if ((Read-U32 $Data 8) -ne $PcSize)    { return @{ Problem = 'unexpected size field in the header' } }

    $version = Read-U32 $Data 4
    if ($version -eq 1 -and $Data.Length -eq $PcSize) { $platform = 'PC' }
    elseif ($version -eq 3 -and $Data.Length -eq $SwitchSize -and (Read-U32 $Data $PcSize) -eq 0) { $platform = 'Switch' }
    else { return @{ Problem = "unrecognised version ($version) and size ($($Data.Length)) combination" } }

    if ((Get-Crc32 $Data 0x30 0x30) -ne (Read-U32 $Data 0x0C)) { return @{ Problem = 'first checksum does not match' } }
    $plain = [byte[]]$Data.Clone()
    Invoke-Scramble $plain 0x30 0xD0 (Read-U32 $Data 0x10) -1
    if ((Get-Crc32 $Data 0xD0 ($PcSize - 0xD0)) -ne (Read-U32 $plain 0xC4)) { return @{ Problem = 'second checksum does not match' } }
    Invoke-Scramble $plain 0xD0 $PcSize (Read-U32 $plain 0xC0) -1

    return @{ Platform = $platform; Plain = $plain }
}

# Returns the location text for the target platform, or $null to leave it unchanged.
function Get-NewLocation([byte[]]$Plain, [string]$Target) {
    $current = $Latin1.GetString($Plain, 0x90, 0x30).Split([char]0)[0]
    $map = [int](Read-U32 $Plain 0x264)

    if ($Target -eq 'Switch') {
        if ($current -match '^save_\d\d__\d+$') { return $null }
        return "save_03__$map"
    }

    if ($current -notmatch '^save_\d\d__\d+$' -or -not $Areas.ContainsKey($map)) { return $null }
    # The game shows "Tower Entrance" for map 27 when the value at 0x18A4 is 3.
    if ($map -eq 27 -and (Read-U32 $Plain 0x18A4) -eq 3) { return 'Tower Entrance' }
    return $Areas[$map]
}

function Convert-Save([byte[]]$Data, $Save) {
    if ($Save.Platform -eq 'Switch') { $target = 'PC'; $size = $PcSize; $version = 1 }
    else                             { $target = 'Switch'; $size = $SwitchSize; $version = 3 }

    # New arrays start as zeros, so the four extra Switch bytes are already 00.
    $out = New-Object 'byte[]' $size
    [Array]::Copy($Data, $out, $PcSize)
    $out[4] = [byte]$version

    $location = Get-NewLocation $Save.Plain $target
    if ($null -ne $location) {
        # Rewrite the 48-byte location field, then rescramble the block that holds it.
        # Neither checksum covers this field.
        $block = [byte[]]$Save.Plain.Clone()
        [Array]::Clear($block, 0x90, 0x30)
        $text = $Latin1.GetBytes($location)
        [Array]::Copy($text, 0, $block, 0x90, $text.Length)
        Invoke-Scramble $block 0x30 0xD0 (Read-U32 $Data 0x10) 1
        [Array]::Copy($block, 0x30, $out, 0x30, 0xA0)
    }
    return @{ Bytes = $out; Target = $target; Location = $location }
}

$sourceDir = $env:YSO_DIR

Write-Host 'Ys Origin save converter (Switch <-> PC)'
Write-Host "Looking in: $sourceDir"
Write-Host ''

$saves = @(Get-ChildItem -LiteralPath $sourceDir -File | Where-Object { $_.Name -match '^yso_\d\d\.bin$' })
if ($saves.Count -eq 0) {
    Write-Host 'No save files (yso_00.bin, yso_01.bin, ...) found.'
    Write-Host 'Put this .bat file in the same folder as your saves and run it again.'
    return
}

$converted = 0
foreach ($file in $saves) {
    try {
        $data = [IO.File]::ReadAllBytes($file.FullName)
        $save = Read-Save $data
        if ($save.Problem) {
            Write-Host "SKIPPED    $($file.Name): $($save.Problem)"
            continue
        }

        $result = Convert-Save $data $save
        $folder = 'converted_' + $result.Target.ToLower()
        $outputDir = Join-Path $sourceDir $folder
        [void][IO.Directory]::CreateDirectory($outputDir)
        [IO.File]::WriteAllBytes((Join-Path $outputDir $file.Name), $result.Bytes)

        $note = if ($null -ne $result.Location) { " (location: $($result.Location.Trim()))" } else { '' }
        Write-Host "CONVERTED  $($file.Name): $($save.Platform) -> $($result.Target), saved in $folder$note"
        $converted++
    }
    catch {
        Write-Host "FAILED     $($file.Name): $($_.Exception.Message)"
    }
}

Write-Host ''
Write-Host "$converted of $($saves.Count) file(s) converted. Your original files were not changed."
