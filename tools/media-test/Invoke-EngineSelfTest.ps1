#requires -Version 7.0
<#
Vixen OS - self-test of the media test engine. Touches NO disk: it works on one
temporary file under %TEMP% and removes that file at the end.

It proves the engine can FAIL, not only pass: after a clean write + verify it damages
three chunks on purpose and checks that each one is reported with the right label.
#>
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'VixenMedia.Engine.cs')

$chunk = 4MB; $count = 16
$file = Join-Path ([IO.Path]::GetTempPath()) ("vixen-selftest-{0}.bin" -f [guid]::NewGuid().ToString('N'))
$nonce = [uint64]0x1122334455667788
$fail = [System.Collections.Generic.List[string]]::new()
try {
    $fs = [IO.File]::Create($file); $fs.SetLength([long]$chunk * $count); $fs.Dispose()

    $e = [Vixen.MediaEngine]::new($file, $true, $chunk, $nonce)
    for ($i = 0; $i -lt $count; $i++) { $r = $e.WriteChunk($i, [long]$i * $chunk, $chunk); if ($r) { $fail.Add("write $i : $r") } }
    $w = $e.BytesWritten; $e.Dispose()
    if ($w -ne [long]$chunk * $count) { $fail.Add("bytes written $w") }

    $e = [Vixen.MediaEngine]::new($file, $false, $chunk, $nonce)
    for ($i = 0; $i -lt $count; $i++) { $r = $e.VerifyChunk($i, [long]$i * $chunk, $chunk); if ($r) { $fail.Add("clean verify $i : $r") } }
    $rd = $e.BytesRead; $e.Dispose()
    if ($rd -ne [long]$chunk * $count) { $fail.Add("bytes read $rd") }
    "clean pass: written=$w read=$rd problems=$($fail.Count)"

    # Damage: one flipped byte in chunk 5, chunk 2 copied over chunk 9, chunk 12 zeroed.
    $fs = [IO.File]::Open($file, 'Open', 'ReadWrite')
    $fs.Position = 5L * $chunk + 123456; $b = $fs.ReadByte(); $fs.Position -= 1; $fs.WriteByte(($b -bxor 0x01))
    $buf = [byte[]]::new($chunk); $fs.Position = 2L * $chunk; [void]$fs.Read($buf, 0, $chunk)
    $fs.Position = 9L * $chunk; $fs.Write($buf, 0, $chunk)
    $fs.Position = 12L * $chunk; $fs.Write([byte[]]::new($chunk), 0, $chunk)
    $fs.Dispose()

    $want = @{ 5 = 'CORRUPT first_diff=123456 diff_bytes=1'; 9 = 'ADDRESS_WRAP holds_chunk=2'; 12 = 'ZEROS (nothing stored)' }
    $e = [Vixen.MediaEngine]::new($file, $false, $chunk, $nonce)
    for ($i = 0; $i -lt $count; $i++) {
        $r = $e.VerifyChunk($i, [long]$i * $chunk, $chunk)
        $exp = $want[$i]
        if ($r -ne $exp) { $fail.Add("damage check chunk $i : got '$r' expected '$exp'") }
        elseif ($r) { "detected chunk $i : $r" }
    }
    $e.Dispose()

    # A wrong nonce must fail everywhere (a stale plan cannot give a false PASS).
    $e = [Vixen.MediaEngine]::new($file, $false, $chunk, [uint64]1)
    if (-not $e.VerifyChunk(0, 0, $chunk)) { $fail.Add('wrong nonce was accepted') }
    $e.Dispose()
} finally {
    if (Test-Path $file) { Remove-Item $file -Force }
}
if ($fail.Count) { $fail | ForEach-Object { "PROBLEM: $_" }; 'SELFTEST=FAIL'; exit 1 }
'SELFTEST=PASS'
