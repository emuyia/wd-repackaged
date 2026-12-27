# Makes a copy of nop\<Name> in nop\_build\<Name> that is ready to be packed.
#
# Text files are kept as UTF-8 in this repo, but the game only reads EUC-KR
# (code page 949), so they are converted here. Everything else is copied as is.
# The source files are never changed.
#
# Usage: convert-nop.ps1 -Name whiteday120

param([Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_]+$')][string]$Name)

$ErrorActionPreference = "Stop"

$textExtensions = @('.scp', '.txt', '.ini', '.wdb', '.wep')

$nopDir = Split-Path -Parent $PSScriptRoot
$source = Join-Path $nopDir $Name
$dest = Join-Path $nopDir "_build\$Name"

# both throw on anything they can't convert, instead of writing "?"
$utf8 = New-Object System.Text.UTF8Encoding($false, $true)
$euckr = [System.Text.Encoding]::GetEncoding(949, [System.Text.EncoderFallback]::ExceptionFallback, [System.Text.DecoderFallback]::ExceptionFallback)
$latin1 = [System.Text.Encoding]::GetEncoding(28591)

$script:problems = 0
function Report($file, $line, $text) {
    Write-Host "ERROR: ${file}:${line}: $text"
    $script:problems++
}

function Convert-TextFile($path, $relPath) {
    $bytes = [System.IO.File]::ReadAllBytes($path)

    try {
        $text = $utf8.GetString($bytes)
    } catch {
        $n = 0
        foreach ($line in $latin1.GetString($bytes).Split("`n")) {
            $n++
            try { [void]$utf8.GetString($latin1.GetBytes($line)) }
            catch { Report $relPath $n "not valid UTF-8 (is the file still EUC-KR?)"; return $null }
        }
        Report $relPath 1 "not valid UTF-8"
        return $null
    }

    # the game doesn't expect a byte order mark
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }

    try {
        $result = $euckr.GetBytes($text)
        if ($euckr.GetString($result) -ceq $text) { return ,$result }
    } catch { }

    $n = 0
    foreach ($line in $text.Split("`n")) {
        $n++
        $chars = [System.Globalization.StringInfo]::GetTextElementEnumerator($line)
        while ($chars.MoveNext()) {
            $c = $chars.GetTextElement()
            $ok = $false
            try { $ok = $euckr.GetString($euckr.GetBytes($c)) -ceq $c } catch { }
            if (-not $ok) {
                $code = ($c.ToCharArray() | ForEach-Object { 'U+{0:X4}' -f [int]$_ }) -join ' '
                Report $relPath $n "'$c' ($code) doesn't exist in EUC-KR"
            }
        }
    }
    if ($script:problems -eq 0) { Report $relPath 1 "can't be converted to EUC-KR" }
    return $null
}

if (-not (Test-Path -LiteralPath $source -PathType Container)) {
    Write-Host "ERROR: $source not found"
    exit 1
}

# start clean, so deleted files don't end up in the archive
if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }

$converted = 0
$copied = 0
foreach ($sub in @('data', 'script')) {
    $root = Join-Path $source $sub
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
    [void][System.IO.Directory]::CreateDirectory((Join-Path $dest $sub))

    foreach ($item in Get-ChildItem -LiteralPath $root -Recurse -Force) {
        $relPath = $item.FullName.Substring($source.Length + 1)
        $target = Join-Path $dest $relPath

        if ($item.PSIsContainer) {
            [void][System.IO.Directory]::CreateDirectory($target)
        } elseif ($textExtensions -contains $item.Extension.ToLower()) {
            $result = Convert-TextFile $item.FullName "$Name\$relPath"
            if ($null -ne $result) {
                [System.IO.File]::WriteAllBytes($target, $result)
                $converted++
            }
        } else {
            [System.IO.File]::Copy($item.FullName, $target, $true)
            $copied++
        }
    }
}

if ($script:problems -gt 0) {
    Write-Host "$($script:problems) problem(s) in $Name, nothing was packed"
    exit 1
}

Write-Host "${Name}: $converted text files converted to EUC-KR, $copied other files copied"
exit 0
