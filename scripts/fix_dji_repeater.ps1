$cmd = @'
cat << 'EOF' > /sbin/repeater.sh
#!/bin/sh
TARGET_CH=6
sleep 3
iw phy phy0 interface add wlan1 type managed 2>/dev/null
ifconfig wlan1 up
TARGET_SSID=$(sed -n 's/.*ssid="\([^"]*\)".*/\1/p' /etc/wpa_repeater.conf | head -n 1)
sed -i "s/^channel=.*/channel=$TARGET_CH/" /var/run/hostapd-phy0.conf
if [ -n "$TARGET_SSID" ]; then
    sed -i "s/^ssid=.*/ssid=${TARGET_SSID}_EXT/" /var/run/hostapd-phy0.conf
fi
killall hostapd wpa_supplicant relayd udhcpd 2>/dev/null
sleep 1
/usr/sbin/hostapd -P /var/run/wifi-phy0.pid -B /var/run/hostapd-phy0.conf
sleep 2
/usr/sbin/wpa_supplicant -B -i wlan1 -c /etc/wpa_repeater.conf
sleep 6
/sbin/udhcpc -i wlan1 -t 8 -T 2 -n -q
IP=$(ifconfig wlan1 | grep 'inet addr:' | sed 's/.*inet addr:\([0-9.]*\).*/\1/')
echo 1 > /proc/sys/net/ipv4/ip_forward
if [ -n "$IP" ]; then
    /usr/sbin/relayd -I br-lan -I wlan1 -B -D -L "$IP" &
else
    /usr/sbin/udhcpd -S /etc/udhcpd.conf &
fi
EOF
chmod +x /sbin/repeater.sh
/sbin/repeater.sh &
'@
& d:\openipc_ak3918\dji_cmd.ps1 -Cmd $cmd -WaitMs 2000
