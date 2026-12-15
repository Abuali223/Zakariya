#!/usr/bin/env python3
# =====================================================================
# server-1215-nginx.py — server-1215.sh yordamchisi (audit 2026-12-15, A10-F2): Supabase GoTrue (/auth/v1/…) uchun nginx'da
#   IP bo'yicha so'rov chegarasi (nginx.conf.example — 0b bo'limi va ikki «location»).
#
#   scan  --dump <nginx -T chiqishi> --host <api xosti>
#         Yuklangan sozlamadan: API server{} bloklari qaysi faylda, chegara allaqachon bormi. Natija — shell uchun KEY=qiymat
#         satrlari (server-1215.sh «eval» qiladi; qiymatlar shlex bilan qo'shtirnoqlanadi):
#           SITES  — API server{} bloki bor fayllar (bo'shliq bilan; odatda bitta)
#           ZONE   — «limit_req_zone … zone=iqror_gotrue_token» yozilgan fayl (bo'sh — yo'q)
#           DONE   — chegara joylari allaqachon bor API server{} bloklari soni
#           TODO   — chegara qo'shiladigan (proksi qiluvchi «location /auth/» yoki «location /» bor) API server{} bloklari soni
#           OTHER  — na u, na bu (masalan 80 → 443 yo'naltirish) API server{} bloklari soni
#   patch --file <sayt fayli> --host <api xosti> --ips "<server IP'lari>" [--no-http] --out <yangi fayl>
#         Sayt faylining BOSHIGA http darajasidagi bo'lim (geo / map / limit_req_zone; --no-http bo'lsa — qo'shilmaydi: zona boshqa
#         faylda bor) va har bir API server{} blokiga — mavjud «location /auth/» (yo'q bo'lsa «location /») oldiga ikki joy:
#           location = /auth/v1/token { limit_req zone=iqror_gotrue_token …; <o'sha blok ichidagi proksi sozlamalari> }
#           location ~ ^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$ { limit_req zone=iqror_gotrue_mail …; <o'sha> }
#         Proksi sozlamalari (proxy_pass, sarlavhalar, vaqtlar) AYNAN ko'chiriladi — yo'naltirish o'zgarmaydi. Fayl o'zi
#         yozilmaydi: natija --out fayliga (server-1215.sh zaxira oladi, nginx -t va API javoblari bilan tekshiradi, xato
#         bo'lsa — qaytaradi).
#         Chiqish kodi: 0 — o'zgarish bor (--out yozildi); 3 — allaqachon bor (hech narsa yozilmadi); 4 — tuzilma tanilmadi
#         (qo'lda: nginx.conf.example).
# =====================================================================
import argparse, ipaddress, re, shlex, sys

MARK = "# server-1215.sh (audit 2026-12-15, A10-F2): GoTrue — IP bo'yicha chegara (nginx.conf.example 0b)"
MAIL_RE = '^/auth/v1/(signup|recover|otp|magiclink|resend|verify)$'


def strip_comment(line):
    """Satrdagi izohni olib tashlaydi (qo'shtirnoq ichidagi # izoh emas)."""
    out, q = [], None
    for ch in line:
        if q:
            out.append(ch)
            if ch == q:
                q = None
            continue
        if ch in ('"', "'"):
            q = ch
            out.append(ch)
            continue
        if ch == '#':
            break
        out.append(ch)
    return ''.join(out)


def blocks(lines):
    """{ } chuqurligini izohsiz matn bo'yicha kuzatib, bloklar ro'yxati: (bosh satr, yopuvchi satr, sarlavha, chuqurlik).
       Muvozanatsiz bo'lsa — None."""
    res, stack = [], []
    for i, raw in enumerate(lines):
        code = strip_comment(raw)
        for m in re.finditer(r'[{}]', code):
            if m.group() == '{':
                head = code[:m.start()].strip()
                if not head and i > 0:  # «{» alohida satrda — sarlavha oldingi satrda
                    head = strip_comment(lines[i - 1]).strip()
                stack.append((i, head))
            else:
                if not stack:
                    return None
                s, head = stack.pop()
                res.append((s, i, ' '.join(head.split()), len(stack)))
    return None if stack else res


