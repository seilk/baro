#!/bin/sh
# Signs the app with a certificate made on this Mac. Without one, macOS takes every update for a different app and asks
# for its permissions again. Usage: Tools/sign.sh <Baro.app>
set -eu
folder="$HOME/Library/Application Support/Baro/signing"
keychain="$folder/signing.keychain-db"
name="Baro on this Mac"

if [ ! -f "$keychain" ]; then
	new=$(mktemp -d)
	trap 'rm -r "$new"' EXIT
	cat > "$new/request" <<-END
		[req]
		distinguished_name = name
		x509_extensions = use
		prompt = no
		[name]
		CN = $name
		[use]
		basicConstraints = critical, CA:false
		keyUsage = critical, digitalSignature
		extendedKeyUsage = critical, codeSigning
	END
	/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$new/request" -keyout "$new/key" -out "$new/certificate" 2>/dev/null
	/usr/bin/openssl pkcs12 -export -inkey "$new/key" -in "$new/certificate" -name "$name" -out "$new/both.p12" -passout pass:baro
	security create-keychain -p baro "$new/new.keychain-db"
	security set-keychain-settings "$new/new.keychain-db"
	security import "$new/both.p12" -f pkcs12 -k "$new/new.keychain-db" -P baro -T /usr/bin/codesign >/dev/null
	security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k baro "$new/new.keychain-db" >/dev/null
	mkdir -p "$folder"
	chmod 700 "$folder"
	mv "$new/new.keychain-db" "$keychain"  # last, so that half of one never counts
	rm -r "$new"
fi

# codesign only finds certificates in keychains on the search list, so this one joins it for a moment
list=$(security list-keychains -d user | tr '\n' ' ')
trap 'eval "security list-keychains -d user -s $list"' EXIT
eval "security list-keychains -d user -s \"\$keychain\" $list"
security unlock-keychain -p baro "$keychain"
identity=$(security find-identity "$keychain" | awk '/\) / { print $2; exit }')
codesign --force --sign "$identity" "$1/Contents/Frameworks/llama.framework"
codesign --force --sign "$identity" "$1"
