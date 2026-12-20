#!/bin/sh
# Install the signed public feed and its package on Cudy TR3000.
set -eu

root=${CUDY_SETUP_ROOT:-}
base=https://yakovmakovets.github.io/cudy-proxy-packages/25.12.6/aarch64_cortex-a53
key_sha256=66f9795fedc7301a7f9e9e37b799260399e19bb822ccfbf786ff31f525dcf678
release="$root/etc/openwrt_release"
[ -f "$release" ] || { echo 'OpenWrt release information is missing.' >&2; exit 1; }
(
	# shellcheck disable=SC1090
	. "$release"
	[ "${DISTRIB_RELEASE:-}" = 25.12.6 ] && [ "${DISTRIB_TARGET:-}" = mediatek/filogic ] && [ "${DISTRIB_ARCH:-}" = aarch64_cortex-a53 ]
) || { echo 'This package requires OpenWrt 25.12.6 mediatek/filogic (aarch64_cortex-a53).' >&2; exit 1; }
[ "$(uname -r)" = 6.12.112 ] || { echo 'The running kernel is not compatible with this package.' >&2; exit 1; }

mkdir -p "$root/tmp" "$root/etc/apk/keys" "$root/etc/apk/repositories.d"
work=$(mktemp -d "$root/tmp/cudy-feed-install.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
wget -q -O "$work/cudy-proxy.pem" "$base/cudy-proxy.pem" || { echo 'Could not download the repository signing key.' >&2; exit 1; }
actual=$(sha256sum "$work/cudy-proxy.pem" | awk '{print $1}')
[ "$actual" = "$key_sha256" ] || { echo 'Repository signing key fingerprint does not match.' >&2; exit 1; }
key="$root/etc/apk/keys/cudy-proxy.pem"
repo="$root/etc/apk/repositories.d/cudy-proxy.list"
url="$base/packages.adb"
if [ -e "$key" ] && ! cmp -s "$work/cudy-proxy.pem" "$key"; then
	echo 'A different cudy-proxy signing key already exists; it was not changed.' >&2
	exit 1
fi
if [ -e "$repo" ] && [ "$(cat "$repo")" != "$url" ]; then
	echo 'A different cudy-proxy repository is already configured; it was not changed.' >&2
	exit 1
fi
if [ ! -e "$key" ]; then
	cp "$work/cudy-proxy.pem" "$key"
	chmod 0644 "$key"
fi
if [ ! -e "$repo" ]; then
	printf '%s\n' "$url" > "$repo"
fi
apk update
apk add 'cudy-proxy>=0.1.0-r132'
"$root/etc/init.d/rpcd" restart
registered=0
attempt=0
while [ "$attempt" -lt 15 ]; do
	if ubus list cudy-proxy >/dev/null 2>&1; then
		registered=1
		break
	fi
	attempt=$((attempt + 1))
	sleep 1
done
[ "$registered" = 1 ] || { echo 'The package was installed, but its LuCI API did not start. Check rpcd or reboot the router.' >&2; exit 1; }
echo 'Transparent Proxy installed. Open Services → Transparent Proxy in LuCI.'
