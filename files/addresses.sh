# Sourced by the x13s-omarchy helpers.
#
# Two files hold the addresses, and the second one wins:
#   /var/lib/x13s-omarchy/addresses.conf   written by the helpers the first time they run,
#                                          never touched by the package, so updates keep it
#   /etc/x13s-omarchy/addresses.conf       yours: WIFI_MAC=... and/or BT_ADDR=..., overrides the first

x13s_conf=${X13S_ADDRESSES:-/etc/x13s-omarchy/addresses.conf}
x13s_state=${X13S_STATE:-/var/lib/x13s-omarchy/addresses.conf}

# Sets WIFI_MAC and BT_ADDR (empty when neither file has one).
x13s_load() {
  WIFI_MAC=
  BT_ADDR=
  [[ -r $x13s_state ]] && source "$x13s_state"
  [[ -r $x13s_conf ]] && source "$x13s_conf"
  return 0
}

# x13s_keep KEY VALUE: store a first-run value, unless the state file already has one for KEY.
# The check and the write happen under one lock, so two helpers racing at boot agree.
x13s_keep() {
  local key=$1 value=$2 tmp
  install -d -m 755 "$(dirname "$x13s_state")" || return 1
  (
    flock 9
    if [[ -r $x13s_state ]] && grep -q "^$key=" "$x13s_state"; then
      exit 0
    fi
    tmp=$(mktemp "$x13s_state.XXXXXX") || exit 1
    [[ -f $x13s_state ]] && cat "$x13s_state" > "$tmp"
    echo "$key=$value" >> "$tmp"
    chmod 644 "$tmp"
    mv -f "$tmp" "$x13s_state"
  ) 9> "$x13s_state.lock"
}

# A random address with the locally-administered bit set and the multicast bit clear.
x13s_random_address() {
  local b
  b=$(od -An -N6 -tx1 /dev/urandom) || return 1
  set -- $b
  printf '%02X:%s:%s:%s:%s:%s\n' $(( (0x$1 & 0xfe) | 0x02 )) "${2^^}" "${3^^}" "${4^^}" "${5^^}" "${6^^}"
}

# Make sure BT_ADDR is set: yours, the kept one, or a new random one that is then kept.
x13s_ensure_bt_addr() {
  x13s_load
  [[ -n $BT_ADDR ]] && return 0
  x13s_keep BT_ADDR "$(x13s_random_address)" || return 1
  x13s_load
  [[ -n $BT_ADDR ]]
}
