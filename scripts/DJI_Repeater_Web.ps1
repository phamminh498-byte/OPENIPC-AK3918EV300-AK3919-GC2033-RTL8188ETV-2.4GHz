param(
    [string]$BoardIP = "192.168.88.1",
    [int]$Port = 8888
)

$ErrorActionPreference = "Stop"

function Find-BoardIP {
    $candidates = @($script:BoardIP, "192.168.88.1")
    $arpLines = arp -a 2>$null
    foreach ($line in $arpLines) {
        if ($line -match "(\d+\.\d+\.\d+\.\d+)\s+60-60-1f") {
            $candidates += $Matches[1]
        }
    }
    $candidates = $candidates | Select-Object -Unique
    foreach ($ip in $candidates) {
        $tc = New-Object System.Net.Sockets.TcpClient
        try {
            $ar = $tc.BeginConnect($ip, 23, $null, $null)
            if ($ar.AsyncWaitHandle.WaitOne(800, $false)) {
                $tc.EndConnect($ar)
                $script:BoardIP = $ip
                return $ip
            }
        } catch {
        } finally {
            $tc.Close()
        }
    }
    throw "Khong tim thay board DJI (Port 23). Hay kiem tra Wi-Fi PHANTOM3!"
}

function Invoke-BoardTelnet {
    param(
        [string]$Command,
        [int]$WaitMs = 1500
    )
    $targetIp = Find-BoardIP
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($targetIp, 23, $null, $null)
        if (-not $iar.AsyncWaitHandle.WaitOne(3000, $false)) {
            throw "Khong ket noi duoc toi board ($targetIp`:23)."
        }
        $client.EndConnect($iar)
        $stream = $client.GetStream()
        Start-Sleep -Milliseconds 350
        $buf = New-Object byte[] 16384
        while ($stream.DataAvailable) { $null = $stream.Read($buf, 0, $buf.Length) }

        $unixCmd = ($Command -replace "`r`n", "`n") + "`n"
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($unixCmd)
        $stream.Write($bytes, 0, $bytes.Length)

        Start-Sleep -Milliseconds $WaitMs
        $out = ""
        $retries = 0
        while ($stream.DataAvailable -or $retries -lt 3) {
            if ($stream.DataAvailable) {
                $n = $stream.Read($buf, 0, $buf.Length)
                if ($n -gt 0) {
                    $out += [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
                }
                $retries = 0
            } else {
                Start-Sleep -Milliseconds 150
                $retries++
            }
        }
        return $out
    } finally {
        $client.Close()
    }
}

function Convert-FreqToChannel {
    param([int]$Freq)
    if ($Freq -eq 2484) { return 14 }
    if ($Freq -ge 2412 -and $Freq -le 2472) { return [int](($Freq - 2407) / 5) }
    return 11
}

