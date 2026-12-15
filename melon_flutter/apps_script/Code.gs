/**
 * Melon Segmenter upload relay (Google Apps Script web app).
 *
 * Deploy as: Execute as "Me", Who has access "Anyone".
 * Every request must carry a Google ID token issued for CLIENT_ID. The script
 * verifies it, then writes the files into FOLDER_ID (owned by the script owner),
 * so uploads from any Google account land in one folder.
 */
const FOLDER_ID = '1kFoFrUduNlDQ6rhdu-YZgDt0ApvTP-WA';
const CLIENT_ID = '742595593039-vb78tud004lfu27sc1vl9urghs86ujat.apps.googleusercontent.com';
const LOG_NAME = 'density_log.csv';
const LOG_HEADER = 'capture_index,date,polarity,node_count,pruned_edge_count,roi_area_px,branch_density,length_density,' +
  'data_fraction_of_roi,stroke_width_px,d_eq,mean_l,mean_a,mean_b,hst,uploader_email';
const MAX_FILES = 8;

function doGet() {
  return out_({ ok: true, service: 'melon-upload' });
}

function doPost(e) {
  try {
    const req = JSON.parse(e.postData.contents);
    const email = verify_(req.idToken);

    if (!/^\d{2}_\d{2}_\d{4}$/.test(req.dateFolder || '')) throw new Error('bad dateFolder');
    if (!req.files || !req.files.length || req.files.length > MAX_FILES) throw new Error('bad files');
    // One CSV row per polarity (light, dark); a single legacy `row` is still accepted.
    const rows = req.rows || (req.row ? [req.row] : []);
    if (!rows.length || rows.length > 4) throw new Error('bad rows');
    rows.forEach(function (r) { if (!r || r.length !== 15) throw new Error('bad row'); });

    const root = DriveApp.getFolderById(FOLDER_ID);
    const dateFolder = getOrCreateFolder_(root, req.dateFolder);
    req.files.forEach(function (f) {
      const name = String(f.name).replace(/[\\\/]/g, '_').slice(0, 120);
      const mime = ['image/png', 'application/json'].indexOf(f.mime) >= 0 ? f.mime : 'application/octet-stream';
      dateFolder.createFile(Utilities.newBlob(Utilities.base64Decode(f.dataBase64), mime, name));
    });
    appendLog_(root, rows.map(function (r) { return r.concat([email]); }));
    return out_({ ok: true });
  } catch (err) {
    return out_({ ok: false, error: String(err && err.message || err) });
  }
}

function verify_(idToken) {
  if (!idToken) throw new Error('auth: missing token');
  const r = UrlFetchApp.fetch('https://oauth2.googleapis.com/tokeninfo?id_token=' + encodeURIComponent(idToken),
    { muteHttpExceptions: true });
  if (r.getResponseCode() !== 200) throw new Error('auth: invalid or expired token');
  const t = JSON.parse(r.getContentText());
  if (t.aud !== CLIENT_ID) throw new Error('auth: wrong audience');
  if (String(t.email_verified) !== 'true' || !t.email) throw new Error('auth: email not verified');
  if (Number(t.exp) * 1000 < Date.now()) throw new Error('auth: expired token');
  return t.email;
}

function getOrCreateFolder_(parent, name) {
  const it = parent.getFoldersByName(name);
  return it.hasNext() ? it.next() : parent.createFolder(name);
}

function csv_(v) {
  let s = String(v);
  if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; // block spreadsheet formula injection
  return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
}

function appendLog_(root, rowsValues) {
  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    const row = rowsValues.map(function (values) { return values.map(csv_).join(',') + '\n'; }).join('');
    const it = root.getFilesByName(LOG_NAME);
    if (it.hasNext()) {
      const file = it.next();
      file.setContent(file.getBlob().getDataAsString() + row);
    } else {
      root.createFile(LOG_NAME, LOG_HEADER + '\n' + row, 'text/csv');
    }
  } finally {
    lock.releaseLock();
  }
}

function out_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
