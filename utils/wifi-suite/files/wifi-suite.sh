#!/bin/sh
# Copyright 2021-2023 Hannu Nyman
# Modified by Double-G through v16 (2026-02-25).
# v17 changes (2026-11-22): OpenWrt 25.12.6 parsing and client lookups.
# v18 changes (2026-11-24): optional hostname map for external sources such as TR-064.
# SPDX-License-Identifier: GPL-2.0-only
# Original: https://forum.openwrt.org/t/802-11r-fast-transition-how-to-understand-that-ft-works/110920/229?u=double-g
# Reference: OpenWrt v25.12.6, hostapd ca266cc24d8705eb1a2a0857ad326e48b1408b20

export LC_ALL=C
sort_clients=false
local_only=false
host_map=
host_map_loaded=false
ctrl_dir=/var/run/hostapd

while [ "$#" -gt 0 ]; do
    case "$1" in
        -s|--sort) sort_clients=true ;;
        -l|--local) local_only=true ;;
        --host-map)
            case "${2:-}" in
                ''|-*) printf 'Usage: --host-map FILE\n' >&2; exit 2 ;;
            esac
            host_map=$2
            shift ;;
        -h|--help)
            printf 'Usage: %s [-s | --sort] [-l | --local] [--host-map FILE] [-h | --help]\n' "${0##*/}"
            printf '  -s  Sort by hostname, IP or MAC within each interface.\n'
            printf '  -l  Identify clients using local DHCP leases and UCI only.\n'
            printf '  --host-map FILE  Try a MAC<TAB>hostname list after other lookups.\n'
            printf '                   Ignored with --local.\n'
            exit 0 ;;
        *) printf 'Unknown option: %s (see --help)\n' "$1" >&2; exit 2 ;;
    esac
    shift
done

if ! command -v hostapd_cli >/dev/null 2>&1; then
    printf 'hostapd_cli is missing. Install it with: apk add hostapd-utils\n' >&2
    exit 1
fi
if [ ! -d "$ctrl_dir" ]; then
    printf 'Hostapd socket directory is missing: %s\n' "$ctrl_dir" >&2
    exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/wifi-suite.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
for source in leases uci neigh; do
    : > "$tmp/$source" || exit 1
done
if [ -r /tmp/dhcp.leases ]; then
    cat /tmp/dhcp.leases > "$tmp/leases"
fi
if command -v uci >/dev/null 2>&1; then
    uci -q show dhcp > "$tmp/uci" 2>/dev/null
fi
if [ "$local_only" = false ] && command -v ip >/dev/null 2>&1; then
    ip neigh show > "$tmp/neigh" 2>/dev/null
fi
if [ "$local_only" = false ] && [ -n "$host_map" ]; then
    if [ -f "$host_map" ] && cat 2>/dev/null < "$host_map" > "$tmp/host-map"; then
        host_map_loaded=true
    else
        printf 'Warning: cannot read host map: %s\n' "$host_map" >&2
    fi
fi

field() {
    printf '%s\n' "$1" | awk -v key="$2=" 'index($0,key)==1 { print substr($0,length(key)+1); exit }'
}

