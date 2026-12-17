& d:\openipc_ak3918\wcmd.ps1 -Cmd "nc -l -p 8097 > /tmp/uImage &" -WaitMs 500
Start-Sleep -Seconds 2
$bytes = [IO.File]::ReadAllBytes("d:\openipc_ak3918\uImage_gc2033")
Write-Host "Sending $($bytes.Length) bytes to 192.168.1.13:8097..."
$tc = New-Object Net.Sockets.TcpClient("192.168.1.13", 8097)
$ns = $tc.GetStream()
$ns.Write($bytes, 0, $bytes.Length)
$ns.Flush()
$tc.Client.Shutdown([Net.Sockets.SocketShutdown]::Send)
Start-Sleep -Seconds 1
$tc.Close()
Write-Host "Upload done! Flashing /dev/mtd1 (takes ~15s) and rebooting..."
& d:\openipc_ak3918\wcmd.ps1 -Cmd "flashcp /tmp/uImage /dev/mtd1 && echo FLASH_MTD1_OK && reboot -f" -WaitMs 35000
