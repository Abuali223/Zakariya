# Face ID qurilmasini server bilan VPN orqali ulash (WireGuard)

Davomat hodisalari hozir ham ishlaydi (qurilma → server). Bu yo'l teskari yo'nalish uchun: sayt xodimni
qurilmaga qo'shishi va o'chirishi uchun server maktab ichidagi qurilmaga yetishi kerak.

**Tuzilish:** server — WireGuard «server», maktab routeri — «mijoz». Ulanishni router o'zi boshlaydi, shuning uchun
maktabda port ochish va oq (statik) IP shart emas. Tunnel orqali serverdan **faqat qurilma IP'siga** yo'l bor,
maktabning boshqa kompyuterlariga yo'q.

| | Manzil |
|---|---|
| Server tunnel manzili | 10.77.0.1 |
| Router tunnel manzili | 10.77.0.2/30 |
| Server porti | 51820/udp |

## Kerak bo'ladi
- Router WireGuard'ni qo'llashi: MikroTik (RouterOS 7+), Keenetic, TP-Link Omada/ER, GL.iNet, OpenWrt va boshqalar.
  Qo'llamasa — routerga ulangan doim yoqiq kompyuter/mini-PC'da WireGuard mijozi (shu yo'riqnoma bilan) yoki port usuli.
- Qurilmaning doimiy ichki IP manzili (qurilmada statik IP yoki routerda DHCP band qilish).

## 1. Qurilma (Hikvision)
1. Tarmoq sozlamasi: statik IP, shlyuz (gateway) = maktab routeri.
2. *Network → Advanced → Integration Protocol* — **ISAPI yoqilgan** bo'lsin.
3. Sayt uchun **alohida foydalanuvchi** oching (asosiy admin parolini bermang), kuchli parol bilan.
   Foydalanuvchi qo'shish/o'chirish huquqi bo'lsin (ba'zi modellarda bu faqat Administrator darajasida).
4. Qurilma vaqti to'g'ri bo'lsin (NTP).

## 2. Server (bir marta, roziligingiz bilan)
```bash
cd ~/iqror-repo && git fetch -q origin claude/iqror-med-school-impl-iqdntl && git checkout FETCH_HEAD -- migration/deploy/hik-vpn && bash migration/deploy/hik-vpn/setup-hik-vpn.sh init <QURILMA_IP>
```
Natijada **server ochiq kaliti** va **server manzili:51820** chiqadi — ularni routerga kiritasiz.
Hosting panelida tashqi firewall bo'lsa, 51820/udp ni u yerda ham oching.

## 3. Maktab routeri
WireGuard interfeys (mijoz) yarating:
- Interfeys manzili: `10.77.0.2/30`; router o'zining kalit juftini yaratadi — **ochiq kalitini** saqlab qo'ying.
- Peer: server ochiq kaliti; Endpoint: `server manzili:51820`; **AllowedIPs: `10.77.0.1/32`** (boshqa hech narsa);
  Persistent keepalive: `25`.
- Firewall (forward): tunnel interfeysidan kelganiga **faqat** `QURILMA_IP`, TCP 80 (va 443) ruxsat; tunnel
  interfeysidan qolgan hammasi — **rad**. Tunneldan routerning o'ziga (input) kirish — rad.
- Qurilmaning shlyuzi boshqa bo'lsa: tunneldan qurilmaga ketayotgan trafikka masquerade (src-nat) qo'shing.

MikroTik (RouterOS 7) namunasi — `<...>` o'rniga o'z qiymatlaringiz:
```
/interface wireguard add name=wg-hik listen-port=13231
/ip address add address=10.77.0.2/30 interface=wg-hik
/interface wireguard peers add interface=wg-hik public-key="<SERVER_OCHIQ_KALITI>" endpoint-address=<SERVER_IP> endpoint-port=51820 allowed-address=10.77.0.1/32 persistent-keepalive=25s
/ip firewall filter add chain=forward in-interface=wg-hik dst-address=<QURILMA_IP> protocol=tcp dst-port=80,443 action=accept place-before=0
/ip firewall filter add chain=forward in-interface=wg-hik action=drop place-before=1
/ip firewall filter add chain=input in-interface=wg-hik action=drop place-before=0
/interface wireguard print   ;# «public-key» — routerning ochiq kaliti
```

## 4. Serverda routerni qo'shish va tekshirish
```bash
bash migration/deploy/hik-vpn/setup-hik-vpn.sh peer <ROUTER_OCHIQ_KALITI>
bash migration/deploy/hik-vpn/setup-hik-vpn.sh check   # «Router ulangan» va «Qurilma javob berdi» chiqishi kerak
```

## 5. Saytga ulash
`/opt/iqror/auth/config.json` (yoki auth xizmatining config.json'i) → `hik` bo'limi:
```json
"hik": { "device": { "url": "http://<QURILMA_IP>", "user": "<sayt foydalanuvchisi>", "password": "<parol>", "timeoutMs": 15000 } }
```
`chmod 600` qilib, `sudo systemctl restart iqror-auth`. Admin panel → Xodimlar → Tahrirlash → «📷 Face ID qurilmasi»
holati **«Ulangan»** bo'lishi kerak. Avval bitta sinov xodimini qo'shib-o'chirib ko'ring.

> Parol 3–5 marta xato kiritilsa qurilma serverning tunnel manzilini vaqtincha bloklaydi — sayt xato parol bilan qayta urinmaydi.

## O'chirish (orqaga qaytarish)
Serverda `sudo systemctl disable --now wg-quick@wg-hik`, routerda wg-hik interfeysini o'chirish, config.json'dan `hik.device`ni olib tashlash.
