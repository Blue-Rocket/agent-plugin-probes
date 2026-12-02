# The probe's parser where parse.js cannot run, as: python3 -I parse.py <mode> [arg].
# The same as parse.js; keep the two in step. It prints a prompt's text only when the prompt
# is one of the probe's own, and otherwise only its length and the class of its first
# character.
import json
import re
import sys

NEEDLES = ['/cowork-local-hooks:', 'cowork-local-hooks:', 'cowork-hooks-probe-body',
           'PROBE-CTX-', 'PROBE-SYS-', 'PROBE-LOG-', 'PROBE-BANG-RAN', 'disabled by policy']


def one(v):
    return re.sub(r'[\r\n]+', ' ', '' if v is None else str(v))


def char_class(s):
    if not s:
        return 'empty'
    c = s[0]
    if c.isascii() and c.isalpha():
        return 'letter'
    if c.isascii() and c.isdigit():
        return 'digit'
    if c == '/':
        return 'slash'
    if c.isspace():
        return 'space'
    if ord(c) > 127:
        return 'non-ascii'
    return 'punctuation'


def is_probe(s):
    return s.lstrip().startswith('/cowork-local-hooks:') or 'cowork-hooks-probe' in s


def kind_of(s):
    if 'cowork-hooks-probe-body-ping' in s or re.match(r'\s*/cowork-local-hooks:ping\b', s):
        return 'ping'
    if 'cowork-hooks-probe-body-report' in s or re.match(r'\s*/cowork-local-hooks:report\b', s):
        return 'report'
    return 'other'


def cut(s, n):
    return s if len(s) <= n else s[:n] + '...(cut at %d of %d)' % (n, len(s))


def hook_lines(text, with_message):
    out = ['parser=python']
    try:
        o = json.loads(text)
    except Exception as e:
        return out + ['parse_error=' + one(e), 'input_len=%d' % len(text)]
    out.append('keys=' + ','.join(sorted(o.keys())))
    for k in ['session_id', 'hook_event_name', 'transcript_path', 'cwd', 'permission_mode', 'source', 'prompt_id', 'stop_hook_active']:
        if k in o:
            v = o[k]
            out.append(k + '=' + one(json.dumps(v) if isinstance(v, bool) else v))
    if 'prompt' in o:
        p = o['prompt']
        ps = p if isinstance(p, str) else json.dumps(p)
        out.append('prompt_type=' + ('string' if isinstance(p, str) else type(p).__name__))
        out.append('prompt_len=%d' % len(ps))
        out.append('prompt_class=' + char_class(ps))
        if is_probe(ps):
            out.append('probe=yes')
            out.append('kind=' + kind_of(ps))
            if ps.lstrip().startswith('/cowork-local-hooks:'):
                how = 'typed-command'
            elif 'cowork-hooks-probe-body' in ps:
                how = 'command-expansion'
            else:
                how = 'mentions-cowork-hooks-probe'
            out.append('prompt_is=' + how)
            out.append('prompt_json=' + json.dumps(ps, ensure_ascii=False))
            out.append('input_json=' + cut(json.dumps(o, ensure_ascii=False), 6000))
        else:
            out.append('probe=no')
    if with_message and 'last_assistant_message' in o:
        lm = o['last_assistant_message']
        ms = lm if isinstance(lm, str) else json.dumps(lm)
        out.append('last_message_type=' + ('string' if isinstance(lm, str) else type(lm).__name__))
        out.append('last_message_len=%d' % len(ms))
        out.append('last_message_json=' + json.dumps(ms[:6000] + ('...(cut)' if len(ms) > 6000 else ''), ensure_ascii=False))
    return out


def transcript_lines(path):
    out = ['parser=python']
    try:
        with open(path, encoding='utf-8', errors='replace') as f:
            lines = f.read().split('\n')
    except Exception:
        return out + ['(transcript unreadable: %s)' % path]
    rows = []
    for i, line in enumerate(lines):
        has = [n for n in NEEDLES if n in line]
        if not has:
            continue
        try:
            o = json.loads(line)
            if not isinstance(o, dict):
                o = {}
        except Exception:
            o = {}
        # Bookkeeping records repeat the prompt or bundle a whole request, and say nothing about order.
        if o.get('type') in ('last-prompt', 'api-request-blob'):
            continue
        att = o.get('attachment')
        sub = (att.get('type') if isinstance(att, dict) else None) or o.get('subtype') or ''
        row = 'line %d type=%s%s ts=%s%s len=%d has=%s' % (
            i + 1, one(o.get('type')), (' sub=' + one(sub)) if sub else '', one(o.get('timestamp')),
            ' meta' if o.get('isMeta') else '', len(line), '|'.join(has))
        # An excerpt only of the probe's own records: a user record that is the typed probe
        # command or its expansion, and a hook attachment that carries a probe marker. Never
        # of a record that bundles other context, such as an API request.
        body = None
        msg = o.get('message')
        if o.get('type') == 'user' and isinstance(msg, dict) and (
                'cowork-hooks-probe-body' in line or '<command-name>/cowork-local-hooks:' in line):
            body = msg.get('content')
        if (o.get('type') == 'attachment' and isinstance(att, dict) and str(att.get('type')).startswith('hook_')
                and ('PROBE-CTX-' in line or 'PROBE-SYS-' in line)):
            body = att
        if body is not None and len(line) < 20000:
            row += '\n      excerpt=' + cut(json.dumps(body, ensure_ascii=False), 1500)
        rows.append(row)
    if len(rows) > 40:
        out.append('(%d earlier matching records left out)' % (len(rows) - 40))
        rows = rows[-40:]
    return out + (rows or ['(no record in the transcript mentions the probe)'])


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else 'hook'
    if mode == 'transcript':
        print('\n'.join(transcript_lines(sys.argv[2] if len(sys.argv) > 2 else '')))
        return
    text = sys.stdin.read()
    print('\n'.join(hook_lines(text, len(sys.argv) > 2 and sys.argv[2] == 'message')))


main()