bandwidth() {
    # Match the kernel channel to this BSS before using the reported width.
    if command -v iw >/dev/null 2>&1; then
        iw_width=$(iw dev "$ifname" info 2>/dev/null | awk -v ch="$channel" -v f="$freq" '
            $1=="channel" && $2==ch && $3=="(" f && $5=="width:" && $7=="MHz," {
                if ($6 ~ /^[0-9]+([+]80)?$/) print $6 " MHz"
                exit
            }')
        if [ -n "$iw_width" ]; then
            printf '%s\n' "$iw_width"
            return
        fi
    fi

    printf '%s\n' "$status" | awk -F= '
        { value[$1]=$2 }
        END {
            for (i=1; i<=3; i++) {
                mode=(i==1 ? "eht" : i==2 ? "he" : "vht")
                key=mode "_oper_chwidth"
                if (key in value) {
                    width=value[key]
                    center=value[mode "_oper_centr_freq_seg0_idx"]
                    break
                }
            }
            freq=value["freq"]+0
            if (freq<=0) {print "Unknown"; exit}
            if (width==1) print "80 MHz"
            else if (width==2) print "160 MHz"
            else if (width==3) print "80+80 MHz"
            else if (width==9) print "320 MHz"
            else if (width==8) print "40 MHz"
            else if (width!="" && width!=0) print "Unknown"
            else if (value["secondary_channel"] ~ /^-?1$/) print "40 MHz"
            else if (freq>=5925 && freq<=7125) {
                # STATUS can mask secondary_channel on 6 GHz (HT disabled).
                delta=center-value["channel"]
                if (center>0 && (delta==2 || delta==-2)) print "40 MHz"
                else if (width==0 && (center==0 || delta==0)) print "20 MHz"
                else print "Unknown"
            } else if (freq<5925 && value["secondary_channel"]=="0") print "20 MHz"
            else print "Unknown"
        }'
}

identify_station() {
    identity=$(awk -v mac="$1" -v iface="$ifname" -v bridge="$bridge" '
        function clean(s) { gsub(/[[:cntrl:]]/, "", s); return s=="*" ? "" : s }
        BEGIN { quote=sprintf("%c", 39) }
        FILENAME==ARGV[1] && tolower($2)==mac && $3!="*" && $3!="" {
            if (lease_ip=="") { lease_ip=$3; lease_name=clean($4) }
        }
        FILENAME==ARGV[2] && /^dhcp\./ {
            eq=index($0, "=")
            if (!eq) next
            n=split(substr($0,1,eq-1), key, ".")
            val=substr($0,eq+1)
            if (n==2 && val=="host") hosts[key[2]]=1
            if (n!=3) next
            sec=key[2]
            if (key[3]=="mac") {
                gsub(quote, " ", val)
                count=split(val, list, /[[:space:]]+/)
                for (i=1; i<=count; i++)
                    if (tolower(list[i])==mac) matches[sec]=1
            } else if (key[3]=="ip" || key[3]=="name") {
                sub("^" quote, "", val)
                sub(quote "$", "", val)
                gsub(quote "\\\\" quote quote, quote, val)
                if (key[3]=="ip" && val ~ /^[0-9]+([.][0-9]+){3}$/) config_ip[sec]=val
                else if (key[3]=="name") config_name[sec]=clean(val)
            }
        }
        FILENAME==ARGV[3] {
            dev=""; lladdr=""; bad=0
            for (i=2; i<=NF; i++) {
                if ($i=="dev") dev=$(i+1)
                if ($i=="lladdr") lladdr=tolower($(i+1))
                if ($i=="FAILED" || $i=="INCOMPLETE") bad=1
            }
            if (bad || lladdr!=mac || $1 !~ /^[0-9A-Fa-f:.]+$/) next
            rank=(dev==iface || (bridge!="" && dev==bridge) ? 4 : 0)
            rank+=($1 !~ /:/ ? 2 : tolower($1) !~ /^fe[89ab]/ ? 1 : 0)
            tie=dev " " $1
            if (neighbor=="" || rank>best_rank || (rank==best_rank && tie<best_tie)) {
                neighbor=$1; best_rank=rank; best_tie=tie
            }
        }
        END {
            for (sec in matches) {
                if (!hosts[sec] || (lease_ip!="" && config_ip[sec]!="" && config_ip[sec]!=lease_ip)) continue
                if (best=="" || (config_ip[sec]!="" && config_ip[best]=="") ||
                    ((config_ip[sec]=="") == (config_ip[best]=="") && sec<best)) best=sec
            }
            ip=lease_ip!="" ? lease_ip : config_ip[best]!="" ? config_ip[best] : neighbor
            name=lease_name!="" ? lease_name : config_name[best]
            print ip
            print name
        }' "$tmp/leases" "$tmp/uci" "$tmp/neigh")
    client_ip=${identity%%"$newline"*}
    client_name=
    case "$identity" in *"$newline"*) client_name=${identity#*"$newline"} ;; esac
    if [ "$local_only" = false ] && [ -n "$client_ip" ] && [ -z "$client_name" ] &&
       command -v nslookup >/dev/null 2>&1; then
        client_name=$(nslookup -timeout=2 -retry=1 "$client_ip" 2>/dev/null |
            awk '$2=="name" && $3=="=" && $4 ~ /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/ {
                split($4, parts, "."); print parts[1]; exit
            }')
    fi
    if [ -z "$client_name" ] && [ "$host_map_loaded" = true ]; then
        client_name=$(awk -v mac="$1" '
            {
                separator=index($0,"\t")
                if (!separator || tolower(substr($0,1,separator-1))!=mac) next
                name=substr($0,separator+1)
                sub(/\r$/, "", name)
                sub(/^ +/, "", name)
                sub(/ +$/, "", name)
                if (name!="" && name!="*" && name !~ /[[:cntrl:]]/) {
                    print name
                    exit
                }
            }' "$tmp/host-map")
    fi
    if [ -n "$client_ip" ]; then
        display_name="${client_name:-?} ($client_ip)"
        sort_name=${client_name:-$client_ip}
    elif [ -n "$client_name" ] && [ "$host_map_loaded" = true ]; then
        display_name="$client_name ($1)"
        sort_name=$client_name
    else
        display_name=$1
        sort_name=$1
    fi
}

security() {
    proto=Unknown
    case "$1" in 1) proto=WPA ;; 2) proto=RSN ;; esac
    akm=${2:-Unknown}
    case "$2" in
        00-0f-ac-1|00-50-f2-1) akm=802.1X ;;
        00-0f-ac-2|00-50-f2-2) akm=PSK ;;
        00-0f-ac-3) akm=FT-802.1X ;;
        00-0f-ac-4) akm=FT-PSK ;;
        00-0f-ac-5) akm=802.1X-SHA256 ;;
        00-0f-ac-6) akm=PSK-SHA256 ;;
        00-0f-ac-7) akm=TPK ;;
        00-0f-ac-8) akm=SAE; proto=WPA3 ;;
        00-0f-ac-9) akm=FT-SAE; proto=WPA3 ;;
        00-0f-ac-11) akm=Suite-B ;;
        00-0f-ac-12) akm=Suite-B-192 ;;
        00-0f-ac-13) akm=FT-802.1X-SHA384 ;;
        00-0f-ac-14) akm=FILS-SHA256 ;;
        00-0f-ac-15) akm=FILS-SHA384 ;;
        00-0f-ac-16) akm=FT-FILS-SHA256 ;;
        00-0f-ac-17) akm=FT-FILS-SHA384 ;;
        00-0f-ac-18) akm=OWE; proto='Enhanced Open' ;;
        00-0f-ac-19) akm=FT-PSK-SHA384 ;;
        00-0f-ac-20) akm=PSK-SHA384 ;;
        00-0f-ac-21) akm=PASN ;;
        00-0f-ac-22) akm=FT-802.1X-SHA384-Unrestricted ;;
        00-0f-ac-23) akm=802.1X-SHA384 ;;
        00-0f-ac-24) akm=SAE-EXT-KEY; proto=WPA3 ;;
        00-0f-ac-25) akm=FT-SAE-EXT-KEY; proto=WPA3 ;;
        00-40-96-0) akm=CCKM ;;
        50-6f-9a-2) akm=DPP ;;
    esac

    cipher=${3:-Unknown}
    case "$3" in
        00-0f-ac-0|00-50-f2-0) cipher=None ;;
        00-0f-ac-1) cipher=WEP-40 ;;
        00-0f-ac-2|00-50-f2-2) cipher=TKIP ;;
        00-0f-ac-4|00-50-f2-4) cipher=CCMP-128 ;;
        00-0f-ac-5) cipher=WEP-104 ;;
        00-0f-ac-8) cipher=GCMP-128 ;;
        00-0f-ac-9) cipher=GCMP-256 ;;
        00-0f-ac-10) cipher=CCMP-256 ;;
    esac
}

