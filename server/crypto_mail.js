'use strict';

const crypto = require('crypto');
const tls = require('tls');

function hashPassword(password) {
    const salt = crypto.randomBytes(16).toString('hex');
    const derived = crypto.scryptSync(String(password), salt, 64).toString('hex');
    return `${salt}:${derived}`;
}

function verifyPassword(password, storedHash) {
    if (typeof storedHash !== 'string' || !storedHash.includes(':')) {
        return false;
    }
    const [salt, keyHex] = storedHash.split(':');
    if (!salt || !keyHex) return false;

    try {
        const keyBuf = Buffer.from(keyHex, 'hex');
        const derivedBuf = crypto.scryptSync(String(password), salt, keyBuf.length);
        if (keyBuf.length !== derivedBuf.length) return false;
        return crypto.timingSafeEqual(keyBuf, derivedBuf);
    } catch {
        return false;
    }
}

function hashOtp(code, accountId) {
    return crypto
        .createHash('sha256')
        .update(`${String(accountId)}:${String(code)}`)
        .digest('hex');
}

function hashToken(token) {
    return crypto
        .createHash('sha256')
        .update(`ez_auth_hw:${String(token)}`)
        .digest('hex');
}

function generateOtp(length = 6) {
    const len = Math.max(4, Math.min(10, Number(length) || 6));
    let out = '';
    for (let i = 0; i < len; i++) {
        out += crypto.randomInt(0, 10).toString();
    }
    return out;
}

function isSmtpConfigured() {
    const user = (GetConvar('ez_auth:smtp_user', '') || '').trim();
    const pass = (GetConvar('ez_auth:smtp_pass', '') || '').replace(/\s+/g, '');
    return Boolean(user && pass);
}

function escapeHtml(str) {
    return String(str)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;');
}

function buildEmailHtml(serverName, username, code, purpose) {
    const isReset = purpose === 'reset';
    const title = isReset ? 'Password Reset Code' : 'Verify Your Gmail Account';
    const subtitle = isReset
        ? 'Use the verification code below to reset your password.'
        : 'Welcome! Enter the 6-digit code below inside FiveM to verify your Gmail and unlock character selection.';

    return `<!DOCTYPE html>
<html>
<head><meta charset="utf-8"></head>
<body style="margin:0;padding:24px;background:#0b0f19;font-family:Segoe UI,Arial,sans-serif;color:#e5e7eb;">
  <div style="max-width:520px;margin:0 auto;background:linear-gradient(145deg,#131b2e,#0f172a);border:1px solid rgba(56,189,248,0.28);border-radius:16px;padding:32px;box-shadow:0 20px 50px rgba(0,0,0,0.5);">
    <div style="font-size:12px;letter-spacing:2.5px;color:#38bdf8;font-weight:700;text-transform:uppercase;margin-bottom:8px;">${escapeHtml(serverName)}</div>
    <h1 style="margin:0 0 12px;font-size:22px;color:#ffffff;">${title}</h1>
    <p style="margin:0 0 22px;font-size:14px;line-height:1.6;color:#94a3b8;">Hello <strong style="color:#f8fafc;">${escapeHtml(username)}</strong>,<br>${subtitle}</p>
    <div style="text-align:center;margin:24px 0;padding:18px;border-radius:12px;background:rgba(15,23,42,0.85);border:1px solid rgba(56,189,248,0.35);">
      <span style="font-size:34px;font-weight:800;letter-spacing:10px;color:#38bdf8;font-family:Consolas,monospace;">${escapeHtml(code)}</span>
    </div>
    <p style="margin:18px 0 0;font-size:12px;color:#64748b;line-height:1.5;">This code expires in <strong>10 minutes</strong>. If you did not request this, you can safely ignore this email.</p>
  </div>
</body>
</html>`;
}

function encodeMimeHeader(str) {
    return `=?UTF-8?B?${Buffer.from(str, 'utf8').toString('base64')}?=`;
}

