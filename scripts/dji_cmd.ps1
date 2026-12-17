param([string]$Cmd, [int]$WaitMs = 2000)
$tc = New-Object Net.Sockets.TcpClient("192.168.88.1", 23)
$ns = $tc.GetStream()
$ns.ReadTimeout = 500
Start-Sleep -Milliseconds 300
$buf = New-Object byte[] 4096
while ($ns.DataAvailable) { $null = $ns.Read($buf, 0, $buf.Length) }
$bytes = [Text.Encoding]::ASCII.GetBytes("$Cmd`n")
$ns.Write($bytes, 0, $bytes.Length)
$ns.Flush()
$sw = [Diagnostics.Stopwatch]::StartNew()
$out = ""
while ($sw.ElapsedMilliseconds -lt $WaitMs) {
    if ($ns.DataAvailable) {
        $n = $ns.Read($buf, 0, $buf.Length)
        $out += [Text.Encoding]::ASCII.GetString($buf, 0, $n)
    }
    Start-Sleep -Milliseconds 50
}
Write-Host $out
$tc.Close()