station_row() {
    identify_station "$1"
    # The first column is a temporary sort key, removed before display.
    printf '%s\t  STA: %-32s | %-8s | %-13s (%s) | %s\n' \
        "$sort_name" "$display_name" "$2" "$proto" "$akm" "$cipher"
}

list_from_ubus() {
    # OpenWrt Basic/Mini omit STA/MIB. get_clients has HT/VHT/HE flags,
    # but no per-station AKM or pairwise cipher in 25.12.6.
    [ -z "$link_id" ] || return 1
    ubus call "hostapd.$ifname" get_clients > "$tmp/clients.json" 2>/dev/null || return 1
    ucode -e '
        import { stdin } from "fs";
        let clients = json(stdin).clients;
        if (type(clients) != "object") exit(1);
        for (let mac, sta in clients) {
            if (sta.assoc && match(mac, /^([a-fA-F0-9]{2}:){5}[a-fA-F0-9]{2}$/))
                printf("%s\t%s\n", lc(mac), sta.he ? "Wi-Fi 6+" :
                    sta.vht ? "Wi-Fi 5" : sta.ht ? "Wi-Fi 4" : "Legacy");
        }
    ' < "$tmp/clients.json" 2>/dev/null
}

newline='
'
tab=$(printf '\t')
mac_pattern='^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$'
divider='=================================================================================================='
[ "$sort_clients" = true ] && sort_label=Enabled || sort_label=Disabled
[ "$local_only" = true ] && lookup_label='Local (Leases/UCI)' || lookup_label='Full (Leases/UCI/Neighbor/DNS)'
[ "$host_map_loaded" = true ] && lookup_label="$lookup_label + Host map"
printf '%s\nSTATION DETAILS BY INTERFACE (v18)\nSorting: %s | Mode: %s\n%s\n' \
    "$divider" "$sort_label" "$lookup_label" "$divider"