function sendViaGmailSmtp({ user, pass, fromName, to, subject, text, html }, cb) {
    const host = (GetConvar('ez_auth:smtp_host', 'smtp.gmail.com') || 'smtp.gmail.com').trim();
    const port = Number(GetConvar('ez_auth:smtp_port', '465')) || 465;

    let done = false;
    const finish = (ok, err) => {
        if (done) return;
        done = true;
        try { socket.destroy(); } catch {}
        cb(ok, err || null);
    };

    const socket = tls.connect({
        host,
        port,
        servername: host,
        rejectUnauthorized: true,
    });

    socket.setTimeout(15000, () => finish(false, 'SMTP connection timed out'));

    let buffer = '';
    let step = 0;
    let currentCode = null;
    let currentLines = [];

    const boundary = `ezauth_${crypto.randomBytes(8).toString('hex')}`;
    const messageId = `<${crypto.randomBytes(12).toString('hex')}@gmail.com>`;
    const dateStr = new Date().toUTCString();

    const safeFromName = fromName.replace(/[\r\n"]/g, '');
    const safeTo = to.replace(/[\r\n]/g, '');

    const rawBody = [
        `From: "${safeFromName}" <${user}>`,
        `To: <${safeTo}>`,
        `Subject: ${encodeMimeHeader(subject)}`,
        `Date: ${dateStr}`,
        `Message-ID: ${messageId}`,
        'MIME-Version: 1.0',
        `Content-Type: multipart/alternative; boundary="${boundary}"`,
        '',
        `--${boundary}`,
        'Content-Type: text/plain; charset="UTF-8"',
        'Content-Transfer-Encoding: base64',
        '',
        Buffer.from(text, 'utf8').toString('base64').replace(/(.{76})/g, '$1\r\n'),
        `--${boundary}`,
        'Content-Type: text/html; charset="UTF-8"',
        'Content-Transfer-Encoding: base64',
        '',
        Buffer.from(html, 'utf8').toString('base64').replace(/(.{76})/g, '$1\r\n'),
        `--${boundary}--`,
        '',
        '.',
    ].join('\r\n');

    function writeLine(line) {
        socket.write(`${line}\r\n`);
    }

    function handleResponse(code, lines) {
        const msg = lines.join(' ');
        switch (step) {
            case 0: // greeting
                if (code !== 220) return finish(false, `SMTP greeting failed: ${msg}`);
                step = 1;
                return writeLine('EHLO ezauth.local');
            case 1: // EHLO
                if (code !== 250) return finish(false, `EHLO failed: ${msg}`);
                step = 2;
                return writeLine('AUTH LOGIN');
            case 2: // username prompt
                if (code !== 334) return finish(false, `AUTH LOGIN rejected: ${msg}`);
                step = 3;
                return writeLine(Buffer.from(user, 'utf8').toString('base64'));
            case 3: // password prompt
                if (code !== 334) return finish(false, `SMTP username rejected: ${msg}`);
                step = 4;
                return writeLine(Buffer.from(pass, 'utf8').toString('base64'));
            case 4: // auth result
                if (code !== 235) return finish(false, `SMTP authentication failed (check Gmail App Password): ${msg}`);
                step = 5;
                return writeLine(`MAIL FROM:<${user}>`);
            case 5: // MAIL FROM
                if (code !== 250) return finish(false, `MAIL FROM failed: ${msg}`);
                step = 6;
                return writeLine(`RCPT TO:<${safeTo}>`);
            case 6: // RCPT TO
                if (code !== 250 && code !== 251) return finish(false, `RCPT TO failed: ${msg}`);
                step = 7;
                return writeLine('DATA');
            case 7: // DATA ready
                if (code !== 354) return finish(false, `DATA command failed: ${msg}`);
                step = 8;
                return socket.write(`${rawBody}\r\n`);
            case 8: // message accepted
                if (code !== 250) return finish(false, `Message rejected: ${msg}`);
                step = 9;
                writeLine('QUIT');
                return finish(true, null);
            default:
                return finish(true, null);
        }
    }

    socket.on('data', (chunk) => {
        buffer += chunk.toString('utf8');
        let idx;
        while ((idx = buffer.indexOf('\r\n')) !== -1) {
            const line = buffer.slice(0, idx);
            buffer = buffer.slice(idx + 2);
            if (!line) continue;

            const match = /^(\d{3})([ -])(.*)$/.exec(line);
            if (!match) continue;

            currentCode = Number(match[1]);
            currentLines.push(match[3]);

            if (match[2] === ' ') {
                const code = currentCode;
                const lines = currentLines;
                currentCode = null;
                currentLines = [];
                handleResponse(code, lines);
            }
        }
    });

    socket.on('error', (err) => {
        finish(false, err && err.message ? err.message : 'SMTP socket error');
    });
}

function sendOtpEmail(toEmail, username, code, purpose, serverName, cb) {
    const user = (GetConvar('ez_auth:smtp_user', '') || '').trim();
    const pass = (GetConvar('ez_auth:smtp_pass', '') || '').replace(/\s+/g, '');
    const fromName = (GetConvar('ez_auth:smtp_from_name', serverName || 'FiveM Server') || 'FiveM Server').trim();

    if (!user || !pass) {
        if (typeof cb === 'function') cb(false, 'SMTP_NOT_CONFIGURED');
        return;
    }

    const brand = serverName || fromName;
    const isReset = purpose === 'reset';
    const subject = isReset
        ? `[${brand}] Password Reset Code: ${code}`
        : `[${brand}] Your Gmail Verification Code: ${code}`;

    const text = isReset
        ? `Hello ${username},\n\nYour password reset code is: ${code}\nThis code expires in 10 minutes.`
        : `Hello ${username},\n\nYour Gmail verification code is: ${code}\nEnter this code in FiveM to verify your account. It expires in 10 minutes.`;

    const html = buildEmailHtml(brand, username, code, purpose);

    sendViaGmailSmtp(
        { user, pass, fromName, to: toEmail, subject, text, html },
        (ok, err) => {
            if (typeof cb === 'function') cb(ok, err);
        }
    );
}

if (typeof global !== 'undefined' && typeof global.exports === 'function') {
    global.exports('hashPassword', hashPassword);
    global.exports('verifyPassword', verifyPassword);
    global.exports('hashOtp', hashOtp);
    global.exports('hashToken', hashToken);
    global.exports('generateOtp', generateOtp);
    global.exports('isSmtpConfigured', isSmtpConfigured);
    global.exports('sendOtpEmail', sendOtpEmail);
}

if (typeof module !== 'undefined' && module.exports) {
    module.exports = {
        hashPassword,
        verifyPassword,
        hashOtp,
        hashToken,
        generateOtp,
    };
}
