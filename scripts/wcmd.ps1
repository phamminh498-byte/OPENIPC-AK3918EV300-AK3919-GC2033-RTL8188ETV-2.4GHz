param([string]$Cmd, [int]$WaitMs = 1500)
$tc = New-Object Net.Sockets.TcpClient("192.168.42.1", 2323)
$ns = $tc.GetStream()
$ns.ReadTimeout = $WaitMs
$bytes = [Text.Encoding]::ASCII.GetBytes("$Cmd`nexit`n")
$ns.Write($bytes, 0, $bytes.Length)
$ns.Flush()
$sr = New-Object IO.StreamReader($ns)
try {
    $out = $sr.ReadToEnd()
    Write-Host $out
} catch {
    Write-Host "READ_TIMEOUT"
}
$tc.Close()
