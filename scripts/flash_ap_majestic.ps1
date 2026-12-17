& d:\openipc_ak3918\wcmd.ps1 -Cmd "rm -f /tmp/majestic /tmp/maj_libs.tgz /tmp/t320.raw; nc -l -p 8098 > /tmp/rootfs.sqsh &" -WaitMs 500
Start-Sleep -Seconds 2
$bytes = [IO.File]::ReadAllBytes("d:\openipc_ak3918\rootfs_ap_majestic.sqsh")
Write-Host "Sending $($bytes.Length) bytes to 192.168.42.1:8098..."
$tc = New-Object Net.Sockets.TcpClient("192.168.42.1", 8098)
$ns = $tc.GetStream()
$ns.Write($bytes, 0, $bytes.Length)
$ns.Flush()
$tc.Client.Shutdown([Net.Sockets.SocketShutdown]::Send)
Start-Sleep -Seconds 2
$tc.Close()
Write-Host "Upload done! Flashing /dev/mtd3 (takes ~55s)..."
& d:\openipc_ak3918\wcmd.ps1 -Cmd "flashcp /tmp/rootfs.sqsh /dev/mtd3 && echo FLASH_MAJ_OK && reboot -f" -WaitMs 70000
