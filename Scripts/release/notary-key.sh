#!/bin/bash
#
# The team's App Store Connect API key, which Apple's notary service asks for. It's in the login
# Keychain, where several apps can share one. Sourced after common.sh.

readonly NOTARY_KEYCHAIN_SERVICE="App Store Connect API Key"

notary_keychain_value() {
    security find-generic-password -s "$NOTARY_KEYCHAIN_SERVICE" -a "$1" -w 2> /dev/null \
        || fail "the login Keychain has no \"$NOTARY_KEYCHAIN_SERVICE\" for $1 (see Scripts/README.md)"
}

# The values go through standard input, since any program can read another's arguments.
store_notary_key() {
    local file="$1" issuer="$2" id account value
    [[ -f $file ]] || fail "$file isn't a file"
    id="$(basename "$file" .p8)"
    id="${id#AuthKey_}"
    [[ $id =~ ^[A-Z0-9]{10}$ ]] || fail "the file has to be called AuthKey_<key ID>.p8, as Apple names it"
    [[ $issuer =~ ^[0-9a-f-]{36}$ ]] || fail "the issuer ID is the UUID above the list of keys in App Store Connect"
    for account in key-id issuer-id private-key; do
        case "$account" in
            key-id) value="$id" ;;
            issuer-id) value="$issuer" ;;
            private-key) value="$(base64 < "$file" | tr -d '\n')" ;;
        esac
        printf 'add-generic-password -U -s "%s" -a %s -w %s\n' "$NOTARY_KEYCHAIN_SERVICE" "$account" "$value" \
            | security -i > /dev/null
    done
    echo "The key is in the login Keychain. You can delete $file now."
}

# Runs notarytool with the key, which it only takes as a file. Call it in a shell of its own, which
# deletes the file as it ends.
with_notary_key() {
    local folder id issuer
    id="$(notary_keychain_value key-id)"
    issuer="$(notary_keychain_value issuer-id)"
    folder="$(mktemp -d)"
    # shellcheck disable=SC2064 # The folder's name is only known here.
    trap "rm -rf '$folder'" EXIT
    (umask 077 && notary_keychain_value private-key | base64 --decode > "$folder/key.p8")
    xcrun notarytool "$@" --key "$folder/key.p8" --key-id "$id" --issuer "$issuer"
}