$htmlPage = @'
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>DJI AR9342 Repeater Control</title>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; font-family: 'Segoe UI', system-ui, sans-serif; }
  body {
    min-height: 100vh;
    background: linear-gradient(135deg, #0f0c29 0%, #302b63 50%, #24243e 100%);
    color: #fff;
    padding: 24px 16px;
    display: flex;
    justify-content: center;
    align-items: flex-start;
  }
  .container { width: 100%; max-width: 760px; }
  .header {
    text-align: center;
    margin-bottom: 24px;
    padding: 24px;
    border-radius: 20px;
    background: linear-gradient(135deg, rgba(255,0,128,0.22), rgba(0,212,255,0.22));
    border: 1px solid rgba(255,255,255,0.18);
    box-shadow: 0 12px 35px rgba(0,0,0,0.35);
    backdrop-filter: blur(12px);
  }
  .header h1 {
    font-size: 28px;
    font-weight: 800;
    background: linear-gradient(90deg, #ff6ec4, #7873f5, #00f2fe);
    -webkit-background-clip: text;
    -webkit-text-fill-color: transparent;
    margin-bottom: 6px;
  }
  .header p { color: #d0d4ff; font-size: 14px; }
  .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; margin-bottom: 18px; }
  @media (max-width: 640px) { .grid { grid-template-columns: 1fr; } }
  .card {
    background: rgba(255,255,255,0.08);
    border: 1px solid rgba(255,255,255,0.15);
    border-radius: 18px;
    padding: 20px;
    backdrop-filter: blur(12px);
    box-shadow: 0 8px 24px rgba(0,0,0,0.25);
    margin-bottom: 18px;
  }
  .card h2 {
    font-size: 16px;
    margin-bottom: 14px;
    display: flex;
    align-items: center;
    gap: 8px;
    color: #7ef9ff;
  }
  .stat-row { display: flex; justify-content: space-between; padding: 8px 0; border-bottom: 1px solid rgba(255,255,255,0.08); font-size: 14px; }
  .stat-row:last-child { border-bottom: none; }
  .badge {
    display: inline-block;
    padding: 3px 10px;
    border-radius: 999px;
    font-size: 12px;
    font-weight: 700;
  }
  .badge-ok { background: linear-gradient(90deg, #00b09b, #96c93d); color: #082012; }
  .badge-err { background: linear-gradient(90deg, #ff416c, #ff4b2b); color: #fff; }
  .badge-warn { background: linear-gradient(90deg, #f7971e, #ffd200); color: #2b1a00; }
  label { display: block; font-size: 13px; color: #c7d2fe; margin-bottom: 6px; margin-top: 12px; font-weight: 600; }
  input, select {
    width: 100%;
    padding: 11px 14px;
    border-radius: 12px;
    border: 1px solid rgba(255,255,255,0.2);
    background: rgba(15, 12, 41, 0.65);
    color: #fff;
    font-size: 14px;
    outline: none;
    transition: 0.2s;
  }
  input:focus, select:focus { border-color: #00f2fe; box-shadow: 0 0 0 3px rgba(0,242,254,0.22); }
  .btn-row { display: flex; gap: 10px; margin-top: 16px; flex-wrap: wrap; }
  button {
    flex: 1;
    min-width: 140px;
    padding: 12px 16px;
    border: none;
    border-radius: 12px;
    font-size: 14px;
    font-weight: 700;
    cursor: pointer;
    transition: transform 0.15s, box-shadow 0.15s;
    color: #fff;
  }
  button:hover { transform: translateY(-2px); box-shadow: 0 8px 20px rgba(0,0,0,0.3); }
  button:active { transform: translateY(0); }
  .btn-primary { background: linear-gradient(90deg, #ff0080, #7928ca, #0070f3); }
  .btn-scan { background: linear-gradient(90deg, #00c6ff, #0072ff); }
  .btn-refresh { background: linear-gradient(90deg, #11998e, #38ef7d); color: #052618; }
  .wifi-list { display: grid; gap: 8px; max-height: 240px; overflow-y: auto; margin-top: 10px; }
  .wifi-item {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 10px 14px;
    border-radius: 12px;
    background: rgba(255,255,255,0.07);
    border: 1px solid rgba(255,255,255,0.1);
    cursor: pointer;
    transition: 0.15s;
  }
  .wifi-item:hover { background: rgba(0,242,254,0.18); border-color: #00f2fe; }
  .wifi-name { font-weight: 700; font-size: 14px; }
  .wifi-meta { font-size: 12px; color: #a5b4fc; }
  .toast {
    margin-top: 12px;
    padding: 12px 14px;
    border-radius: 12px;
    font-size: 13px;
    display: none;
    background: rgba(0, 242, 254, 0.15);
    border: 1px solid #00f2fe;
  }
</style>
</head>
<body>
<div class="container">
  <div class="header">
    <h1>DJI AR9342 Repeater Hub</h1>
    <p>Cài đặt nhanh bộ kích sóng Wi-Fi 2.4GHz cho Camera &amp; Mạng (192.168.88.1)</p>
  </div>

  <div class="grid">
    <div class="card" style="margin-bottom:0">
      <h2>Trạng thái Board</h2>
      <div class="stat-row"><span>Kết nối Board</span><span id="st-board" class="badge badge-warn">Đang kiểm tra...</span></div>
      <div class="stat-row"><span>Wi-Fi đang bắt</span><span id="st-ssid">-</span></div>
      <div class="stat-row"><span>Cường độ sóng</span><span id="st-signal">-</span></div>
      <div class="stat-row"><span>IP nhận được</span><span id="st-ip">-</span></div>
      <div class="stat-row"><span>Chế độ Repeater</span><span id="st-relayd">-</span></div>
      <div class="btn-row">
        <button class="btn-refresh" onclick="loadStatus()">Làm mới trạng thái</button>
      </div>
    </div>

    <div class="card" style="margin-bottom:0">
      <h2>Quét Wi-Fi 2.4GHz xung quanh</h2>
      <p style="font-size:12px;color:#cbd5e1">Bấm quét rồi click vào tên Wi-Fi Camera để tự điền Tên + Kênh:</p>
      <div class="btn-row" style="margin-top:10px">
        <button class="btn-scan" onclick="scanWifi()">Quét Wi-Fi ngay</button>
      </div>
      <div id="wifi-list" class="wifi-list"></div>
    </div>
  </div>

  <div class="card">
    <h2>Cấu hình Wi-Fi cần thu phát lại</h2>
    <label for="ssid">Tên Wi-Fi (SSID) của Camera hoặc Modem</label>
    <input id="ssid" type="text" placeholder="Ví dụ: VNPT - VAN THE hoặc Camera_WiFi">

    <label for="psk">Mật khẩu Wi-Fi (để trống nếu Wi-Fi Camera không có mật khẩu)</label>
    <input id="psk" type="text" placeholder="Nhập mật khẩu Wi-Fi...">

    <label for="channel">Kênh (Channel 2.4GHz — tự điền khi bấm chọn từ danh sách quét)</label>
    <select id="channel">
      <option value="1">Kênh 1 (2412 MHz)</option>
      <option value="2">Kênh 2 (2417 MHz)</option>
      <option value="3">Kênh 3 (2422 MHz)</option>
      <option value="4">Kênh 4 (2427 MHz)</option>
      <option value="5">Kênh 5 (2432 MHz)</option>
      <option value="6">Kênh 6 (2437 MHz)</option>
      <option value="7">Kênh 7 (2442 MHz)</option>
      <option value="8">Kênh 8 (2447 MHz)</option>
      <option value="9">Kênh 9 (2452 MHz)</option>
      <option value="10">Kênh 10 (2457 MHz)</option>
      <option value="11" selected>Kênh 11 (2462 MHz)</option>
      <option value="12">Kênh 12 (2467 MHz)</option>
      <option value="13">Kênh 13 (2472 MHz)</option>
    </select>

    <div class="btn-row">
      <button class="btn-primary" onclick="applyConfig()">Lưu vào Flash &amp; Chạy Repeater ngay</button>
    </div>
    <div id="toast" class="toast"></div>
  </div>
</div>

<script>
function showToast(msg, isErr) {
  const t = document.getElementById('toast');
  t.style.display = 'block';
  t.style.borderColor = isErr ? '#ff4b2b' : '#00f2fe';
  t.style.background = isErr ? 'rgba(255,75,43,0.18)' : 'rgba(0,242,254,0.15)';
  t.textContent = msg;
}

async function loadStatus() {
  document.getElementById('st-board').className = 'badge badge-warn';
  document.getElementById('st-board').textContent = 'Đang kiểm tra...';
  try {
    const res = await fetch('/api/status');
    const data = await res.json();
    if (!data.ok) throw new Error(data.error);
    document.getElementById('st-board').className = 'badge badge-ok';
    document.getElementById('st-board').textContent = 'Online';
    document.getElementById('st-ssid').textContent = data.ssid || 'Chưa kết nối';
    document.getElementById('st-signal').textContent = data.signal || '-';
    document.getElementById('st-ip').textContent = data.ip || '-';
    document.getElementById('st-relayd').innerHTML = data.relayd
      ? '<span class="badge badge-ok">Đang chạy</span>'
      : '<span class="badge badge-warn">Chưa bật</span>';
  } catch (e) {
    document.getElementById('st-board').className = 'badge badge-err';
    document.getElementById('st-board').textContent = 'Offline';
    showToast(e.message, true);
  }
}

async function scanWifi() {
  const list = document.getElementById('wifi-list');
  list.innerHTML = '<div style="font-size:13px;color:#7ef9ff">Đang quét sóng 2.4GHz (~3 giây)...</div>';
  try {
    const res = await fetch('/api/scan');
    const data = await res.json();
    if (!data.ok) throw new Error(data.error);
    if (!data.networks || data.networks.length === 0) {
      list.innerHTML = '<div style="font-size:13px;color:#fca5a5">Không thấy mạng nào, thử bấm Quét lại!</div>';
      return;
    }
    list.innerHTML = '';
    data.networks.forEach(n => {
      const div = document.createElement('div');
      div.className = 'wifi-item';
      div.innerHTML = `<div><div class="wifi-name">${n.ssid}</div><div class="wifi-meta">Kênh ${n.channel}</div></div><span class="badge badge-ok">${n.signal} dBm</span>`;
      div.onclick = () => {
        document.getElementById('ssid').value = n.ssid;
        document.getElementById('channel').value = n.channel;
        showToast(`Đã chọn "${n.ssid}" (Kênh ${n.channel}). Nhập mật khẩu rồi bấm Lưu!`);
      };
      list.appendChild(div);
    });
  } catch (e) {
    list.innerHTML = `<div style="font-size:13px;color:#fca5a5">${e.message}</div>`;
  }
}

async function applyConfig() {
  const ssid = document.getElementById('ssid').value.trim();
  const psk = document.getElementById('psk').value;
  const channel = document.getElementById('channel').value;
  if (!ssid) { showToast('Bạn chưa nhập Tên Wi-Fi (SSID)!', true); return; }
  showToast('Đang lưu cấu hình vào Flash và khởi động lại Repeater (~15 giây)...');
  try {
    const res = await fetch('/api/apply', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ssid, psk, channel })
    });
    const data = await res.json();
    if (!data.ok) throw new Error(data.error);
    showToast('Đã lưu thành công! Đợi ~15 giây rồi bấm "Làm mới trạng thái" để xem kết quả.');
    setTimeout(loadStatus, 15000);
  } catch (e) {
    showToast('Lỗi: ' + e.message, true);
  }
}

loadStatus();
</script>
</body>
</html>
'@

$listener = New-Object System.Net.HttpListener
$prefix = "http://localhost:$Port/"
$listener.Prefixes.Add($prefix)
$listener.Start()

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "  DJI AR9342 Repeater Web UI dang chay tai:" -ForegroundColor Green
Write-Host "  $prefix" -ForegroundColor Yellow
Write-Host "  (Giu cua so nay mo trong luc cai dat)" -ForegroundColor Gray
Write-Host "==================================================" -ForegroundColor Cyan

Start-Process $prefix

try {
    while ($listener.IsListening) {
        $ctx = $listener.GetContext()
        $req = $ctx.Request
        $res = $ctx.Response
        $path = $req.Url.AbsolutePath

        try {
            if ($path -eq "/") {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($htmlPage)
                $res.ContentType = "text/html; charset=utf-8"
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
            }
            elseif ($path -eq "/api/status") {
                $out = Invoke-BoardTelnet -Command "iw dev wlan1 link; ifconfig wlan1; ps | grep '[r]elayd'" -WaitMs 1200
                $ssid = ""
                $signal = ""
                $ip = ""
                if ($out -match "SSID:\s*(.+)") { $ssid = $Matches[1].Trim() }
                if ($out -match "signal:\s*(-\d+\s*dBm)") { $signal = $Matches[1].Trim() }
                if ($out -match "inet addr:(\d+\.\d+\.\d+\.\d+)") { $ip = $Matches[1].Trim() }
                $relayd = $out -match "/usr/sbin/relayd"
                $json = @{ ok = $true; ssid = $ssid; signal = $signal; ip = $ip; relayd = $relayd } | ConvertTo-Json -Compress
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
                $res.ContentType = "application/json; charset=utf-8"
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
            }
            elseif ($path -eq "/api/scan") {
                $out = Invoke-BoardTelnet -Command "iw dev wlan1 scan trigger 2>/dev/null; sleep 3; iw dev wlan1 scan dump 2>/dev/null | grep -E 'freq:|signal:|SSID:'" -WaitMs 4500
                $nets = @()
                $curFreq = 2462
                $curSig = -90
                foreach ($line in ($out -split "`n")) {
                    $l = $line.Trim()
                    if ($l -match "^freq:\s*(\d+)") { $curFreq = [int]$Matches[1] }
                    elseif ($l -match "^signal:\s*(-\d+)") { $curSig = [int]$Matches[1] }
                    elseif ($l -match "^SSID:\s*(.+)") {
                        $name = $Matches[1].Trim()
                        if ($name -and $name -notmatch "^\\x00") {
                            $ch = Convert-FreqToChannel -Freq $curFreq
                            $nets += [PSCustomObject]@{ ssid = $name; channel = $ch; signal = $curSig }
                        }
                    }
                }
                $nets = $nets | Sort-Object -Property signal -Descending | Group-Object ssid | ForEach-Object { $_.Group[0] }
                $json = @{ ok = $true; networks = @($nets) } | ConvertTo-Json -Depth 4 -Compress
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
                $res.ContentType = "application/json; charset=utf-8"
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
            }
            elseif ($path -eq "/api/apply" -and $req.HttpMethod -eq "POST") {
                $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
                $body = $reader.ReadToEnd() | ConvertFrom-Json
                $ssid = ($body.ssid -replace '"', '\"')
                $psk = ($body.psk -replace '"', '\"')
                $ch = [int]$body.channel
                if ($ch -lt 1 -or $ch -gt 13) { $ch = 11 }

                if ([string]::IsNullOrEmpty($psk)) {
                    $wpaBlock = "network={`n    ssid=`"$ssid`"`n    key_mgmt=NONE`n}"
                } else {
                    $wpaBlock = "network={`n    ssid=`"$ssid`"`n    psk=`"$psk`"`n}"
                }

                $cmd = @"
cat << 'EOF' > /etc/wpa_repeater.conf
$wpaBlock
EOF
sed -i 's/channel=[0-9]*/channel=$ch/g' /sbin/repeater.sh
/sbin/repeater.sh &
"@
                $null = Invoke-BoardTelnet -Command $cmd -WaitMs 1200
                $json = @{ ok = $true } | ConvertTo-Json -Compress
                $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
                $res.ContentType = "application/json; charset=utf-8"
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
            }
            else {
                $res.StatusCode = 404
            }
        } catch {
            $errJson = @{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json -Compress
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($errJson)
            $res.ContentType = "application/json; charset=utf-8"
            $res.OutputStream.Write($bytes, 0, $bytes.Length)
        } finally {
            $res.Close()
        }
    }
} finally {
    $listener.Stop()
}
