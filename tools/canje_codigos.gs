/**
 * NeonPlayer: single-use Premium codes, backed by a Google Sheet.
 *
 * Sheet layout (first tab):  A = code   B = device that used it   C = date
 * To free a code (e.g. a friend reinstalled): clear its cells in B and C.
 *
 * Paste into Extensions > Apps Script of the sheet and deploy as a Web App
 * (Execute as: Me. Who has access: Anyone).
 */
function doGet(e) {
  const lock = LockService.getScriptLock();
  lock.waitLock(20000); // one activation at a time, so a code can't be used twice
  try {
    const code = norm_(e.parameter.code);
    const device = String(e.parameter.device || '').slice(0, 64);
    if (!code || !device) return out_({ ok: false, reason: 'invalid' });

    const sheet = SpreadsheetApp.getActiveSpreadsheet().getSheets()[0];
    const rows = sheet.getDataRange().getValues();
    for (let i = 0; i < rows.length; i++) {
      if (norm_(rows[i][0]) !== code) continue;
      const usedBy = String(rows[i][1] || '');
      if (usedBy && usedBy !== device) return out_({ ok: false, reason: 'used' });
      if (!usedBy) sheet.getRange(i + 1, 2, 1, 2).setValues([[device, new Date()]]);
      return out_({ ok: true });
    }
    return out_({ ok: false, reason: 'invalid' });
  } finally {
    lock.releaseLock();
  }
}

function norm_(v) {
  return String(v || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
}

function out_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
