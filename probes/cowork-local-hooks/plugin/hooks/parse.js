// The probe's parser on macOS, run as: osascript -l JavaScript parse.js <mode> [arg].
// Mode "hook" reads a hook's input on stdin and prints key=value lines; it prints a prompt's
// text only when the prompt is one of the probe's own (see isProbe), and otherwise only its
// length and the class of its first character. With the argument "message" it also prints
// the Stop hook's last_assistant_message. Mode "transcript" reads the transcript at the path
// given and prints a line for each record that mentions the probe. parse.py is the same in
// Python; keep the two in step.
ObjC.import('Foundation');

var NEEDLES = ['/cowork-local-hooks:', 'cowork-local-hooks:', 'cowork-hooks-probe-body',
  'PROBE-CTX-', 'PROBE-SYS-', 'PROBE-LOG-', 'PROBE-BANG-RAN', 'disabled by policy'];

function one(v) { return String(v === undefined || v === null ? '' : v).replace(/[\r\n]+/g, ' '); }

function charClass(s) {
  if (!s.length) return 'empty';
  var c = s.charAt(0);
  if (/[A-Za-z]/.test(c)) return 'letter';
  if (/[0-9]/.test(c)) return 'digit';
  if (c === '/') return 'slash';
  if (/\s/.test(c)) return 'space';
  if (c.charCodeAt(0) > 127) return 'non-ascii';
  return 'punctuation';
}

function isProbe(s) {
  var t = s.replace(/^\s+/, '');
  return t.indexOf('/cowork-local-hooks:') === 0 || s.indexOf('cowork-hooks-probe') >= 0;
}

function kindOf(s) {
  if (s.indexOf('cowork-hooks-probe-body-ping') >= 0 || /^\s*\/cowork-local-hooks:ping\b/.test(s)) return 'ping';
  if (s.indexOf('cowork-hooks-probe-body-report') >= 0 || /^\s*\/cowork-local-hooks:report\b/.test(s)) return 'report';
  return 'other';
}

function hookLines(text, withMessage) {
  var out = ['parser=jxa'];
  var o;
  try { o = JSON.parse(text); } catch (e) { out.push('parse_error=' + one(e)); out.push('input_len=' + text.length); return out; }
  out.push('keys=' + Object.keys(o).sort().join(','));
  ['session_id', 'hook_event_name', 'transcript_path', 'cwd', 'permission_mode', 'source', 'prompt_id', 'stop_hook_active']
    .forEach(function (k) { if (k in o) out.push(k + '=' + one(o[k])); });
  if ('prompt' in o) {
    var p = o.prompt;
    var ps = typeof p === 'string' ? p : JSON.stringify(p);
    out.push('prompt_type=' + typeof p);
    out.push('prompt_len=' + ps.length);
    out.push('prompt_class=' + charClass(ps));
    if (isProbe(ps)) {
      out.push('probe=yes');
      out.push('kind=' + kindOf(ps));
      var trimmed = ps.replace(/^\s+/, '');
      out.push('prompt_is=' + (trimmed.indexOf('/cowork-local-hooks:') === 0 ? 'typed-command'
        : ps.indexOf('cowork-hooks-probe-body') >= 0 ? 'command-expansion' : 'mentions-cowork-hooks-probe'));
      out.push('prompt_json=' + JSON.stringify(ps));
      var whole = JSON.stringify(o);
      out.push('input_json=' + (whole.length > 6000 ? whole.slice(0, 6000) + '...(cut at 6000 of ' + whole.length + ')' : whole));
    } else {
      out.push('probe=no');
    }
  }
  if (withMessage && 'last_assistant_message' in o) {
    var lm = o.last_assistant_message;
    var ms = typeof lm === 'string' ? lm : String(JSON.stringify(lm));
    out.push('last_message_type=' + typeof lm);
    out.push('last_message_len=' + ms.length);
    out.push('last_message_json=' + JSON.stringify(ms.length > 6000 ? ms.slice(0, 6000) + '...(cut)' : ms));
  }
  return out;
}

function transcriptLines(path) {
  var out = ['parser=jxa'];
  var s = $.NSString.stringWithContentsOfFileEncodingError(path, $.NSUTF8StringEncoding, null);
  if (s.isNil()) { out.push('(transcript unreadable: ' + path + ')'); return out; }
  var lines = s.js.split('\n');
  var rows = [];
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    var has = NEEDLES.filter(function (n) { return line.indexOf(n) >= 0; });
    if (!has.length) continue;
    var o = {};
    try { o = JSON.parse(line); } catch (e) { o = {}; }
    // Bookkeeping records repeat the prompt or bundle a whole request, and say nothing about order.
    if (o.type === 'last-prompt' || o.type === 'api-request-blob') continue;
    var sub = (o.attachment && o.attachment.type) || o.subtype || '';
    var row = 'line ' + (i + 1) + ' type=' + one(o.type) + (sub ? ' sub=' + one(sub) : '') +
      ' ts=' + one(o.timestamp) + (o.isMeta ? ' meta' : '') + ' len=' + line.length + ' has=' + has.join('|');
    // An excerpt only of the probe's own records: a user record that is the typed probe
    // command or its expansion, and a hook attachment that carries a probe marker. Never of a
    // record that bundles other context, such as an API request.
    var body = null;
    if (o.type === 'user' && o.message && (line.indexOf('cowork-hooks-probe-body') >= 0 || line.indexOf('<command-name>/cowork-local-hooks:') >= 0)) body = o.message.content;
    if (o.type === 'attachment' && o.attachment && /^hook_/.test(String(o.attachment.type)) &&
        (line.indexOf('PROBE-CTX-') >= 0 || line.indexOf('PROBE-SYS-') >= 0)) body = o.attachment;
    if (body !== null && line.length < 20000) {
      var ex = JSON.stringify(body === undefined ? '' : body);
      row += '\n      excerpt=' + (ex.length > 1500 ? ex.slice(0, 1500) + '...(cut at 1500 of ' + ex.length + ')' : ex);
    }
    rows.push(row);
  }
  if (rows.length > 40) { out.push('(' + (rows.length - 40) + ' earlier matching records left out)'); rows = rows.slice(-40); }
  return out.concat(rows.length ? rows : ['(no record in the transcript mentions the probe)']);
}

function run(argv) {
  var mode = argv[0] || 'hook';
  if (mode === 'transcript') return transcriptLines(argv[1] || '').join('\n');
  var d = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
  var str = $.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding);
  var text = str.isNil() ? '' : str.js;
  return hookLines(text, argv[1] === 'message').join('\n');
}
