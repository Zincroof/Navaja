#!/bin/bash
# Makes the free certificate that public builds are signed with, once, in your login
# keychain. With the same certificate every time, macOS keeps Navaja's permissions
# after an update. It is not an Apple certificate: the first launch still needs
# Open Anyway. It carries only the name "Navaja Release", no email address.
#
#   ./scripts/make-signing-cert.sh
#
# Back it up from Keychain Access (File > Export Items). Without it, everyone has to
# grant the permissions again. Anyone who has it can sign an app that passes as
# Navaja, so never share or commit it.
set -euo pipefail
NAME="Navaja Release"
KEYCHAIN="${KEYCHAIN:-$(security login-keychain | sed 's/^ *"//; s/" *$//')}"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "\"$NAME\" is already in $KEYCHAIN. Nothing was changed."
    exit 0
fi
umask 077
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/cert.cnf" <<CNF
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$WORK/cert.cnf" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
# Only protects the file for the moment it takes to import it.
/usr/bin/openssl rand -hex 24 > "$WORK/pass"
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
    -out "$WORK/cert.p12" -passout "file:$WORK/pass"
security import "$WORK/cert.p12" -k "$KEYCHAIN" -P "$(cat "$WORK/pass")" -T /usr/bin/codesign >/dev/null
echo "Made \"$NAME\" in $KEYCHAIN. Back it up now."
