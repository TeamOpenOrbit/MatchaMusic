#!/bin/bash
# Makes the certificate every release is signed with, once, in the login keychain.
# macOS ties the permissions a user gave to this certificate. Lose its key and every
# user is asked again, so export it from Keychain Access and keep the copy safe.
set -euo pipefail

name="MatchaMusic Release"
keychain=$(security login-keychain | tr -d ' "')
if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
	echo "\"$name\" is already in the login keychain" >&2
	exit 1
fi

umask 077
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cat > "$dir/config" <<-END
	[req]
	distinguished_name = name
	x509_extensions = usage
	prompt = no
	[name]
	CN = $name
	[usage]
	keyUsage = critical, digitalSignature
	extendedKeyUsage = critical, codeSigning
	basicConstraints = critical, CA:false
END
password=$(uuidgen)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$dir/config" -keyout "$dir/key" -out "$dir/cert"
/usr/bin/openssl pkcs12 -export -inkey "$dir/key" -in "$dir/cert" -out "$dir/both.p12" -passout "pass:$password"
security import "$dir/both.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign
