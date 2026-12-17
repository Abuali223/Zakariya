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
MAIL_PATHS = ('signup', 'recover', 'otp', 'magiclink', 'resend', 'verify')
MAIL_RE = '^/auth/v1/(' + '|'.join(MAIL_PATHS) + ')$'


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
        for pos, ch in braces(code):
            if ch == '{':
                head = code[:pos].strip()
                if not head and i > 0:  # «{» alohida satrda — sarlavha oldingi satrda
                    head = strip_comment(lines[i - 1]).strip()
                stack.append((i, head))
            else:
                if not stack:
                    return None
                s, head = stack.pop()
                res.append((s, i, ' '.join(head.split()), len(stack)))
    return None if stack else res


def braces(code):
    """Qo'shtirnoqdan tashqaridagi { va } (o'rni, belgi)."""
    q = None
    for i, ch in enumerate(code):
        if q:
            if ch == q:
                q = None
        elif ch in ('"', "'"):
            q = ch
        elif ch in '{}':
            yield i, ch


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


def parse_loc(head):
    """«location [=|^~|~|~*] arg» → (modifikator, arg); location emas — None."""
    m = re.match(r'^location\s+(=|\^~|~\*|~)?\s*(\S.*)$', head)
    if not m:
        return None
    arg = m.group(2).strip()
    if len(arg) >= 2 and arg[0] == arg[-1] and arg[0] in '"\'':
        arg = arg[1:-1]
    return (m.group(1) or ''), arg


def select_loc(uri, locs):
    """nginx joy tanlash qoidasi (server{} ichidagi bevosita joylar): aniq (=) → eng uzun prefiks (^~ bo'lsa — shu) → regex
       (fayldagi tartib bo'yicha birinchisi) → eng uzun prefiks. Natija: (joy | None, ishonchli) — Python'da kompilyatsiya
       bo'lmagan regex uchrasa ishonchli=False."""
    sure = True
    for l in locs:
        if l['mod'] == '=' and l['arg'] == uri:
            return l, sure
    best = None
    for l in locs:
        if l['mod'] in ('', '^~') and not l['arg'].startswith('@') and uri.startswith(l['arg']):
            if best is None or len(l['arg']) > len(best['arg']):
                best = l
    if best is not None and best['mod'] == '^~':
        return best, sure
    for l in locs:
        if l['mod'] in ('~', '~*'):
            try:
                if re.search(l['arg'], uri, re.I if l['mod'] == '~*' else 0):
                    return l, sure
            except re.error:
                sure = False
    return best, sure


def template_inner(lines, l):
    """Shablon joyi ichini ko'chirishga tayyorlaydi: (satrlar, None) yoki (None, sabab). Ko'chiriladi: proxy_pass (URI'siz),
       include (ichida proksi deb olinadi — natija nginx -t va API javoblari bilan tekshiriladi), sarlavhalar, vaqtlar va h.k."""
    ls, le = l['s'], l['e']
    if ls == le:
        return None, 'bir satrli blok'
    if not re.match(r'^\s*location\b[^{]*\{\s*$', strip_comment(lines[ls])) or strip_comment(lines[le]).strip() != '}':
        return None, "sarlavha yoki «}» alohida satrda emas"
    inner = list(lines[ls + 1:le])
    code = [strip_comment(x) for x in inner]
    if any(list(braces(x)) for x in code):
        return None, 'ichida ichki blok bor'
    pp = [i for i, x in enumerate(code) if re.match(r'^\s*proxy_pass\s', x)]
    if not pp:
        if any(re.match(r'^\s*include\s', x) for x in code):
            return inner, None
        return None, "proksi emas (proxy_pass yo'q)"
    if len(pp) > 1:
        return None, 'bir nechta proxy_pass'
    m = re.match(r'^(\s*proxy_pass\s+)(https?://[^/\s$;]+)(/[^\s;]*)?\s*;\s*$', code[pp[0]])
    if not m:
        return None, "proxy_pass tanilmadi (o'zgaruvchi yoki boshqa ko'rinish)"
    if m.group(3):
        # URI qismi faqat aynan bir xil (identity) bo'lsa — «location /auth/ { proxy_pass http://h:p/auth/; }»: URI'siz yoziladi
        if l['mod'] != '' or m.group(3) != l['arg']:
            return None, 'proxy_pass URI qismi bilan (%s)' % m.group(3)
        inner[pp[0]] = m.group(1) + m.group(2) + ';'
    return inner, None


