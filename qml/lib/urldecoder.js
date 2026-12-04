.pragma library

// Decode a standard otpauth:// URL
// otpauth://totp/user@host.com?secret=JBSWY3DPEHPK3PXP&digits=6&period=30
function decode(url) {
  if (url.search(/^otpauth:\/\/[th]otp\/.*?.*/i) != -1) {
    var ret = {"type": "", "title": "", "secret": "", "counter": "", "digits": "", "period": "", "algorithm": "SHA1"};
    ret.type = url.slice(10,14).toUpperCase();
    var qpos = url.indexOf("?");
    ret.title = decodeURIComponent(url.slice(15, qpos));
    var params = url.slice(qpos+1, url.length).split("&");

    for (var i = 0; i < params.length; ++i) {
      var tmp = params[i].split("=");
      var key = tmp[0].toLowerCase();
      var val = tmp.length > 1 ? decodeURIComponent(tmp[1]) : "";
      if (key == "secret") ret.secret = val.replace(/[\s=]/g, "");
      if (key == "counter") ret.counter = val;
      if (key == "digits") ret.digits = val;
      if (key == "period") ret.period = val;
      if (key == "algorithm") ret.algorithm = val.toUpperCase();
    }

    return ret;
  }
}

// Check if a URL is a Google Authenticator export (otpauth-migration://offline?data=...)
function isMigration(url) {
  return url.search(/^otpauth-migration:\/\//i) != -1;
}

// Decode a Google Authenticator export URL.
// Returns {tokens: [...], skipped: [...], batchSize: n, batchIndex: i} or null if the URL is invalid.
// Each token has the same fields as the result of decode(). Tokens that SailOTP can't
// handle (algorithms other than SHA1) are put into skipped with their title.
function decodeMigration(url) {
  if (!isMigration(url)) return null;

  var m = url.match(/[?&]data=([^&]*)/);
  if (!m) return null;

  var bytes;
  try {
    // Some scanners leave "+" unescaped, decodeURIComponent keeps it as is
    bytes = base64Decode(decodeURIComponent(m[1]).replace(/ /g, "+"));
  } catch (e) {
    return null;
  }
  if (bytes === null) return null;

  var payload;
  try {
    payload = parseProto(bytes, 0, bytes.length);
  } catch (e) {
    console.log("Invalid migration payload: " + e);
    return null;
  }

  var result = {"tokens": [], "skipped": [],
    "batchSize": protoInt(payload, 3, 1), "batchIndex": protoInt(payload, 4, 0),
    "batchId": protoInt(payload, 5, 0)};
  var entries = payload[1] || [];

  for (var i = 0; i < entries.length; i++) {
    var p;
    try {
      p = parseProto(entries[i], 0, entries[i].length);
    } catch (e) {
      console.log("Invalid migration entry: " + e);
      continue;
    }

    var secret = p[1] ? base32Encode(p[1][0]) : "";
    var name = p[2] ? utf8Decode(p[2][0]) : "";
    var issuer = p[3] ? utf8Decode(p[3][0]) : "";
    var algo = protoInt(p, 4, 1);   // 0 = unspecified, 1 = SHA1, 2 = SHA256, 3 = SHA512, 4 = MD5
    var digits = protoInt(p, 5, 1); // 0 = unspecified, 1 = six, 2 = eight
    var type = protoInt(p, 6, 2);   // 0 = unspecified, 1 = HOTP, 2 = TOTP
    var counter = protoInt(p, 7, 0);

    var title = name;
    if (issuer !== "" && name.indexOf(issuer) !== 0) {
      title = name !== "" ? issuer + ":" + name : issuer;
    }

    var algoNames = ["SHA1", "SHA1", "SHA256", "SHA512", "MD5"];
    var token = {
      "type": type == 1 ? "HOTP" : "TOTP",
      "title": title,
      "secret": secret,
      "counter": type == 1 ? String(counter) : "",
      "digits": digits == 2 ? "8" : "6",
      "period": "30",
      "algorithm": algoNames[algo] || "UNKNOWN"
    };

    if (token.algorithm != "SHA1" || secret === "" || title === "") {
      result.skipped.push(token);
    } else {
      result.tokens.push(token);
    }
  }

  return result;
}

// --- Helpers ---

// Read the first varint value of a field from a parsed message, with a default
function protoInt(msg, field, def) {
  return (msg[field] && msg[field].length > 0 && typeof msg[field][0] === "number") ? msg[field][0] : def;
}

// Minimal protobuf parser: returns {fieldNumber: [values]}.
// Varints are returned as numbers, length-delimited fields as byte arrays.
function parseProto(bytes, start, end) {
  var msg = {};
  var pos = start;

  function readVarint() {
    var result = 0, mul = 1, b;
    do {
      if (pos >= end) throw "Truncated varint";
      b = bytes[pos++];
      result += (b & 0x7f) * mul;
      mul *= 128;
    } while (b & 0x80);
    return result;
  }

  while (pos < end) {
    var key = readVarint();
    var field = Math.floor(key / 8);
    var wire = key & 7;
    var value;

    if (wire === 0) {
      value = readVarint();
    } else if (wire === 2) {
      var len = readVarint();
      if (pos + len > end) throw "Truncated field";
      value = bytes.slice(pos, pos + len);
      pos += len;
    } else if (wire === 1) {
      pos += 8; continue;
    } else if (wire === 5) {
      pos += 4; continue;
    } else {
      throw "Unsupported wire type " + wire;
    }

    if (!msg[field]) msg[field] = [];
    msg[field].push(value);
  }

  return msg;
}

function base64Decode(str) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  str = str.replace(/[\s=]/g, "").replace(/-/g, "+").replace(/_/g, "/");
  var out = [];
  var buf = 0, bits = 0;

  for (var i = 0; i < str.length; i++) {
    var v = chars.indexOf(str.charAt(i));
    if (v < 0) return null;
    buf = (buf << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((buf >> bits) & 0xff);
    }
  }

  return out;
}

function base32Encode(bytes) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  var out = "";
  var buf = 0, bits = 0;

  for (var i = 0; i < bytes.length; i++) {
    buf = ((buf << 8) | bytes[i]) & 0xffff;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out += chars.charAt((buf >> bits) & 31);
    }
  }
  if (bits > 0) out += chars.charAt((buf << (5 - bits)) & 31);

  return out;
}

function utf8Decode(bytes) {
  var s = "";
  for (var i = 0; i < bytes.length; i++) {
    s += "%" + (bytes[i] < 16 ? "0" : "") + bytes[i].toString(16);
  }
  try {
    return decodeURIComponent(s);
  } catch (e) {
    return String.fromCharCode.apply(null, bytes);
  }
}
