#!/bin/sh
# setup-server.sh - first-time setup ON THE PHONE (run as root, e.g. over the USB cable:
#   ssh user@172.16.42.1   then   sudo sh setup-server.sh ...)
#
# Options (all optional, any order):
#   --user NAME            create an admin login (wheel/sudo); asks for its password
#   --password PASS        password for --user (otherwise asked interactively)
#   --copy-keys            copy ~user/.ssh/authorized_keys to the new user
#   --wifi SSID PASS       save a WiFi network (repeatable)
#   --timezone TZ          e.g. Asia/Ho_Chi_Minh (default), Europe/Berlin
#   --allow-users "a b"    only these accounts may log in over SSH
#
# Example:
#   sudo sh setup-server.sh --user alice --copy-keys --wifi "Home" "secret" \
#        --timezone Asia/Ho_Chi_Minh --allow-users "alice user"
set -u
[ "$(id -u)" = 0 ] || { echo "Run as root (sudo sh $0 ...)"; exit 1; }

NEWUSER= PASS= COPYKEYS=no TZNAME=Asia/Ho_Chi_Minh ALLOW=
WIFI_LIST=$(mktemp)
trap 'rm -f "$WIFI_LIST"' EXIT

need() { n=$1; o=$2; shift 2; [ $# -ge "$n" ] || { echo "option $o needs $((n - 1)) value(s)"; exit 1; }; }
while [ $# -gt 0 ]; do
	case "$1" in
		--user|--password|--timezone|--allow-users) need 2 "$1" "$@" ;;
		--wifi) need 3 "$1" "$@" ;;
	esac
	case "$1" in
		--user) NEWUSER=$2; shift 2 ;;
		--password) PASS=$2; shift 2 ;;
		--copy-keys) COPYKEYS=yes; shift ;;
		--wifi) printf '%s\n%s\n' "$2" "$3" >> "$WIFI_LIST"; shift 3 ;;
		--timezone) TZNAME=$2; shift 2 ;;
		--allow-users) ALLOW=$2; shift 2 ;;
		-h|--help) sed -n '2,20p' "$0"; exit 0 ;;
		*) echo "unknown option: $1"; exit 1 ;;
	esac
done

step() { echo; echo "=== $*"; }
die() { echo "ERROR: $*"; exit 1; }

# ---------------------------------------------------------------- timezone
step "Timezone: $TZNAME"
[ -f "/usr/share/zoneinfo/$TZNAME" ] || die "unknown timezone $TZNAME"
ln -sf "/usr/share/zoneinfo/$TZNAME" /etc/localtime
echo "$TZNAME" > /etc/timezone
date

# ---------------------------------------------------------------- user
if [ -n "$NEWUSER" ]; then
	step "Admin user: $NEWUSER"
	id "$NEWUSER" >/dev/null 2>&1 || adduser -D -s /bin/ash "$NEWUSER" || die "adduser failed"
	for g in wheel netdev plugdev; do addgroup "$NEWUSER" "$g" 2>/dev/null; done
	if [ -z "$PASS" ]; then
		passwd "$NEWUSER" || die "passwd failed"
	else
		echo "$NEWUSER:$PASS" | chpasswd || die "chpasswd failed"
	fi
	if [ "$COPYKEYS" = yes ] && [ -f /home/user/.ssh/authorized_keys ]; then
		H=$(getent passwd "$NEWUSER" | cut -d: -f6)
		mkdir -p "$H/.ssh"
		cp /home/user/.ssh/authorized_keys "$H/.ssh/authorized_keys"
		chown -R "$NEWUSER:$NEWUSER" "$H/.ssh"; chmod 700 "$H/.ssh"; chmod 600 "$H/.ssh/authorized_keys"
		echo "copied SSH keys"
	fi
	sed -i "s/^LOGIN_USER=.*/LOGIN_USER=$NEWUSER/" /etc/conf.d/a11-screen 2>/dev/null
	sed -i "s/^MOUNT_USER=.*/MOUNT_USER=$NEWUSER/" /etc/conf.d/a11-automount 2>/dev/null
	rc-service a11-screen restart >/dev/null 2>&1
fi

# ---------------------------------------------------------------- SSH allow list
if [ -n "$ALLOW" ]; then
	step "SSH allowed users: $ALLOW"
	for must in $NEWUSER ${SUDO_USER:-}; do
		case " $ALLOW " in *" $must "*) ;; *) die "--allow-users must include '$must' (or you lock yourself out)" ;; esac
	done
	echo "AllowUsers $ALLOW" > /etc/ssh/sshd_config.d/63-a11-allowusers.conf
	if sshd -t 2>/dev/null || /usr/sbin/sshd.pam -t; then
		rc-service sshd restart
	else
		rm -f /etc/ssh/sshd_config.d/63-a11-allowusers.conf
		die "sshd config test failed, AllowUsers not applied"
	fi
fi

# ---------------------------------------------------------------- WiFi
if [ -s "$WIFI_LIST" ]; then
	step "WiFi networks"
	while IFS= read -r ssid && IFS= read -r psk; do
		if nmcli -t -f NAME connection show | grep -qxF "$ssid"; then
			nmcli connection modify "$ssid" wifi-sec.psk "$psk" && echo "updated: $ssid"
		else
			nmcli connection add type wifi con-name "$ssid" ssid "$ssid" \
				wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$psk" connection.autoconnect yes \
				>/dev/null && echo "added: $ssid"
		fi
	done < "$WIFI_LIST"
	nmcli connection up "$(head -1 "$WIFI_LIST")" >/dev/null 2>&1 || true
	sleep 5; ip -br addr show wlan0 2>/dev/null
fi

step "Done"
echo "SSH over LAN:   ssh ${NEWUSER:-user}@<IP shown on the screen>"
echo "SSH over USB:   ssh ${NEWUSER:-user}@172.16.42.1"