found=false
for path in "$ctrl_dir"/*; do
    [ -S "$path" ] || continue
    socket=${path##*/}
    [ "$socket" = global ] && continue
    status=$(hostapd_cli -p "$ctrl_dir" -i "$socket" status 2>/dev/null)
    state=$(field "$status" state)
    if [ -z "$state" ]; then
        printf 'Warning: cannot read Hostapd status for %s.\n' "$socket" >&2
        continue
    fi
    link_id=$(field "$status" link_id)
    ifname=$socket
    if [ -n "$link_id" ]; then
        # The unsuffixed MLD socket can represent the same link as a link socket.
        [ -S "${path}_link$link_id" ] && continue
        ifname=${socket%_link"$link_id"}
    fi
    found=true
    bridge=$(readlink "/sys/class/net/$ifname/master" 2>/dev/null)
    bridge=${bridge##*/}

    channel=$(field "$status" channel)
    freq=$(field "$status" freq)
    ap_gen=$(printf '%s\n' "$status" | awk -F= '
        { enabled[$1]=$2 }
        END {
            if (enabled["ieee80211be"]==1) print "Wi-Fi 7"
            else if (enabled["ieee80211ax"]==1) print "Wi-Fi 6"
            else if (enabled["ieee80211ac"]==1) print "Wi-Fi 5"
            else if (enabled["ieee80211n"]==1) print "Wi-Fi 4"
            else print "Legacy/Unknown"
        }')
    config=$(hostapd_cli -p "$ctrl_dir" -i "$socket" get_config 2>/dev/null | awk '/^ssid=/ {print; exit}')
    ssid=${config#ssid=}
    if [ -z "$config" ]; then
        ssid=$(printf '%s\n' "$status" | awk -v iface="$ifname" '
            /^bss\[[0-9]+\]=/ && substr($0,index($0,"=")+1)==iface {
                key="ssid" substr($0,4,index($0,"=")-4) "="
            }
            /^ssid\[[0-9]+\]=/ { ssid[substr($0,1,index($0,"="))]=substr($0,index($0,"=")+1) }
            END { print ssid[key] }')
    fi
    printf '\n[ IF: %s | SSID: %s | %s (%s) | Channel: %s (%s MHz) ]\n' \
        "$socket" "${ssid:-?}" "$ap_gen" "$(bandwidth)" "${channel:-?}" "${freq:-?}"

    stations=$(hostapd_cli -p "$ctrl_dir" -i "$socket" list_sta 2>/dev/null)
    if [ "$?" -ne 0 ]; then
        printf '  (Unable to query stations)\n'
        continue
    fi
    macs=$(printf '%s\n' "$stations" | awk -v pat="$mac_pattern" '$0 ~ pat {print tolower($0)}')
    : > "$tmp/rows"
    if [ -z "$macs" ]; then
        probe=$(hostapd_cli -p "$ctrl_dir" -i "$socket" raw STA-FIRST 2>/dev/null)
        case "$probe" in
            'UNKNOWN COMMAND'*)
                if fallback=$(list_from_ubus); then
                    printf '  (Hostapd station MIB unavailable; showing ubus data)\n'
                    security '' '' ''
                    while IFS="$tab" read -r mac gen; do
                        [ -n "$mac" ] && station_row "$mac" "$gen"
                    done > "$tmp/rows" <<EOF
$fallback
EOF
                else
                    printf '  (Station details require a full wpad/hostapd build with MIB support)\n'
                    continue
                fi ;;
            ''|FAIL)
                if [ -n "$stations" ]; then
                    printf '  (Unable to query stations)\n'
                    continue
                fi ;;
            *)
                macs=$(printf '%s\n' "$probe" | awk -v pat="$mac_pattern" 'NR==1 && $0 ~ pat { print tolower($0) }')
                if [ -z "$macs" ]; then
                    printf '  (Unable to query stations)\n'
                    continue
                fi ;;
        esac
    fi
    if [ -n "$macs" ]; then
        while IFS= read -r mac; do
            sta=$(hostapd_cli -p "$ctrl_dir" -i "$socket" sta "$mac" 2>/dev/null) || continue
            [ "$(printf '%s\n' "$sta" | awk 'NR==1 {print tolower($0); exit}')" = "$mac" ] || continue
            flags=$(field "$sta" flags)
            case "$flags" in *'[ASSOC]'*) ;; *) continue ;; esac
            case "$flags" in
                *'[EHT]'*) gen='Wi-Fi 7' ;;
                *'[HE]'*) gen='Wi-Fi 6' ;;
                *'[VHT]'*) gen='Wi-Fi 5' ;;
                *'[HT]'*) gen='Wi-Fi 4' ;;
                *) gen=Legacy ;;
            esac
            security "$(field "$sta" wpa)" "$(field "$sta" AKMSuiteSelector)" \
                "$(field "$sta" dot11RSNAStatsSelectedPairwiseCipher)"
            station_row "$mac" "$gen"
        done > "$tmp/rows" <<EOF
$macs
EOF
    fi

    if [ ! -s "$tmp/rows" ]; then
        printf '  (No stations connected)\n'
    elif [ "$sort_clients" = true ]; then
        awk -F '\t' '{print tolower($1) "\t" substr($0,index($0,"\t")+1)}' "$tmp/rows" |
            sort | cut -f2-
    else
        cut -f2- "$tmp/rows"
    fi
done

if [ "$found" = false ]; then
    printf 'No readable Hostapd BSS sockets in %s.\n' "$ctrl_dir" >&2
    exit 1
fi
printf '%s\n' "$divider"