def server_names(lines, s, e):
    """server{} bloki (s..e) ning O'Z server_name qiymatlari (ichki bloklarnikini emas)."""
    names, on = [], False
    depth = 0
    for i in range(s, e + 1):
        code = strip_comment(lines[i])
        for tok in re.split(r'(\s+|;|\{|\})', code):
            if not tok or tok.isspace():
                continue
            if tok == '{':
                depth += 1
                continue
            if tok == '}':
                depth -= 1
                continue
            if depth != 1:
                continue
            if tok == 'server_name':
                on = True
                continue
            if on:
                if tok == ';':
                    on = False
                    continue
                names.append(tok.lower())
    return names


def zone_defined(lines):
    return any(re.match(r'^\s*limit_req_zone\s.*\bzone=iqror_gotrue_token:', strip_comment(x)) for x in lines)


def analyse(lines, host):
    """API (server_name'da host bor) server{} bloklari: [(s, e, holat, shablon)] — holat: done | todo | other;
       shablon (todo uchun): (location bosh satri, yopuvchi satri). None — qavslar muvozanatsiz."""
    bl = blocks(lines)
    if bl is None:
        return None
    host = host.lower()
    res = []
    for (s, e, head, depth) in bl:
        if head != 'server' or host not in server_names(lines, s, e):
            continue
        body = [strip_comment(x) for x in lines[s:e + 1]]
        if any(re.search(r'\blimit_req\s+zone=iqror_gotrue_token\b', x) for x in body) \
                or any(re.match(r'^\s*location\s*=\s*/auth/v1/token\s*\{?\s*$', x) for x in body):
            res.append((s, e, 'done', None))
            continue
        # server{} blokining BEVOSITA ichidagi joylar (depth = server chuqurligi + 1)
        locs = [b for b in bl if s < b[0] and b[1] < e and b[3] == depth + 1]
        tpl = None
        for want in (r'^location /auth/$', r'^location /$'):
            cand = [b for b in locs if re.match(want, b[2])]
            if len(cand) == 1:
                tpl = cand[0]
                break
            if len(cand) > 1:
                break
        if tpl is None or not template_ok(lines, tpl):
            res.append((s, e, 'other', None))
            continue
        res.append((s, e, 'todo', (tpl[0], tpl[1])))
    return res


def template_ok(lines, tpl):
    """Shablon joyi ko'chirishga yaroqlimi: ko'p satrli, ichki bloklarsiz, proxy_pass — URI qismisiz (http(s)://xost[:port])."""
    ls, le = tpl[0], tpl[1]
    if ls == le:
        return False
    inner = [strip_comment(x) for x in lines[ls + 1:le]]
    # sarlavha va «{» bir satrda, undan keyin hech narsa yo'q; yopuvchi «}» — alohida satrda
    if not re.match(r'^\s*location\s+/(auth/)?\s*\{\s*$', strip_comment(lines[ls])) or strip_comment(lines[le]).strip() != '}':
        return False
    if any('{' in x or '}' in x for x in inner):
        return False
    pp = [x for x in inner if re.match(r'^\s*proxy_pass\s', x)]
    if len(pp) != 1:
        return False
    return re.match(r'^\s*proxy_pass\s+https?://[^/\s$;]+\s*;\s*$', pp[0]) is not None


def http_section(ips):
    geo = []
    seen = set()
    for tok in ['127.0.0.1', '::1'] + ips.split():
        try:
            ip = ipaddress.ip_address(tok.split('%')[0])
        except ValueError:
            continue
        if ip.is_link_local or ip.is_unspecified or ip.is_multicast:
            continue
        s = str(ip)
        if s in seen:
            continue
        seen.add(s)
        geo.append('    %-40s 1;' % s)
    return [
        MARK + ' — http darajasi.',
        "#   Token yangilash (grant_type=refresh_token) va OPTIONS — cheklanmaydi. Server o'zi (quyidagi IP'lar) — istisno.",
        "#   Joylar — pastdagi API server{} blokida («location = /auth/v1/token» va regex).",
        'geo $iqror_gotrue_internal {',
        '    %-40s 0;' % 'default',
    ] + geo + [
        '}',
        'map "$iqror_gotrue_internal:$request_method:$args" $iqror_gotrue_token_key {',
        '    "~^1:"                                       "";',
        '    "~^0:OPTIONS:"                               "";',
        '    "~^0:[A-Z]+:grant_type=refresh_token(&|$)"   "";',
        '    default                                      $binary_remote_addr;',
        '}',
        'map "$iqror_gotrue_internal:$request_method" $iqror_gotrue_mail_key {',
        '    "~^1:"       "";',
        '    "0:OPTIONS"  "";',
        '    default      $binary_remote_addr;',
        '}',
        'limit_req_zone $iqror_gotrue_token_key zone=iqror_gotrue_token:10m rate=6r/m;',
        'limit_req_zone $iqror_gotrue_mail_key  zone=iqror_gotrue_mail:10m  rate=6r/m;',
        '',
    ]


def cmd_scan(a):
    text = open(a.dump, encoding='utf-8', errors='replace').read()
    files, cur = {}, None
    order = []
    for line in text.split('\n'):
        m = re.match(r'^# configuration file (.+):$', line)
        if m:
            cur = m.group(1)
            if cur not in files:
                files[cur] = []
                order.append(cur)
            continue
        if cur is not None:
            files[cur].append(line)
    sites, zone, done, todo, other = [], '', 0, 0, 0
    for f in order:
        lines = files[f]
        if not zone and zone_defined(lines):
            zone = f
        res = analyse(lines, a.host)
        if res is None:
            print('BAD=%s' % shlex.quote(f))
            continue
        if res:
            sites.append(f)
        for (_s, _e, st, _t) in res:
            done += st == 'done'
            todo += st == 'todo'
            other += st == 'other'
    print('SITES=%s' % shlex.quote(' '.join(sites)))
    print('ZONE=%s' % shlex.quote(zone))
    print('DONE=%d' % done)
    print('TODO=%d' % todo)
    print('OTHER=%d' % other)
    return 0


def cmd_patch(a):
    text = open(a.file, encoding='utf-8').read()
    lines = text.split('\n')
    res = analyse(lines, a.host)
    if res is None:
        print('nginx: qavslar muvozanatsiz — fayl tanilmadi')
        return 4
    if not res:
        print('nginx: «server_name … %s» bloki topilmadi' % a.host)
        return 4
    todo = [r for r in res if r[2] == 'todo']
    has_zone = zone_defined(lines)
    if not todo:
        if any(r[2] == 'done' for r in res) and (has_zone or a.no_http):
            print("nginx: GoTrue chegarasi allaqachon bor — o'zgartirilmadi")
            return 3
        print("nginx: «%s» blokida proksi qiluvchi «location /auth/» topilmadi — qo'lda (nginx.conf.example)" % a.host)
        return 4
    for (_s, _e, _st, (ls, le)) in sorted(todo, key=lambda r: -r[3][0]):
        ind = re.match(r'^(\s*)', lines[ls]).group(1)
        inner = lines[ls + 1:le]
        step = '    '
        add = [ind + MARK,
               ind + 'location = /auth/v1/token {',
               ind + step + 'limit_req zone=iqror_gotrue_token burst=20 nodelay;',
               ind + step + 'limit_req_status 429;'] + inner + [ind + '}',
               ind + 'location ~ ' + MAIL_RE + ' {',
               ind + step + 'limit_req zone=iqror_gotrue_mail burst=10 nodelay;',
               ind + step + 'limit_req_status 429;'] + inner + [ind + '}']
        lines[ls:ls] = add
    if not has_zone and not a.no_http:
        lines[0:0] = http_section(a.ips or '')
    open(a.out, 'w', encoding='utf-8').write('\n'.join(lines))
    print("nginx: %d ta API server{} blokiga GoTrue chegarasi qo'shildi" % len(todo))
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd', required=True)
    s = sub.add_parser('scan')
    s.add_argument('--dump', required=True)
    s.add_argument('--host', required=True)
    p = sub.add_parser('patch')
    p.add_argument('--file', required=True)
    p.add_argument('--host', required=True)
    p.add_argument('--ips', default='')
    p.add_argument('--no-http', action='store_true')
    p.add_argument('--out', required=True)
    a = ap.parse_args()
    return cmd_scan(a) if a.cmd == 'scan' else cmd_patch(a)


if __name__ == '__main__':
    sys.exit(main())