def loc_diag(lines, locs, tok):
    """Qo'lda hal qilish uchun qisqa ro'yxat: /auth/v1/token qaysi joyga tushadi va server{} dagi joylar (maxfiy qiymatsiz)."""
    out = []
    for l in locs:
        if l['s'] == l['e']:
            first = strip_comment(lines[l['s']])
            text = first[first.find('{') + 1:]
        else:
            text = ' '.join(strip_comment(x).strip() for x in lines[l['s'] + 1:l['e']])
        m = re.search(r'\b(proxy_pass\s+[^;]+|return\s+[^;]+|try_files\s+[^;]+|include\s+[^;]+|root\s+[^;]+|alias\s+[^;]+)', text)
        out.append(l['head'] + (' [' + ' '.join(m.group(1).split()) + ']' if m else ''))
    return '/auth/v1/token → %s; joylar: %s' % (tok['head'] if tok else "yo'q", ', '.join(out))


def analyse(lines, host):
    """API (server_name'da host bor) server{} bloklari: [dict] — st: done | todo | other; todo uchun: tpl (shablon joy),
       inner (ko'chiriladigan satrlar), mode (regex — xat yo'llari bitta regex joyda; exact — shablon «^~» bo'lsa regex
       tekshirilmaydi, shu sabab olti aniq joy). other uchun: why (sabab), diag. None — qavslar muvozanatsiz."""
    bl = blocks(lines)
    if bl is None:
        return None
    host = host.lower()
    res = []
    for (s, e, head, depth) in bl:
        if head != 'server' or host not in server_names(lines, s, e):
            continue
        locs = []
        for b in bl:
            if s < b[0] and b[1] < e and b[3] == depth + 1:
                p = parse_loc(b[2])
                if p:
                    locs.append({'s': b[0], 'e': b[1], 'head': b[2], 'mod': p[0], 'arg': p[1]})
        locs.sort(key=lambda l: l['s'])
        tok, sure1 = select_loc('/auth/v1/token', locs)
        sig, sure2 = select_loc('/auth/v1/signup', locs)
        r = {'s': s, 'e': e, 'st': 'other', 'tpl': None, 'inner': None, 'mode': None, 'why': '', 'diag': loc_diag(lines, locs, tok)}
        body = [strip_comment(x) for x in lines[s:e + 1]]
        if any(re.search(r'\blimit_req\s+zone=iqror_gotrue_token\b', x) for x in body) \
                or any(l['mod'] == '=' and l['arg'] == '/auth/v1/token' for l in locs):
            r['st'] = 'done'
        elif not (sure1 and sure2):
            r['why'] = "regex joyni tekshirib bo'lmadi"
        elif tok is None:
            r['why'] = "/auth/v1/token hech qaysi joyga tushmaydi"
        elif sig is not tok:
            r['why'] = '/auth/v1/token va /auth/v1/signup turli joylarda'
        else:
            inner, why = template_inner(lines, tok)
            if inner is None:
                r['why'] = why
            else:
                r.update(st='todo', tpl=tok, inner=inner, mode='exact' if tok['mod'] == '^~' else 'regex')
        res.append(r)
    return res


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
    sites, zone, done, todo, other, whys, diags = [], '', 0, 0, 0, [], []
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
        for r in res:
            done += r['st'] == 'done'
            todo += r['st'] == 'todo'
            other += r['st'] == 'other'
            if r['st'] == 'other' and r['why']:
                whys.append(r['why'])
                diags.append(r['diag'])
    print('SITES=%s' % shlex.quote(' '.join(sites)))
    print('WHY=%s' % shlex.quote(' | '.join(dict.fromkeys(whys))))
    print('DIAG=%s' % shlex.quote(' | '.join(dict.fromkeys(diags))[:900]))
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
    todo = [r for r in res if r['st'] == 'todo']
    has_zone = zone_defined(lines)
    if not todo:
        if any(r['st'] == 'done' for r in res) and (has_zone or a.no_http):
            print("nginx: GoTrue chegarasi allaqachon bor — o'zgartirilmadi")
            return 3
        bad = [r for r in res if r['st'] == 'other' and r['why']] or res
        print("nginx: «%s» blokida GoTrue joyi tanilmadi (%s) — %s" % (a.host, bad[0]['why'] or '?', bad[0]['diag']))
        return 4
    for r in sorted(todo, key=lambda r: -r['tpl']['s']):
        ls = r['tpl']['s']
        ind = re.match(r'^(\s*)', lines[ls]).group(1)
        inner = r['inner']
        step = '    '
        add = [ind + MARK,
               ind + 'location = /auth/v1/token {',
               ind + step + 'limit_req zone=iqror_gotrue_token burst=20 nodelay;',
               ind + step + 'limit_req_status 429;'] + inner + [ind + '}']
        mail = [('location ~ ' + MAIL_RE)] if r['mode'] == 'regex' else ['location = /auth/v1/' + x for x in MAIL_PATHS]
        for h in mail:
            add += [ind + h + ' {',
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
