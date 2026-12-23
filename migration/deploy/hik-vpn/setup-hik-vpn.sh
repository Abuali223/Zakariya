#!/usr/bin/env bash
# Face ID qurilmasiga server → maktab VPN (WireGuard) yo'li. Serverda ishga tushiriladi (sudo kerak).
#   bash setup-hik-vpn.sh init 192.168.1.64     — kalit va wg-hik sozlamasini yaratadi, server ochiq kalitini chiqaradi
#   bash setup-hik-vpn.sh peer <ROUTER_PUBKEY>  — maktab routerining ochiq kalitini qo'shadi va tunnelni yoqadi
#   bash setup-hik-vpn.sh check                 — tunnel va qurilmaga yetishni tekshiradi
# Maxfiy kalit faqat serverda (/etc/wireguard, 0600) qoladi; repozitoriyaga hech narsa yozilmaydi.
# Tunnel faqat ikki manzilni o'tkazadi: routerning tunnel manzili va QURILMA IP'si (boshqa maktab tarmog'iga yo'l yo'q).
set -euo pipefail
IF=wg-hik; DIR=/etc/wireguard; CONF="$DIR/$IF.conf"; KEY="$DIR/$IF.key"; META="$DIR/$IF.device"
SRV_ADDR=10.77.0.1; PEER_ADDR=10.77.0.2; PORT=51820
ipok(){ [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && for o in ${1//./ }; do [ "$o" -le 255 ] || return 1; done; }
keyok(){ [[ "$1" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]]; }
need_wg(){ command -v wg >/dev/null 2>&1 || { echo "→ wireguard-tools o'rnatilmoqda"; sudo apt-get update -qq && sudo apt-get install -y -qq wireguard-tools; }; }
case "${1:-}" in
  init)
    DEV="${2:-}"; ipok "$DEV" || { echo "Qurilma IP manzilini bering, masalan: init 192.168.1.64"; exit 1; }
    need_wg; sudo install -d -m 0700 "$DIR"
    if ! sudo test -s "$KEY"; then (umask 077; wg genkey | sudo tee "$KEY" >/dev/null); sudo chmod 600 "$KEY"; fi
    echo "$DEV" | sudo tee "$META" >/dev/null
    if sudo test -s "$CONF"; then echo "⚠️  $CONF allaqachon bor — o'zgartirilmadi."; else
      { echo "[Interface]"; echo "Address = $SRV_ADDR/30"; echo "ListenPort = $PORT"; echo "PrivateKey = $(sudo cat "$KEY")"; } | sudo tee "$CONF" >/dev/null
      sudo chmod 600 "$CONF"; fi
    if command -v ufw >/dev/null 2>&1 && sudo ufw status | grep -q "Status: active"; then sudo ufw allow "$PORT/udp" comment 'Face ID VPN' >/dev/null; echo "✓ ufw: $PORT/udp ochildi"; fi
    echo; echo "Server ochiq kaliti (routerga kiritiladi):"; sudo cat "$KEY" | wg pubkey
    SIP=$(curl -fsS4 --max-time 5 https://ifconfig.me 2>/dev/null || true); [ -n "$SIP" ] || SIP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
    echo "Server manzili: ${SIP:-<server IP>}:$PORT"
    echo "Router tunnel manzili: $PEER_ADDR/30;  router 'AllowedIPs': $SRV_ADDR/32"
    echo "Hosting provayderida tashqi firewall bo'lsa, u yerda ham $PORT/udp ochilishi kerak." ;;
  peer)
    PK="${2:-}"; keyok "$PK" || { echo "Router ochiq kaliti noto'g'ri (44 belgi, '=' bilan tugaydi)"; exit 1; }
    sudo test -s "$CONF" || { echo "Avval: init <qurilma IP>"; exit 1; }
    DEV=$(sudo cat "$META"); sudo sed -i '/^\[Peer\]/,$d' "$CONF"
    { echo "[Peer]"; echo "PublicKey = $PK"; echo "AllowedIPs = $PEER_ADDR/32, $DEV/32"; } | sudo tee -a "$CONF" >/dev/null
    sudo systemctl enable -q wg-quick@$IF; sudo systemctl restart wg-quick@$IF; echo "✓ $IF yoqildi"; bash "$0" check || true ;;
  check)
    DEV=$(sudo cat "$META" 2>/dev/null || true); sudo wg show $IF || { echo "Tunnel yoqilmagan"; exit 1; }
    hs=$(sudo wg show $IF latest-handshakes | awk '{print $2}' | head -1)
    if [ -n "$hs" ] && [ "$hs" != 0 ]; then echo "✓ Router ulangan (oxirgi aloqa: $(( $(date +%s) - hs )) s oldin)"; else echo "✗ Router hali ulanmagan"; fi
    [ -n "$DEV" ] && { code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 6 "http://$DEV/ISAPI/System/deviceInfo" || true)
      case "$code" in 401|200) echo "✓ Qurilma javob berdi (http://$DEV, kod $code)";; *) echo "✗ Qurilmaga yetib bo'lmadi (http://$DEV, kod ${code:-0})";; esac; } ;;
  *) sed -n '2,7p' "$0"; exit 1 ;;
esac
