'use strict';
const http = require('http');

const HOST = process.env.VS_YAPI_HOST || '127.0.0.1';
const PORT = parseInt(process.env.VS_YAPI_PORT || '3000', 10);
const ADMIN_EMAIL = 'admin@admin.com';
const ADMIN_PASSWORD = 'ymfe.org';

function request(method, path, opts) {
  opts = opts || {};
  return new Promise((resolve, reject) => {
    const headers = {};
    let payload = null;
    if (opts.json !== undefined) {
      payload = Buffer.from(JSON.stringify(opts.json));
      headers['Content-Type'] = 'application/json';
      headers['Content-Length'] = payload.length;
    }
    if (opts.cookie) headers.Cookie = opts.cookie;
    const req = http.request({ host: HOST, port: PORT, method, path, headers, timeout: 30000 }, res => {
      const chunks = [];
      res.on('data', c => chunks.push(c));
      res.on('end', () => {
        const body = Buffer.concat(chunks).toString('utf8');
        let json = null;
        try {
          json = JSON.parse(body);
        } catch (e) {}
        resolve({ status: res.statusCode, headers: res.headers, body, json });
      });
    });
    req.on('timeout', () => req.destroy(new Error('timeout ' + method + ' ' + path)));
    req.on('error', reject);
    if (payload) req.write(payload);
    req.end();
  });
}

async function login(email, password) {
  const res = await request('POST', '/api/user/login', {
    json: { email: email || ADMIN_EMAIL, password: password || ADMIN_PASSWORD }
  });
  if (!res.json || res.json.errcode !== 0) return null;
  const cookie = (res.headers['set-cookie'] || []).map(c => c.split(';')[0]).join('; ');
  return { cookie, uid: res.json.data.uid };
}

function cookieOf(res) {
  return (res.headers['set-cookie'] || []).map(c => c.split(';')[0]).join('; ');
}

function fail(msg) {
  console.log('error: ' + msg);
  process.exit(1);
}

module.exports = { request, login, cookieOf, fail };
