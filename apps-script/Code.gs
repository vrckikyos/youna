/**
 * YOUNA 홈페이지 - '유나에게 가르쳐 주세요' 저장 + '유나의 답장' (구글 Apps Script)
 *
 * '유나세상배우기' 구글 시트 → 확장 프로그램 → Apps Script 에 이 코드 전체를 붙여 넣으세요.
 * 처음 한 번: 위쪽에서 함수 'setup' 을 골라 ▶ 실행 → 실행 로그에 나오는 비밀번호를
 *            GitHub 저장소 Secret 'YOUNA_SCRIPT_SECRET' 에 넣으세요 (채팅에 보내지 마세요).
 * 그다음: 배포 → 새 배포 → 유형 '웹 앱', 실행 사용자 '나', 액세스 권한 '모든 사용자' → 배포
 *
 * 시트 칸: 시각 | 닉네임 | 분류 | 내용 | 유나 답글 | 공개 | 답글 시각 | 상태
 *  - 상태: 대기(아직 답글 없음) / 답글 완료 / 부적절(AI가 답하지 않은 글)
 *  - '공개'에 체크된 글만 홈페이지 '유나의 답장'에 보여요. 답글은 직접 고쳐도 돼요.
 */
var AUTO_PUBLISH = false;   // true 로 바꾸면 AI 답글이 확인 없이 바로 홈페이지에 올라가요
var SHEET_NAME = '시트1';   // 팬 글이 쌓이는 탭 이름 (새 탭을 만들지 않고 여기에 씀)
var HEADERS = ['시각', '닉네임', '분류', '내용', '유나 답글', '공개', '답글 시각', '상태'];
var TYPES = ['인간 상식', '사투리', '유행어', '여행지 추천'];

function setup() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  ss.setSpreadsheetTimeZone('Asia/Seoul');
  var sh = ss.getSheetByName(SHEET_NAME) || ss.insertSheet(SHEET_NAME);
  sh.getRange(1, 1, 1, HEADERS.length).setValues([HEADERS]).setFontWeight('bold');
  sh.setFrozenRows(1);
  sh.setColumnWidth(4, 360); sh.setColumnWidth(5, 360);
  var props = PropertiesService.getScriptProperties();
  var secret = props.getProperty('SECRET');
  if (!secret) {
    secret = Utilities.getUuid().replace(/-/g, '') + Utilities.getUuid().replace(/-/g, '');
    props.setProperty('SECRET', secret);
  }
  Logger.log('GitHub Secret YOUNA_SCRIPT_SECRET 에 넣을 값: ' + secret);
}

function sheet_() {
  var sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(SHEET_NAME);
  if (!sh) { setup(); sh = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(SHEET_NAME); }
  return sh;
}
function json_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
function now_() { return Utilities.formatDate(new Date(), 'Asia/Seoul', 'yyyy-MM-dd HH:mm:ss'); }
function keyOk_(k) {
  var s = PropertiesService.getScriptProperties().getProperty('SECRET');
  return !!s && k === s;
}
function clean_(v, max) { return String(v == null ? '' : v).replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '').trim().slice(0, max); }
function cell_(v) { v = String(v); return /^[=+\-@]/.test(v) ? "'" + v : v; } // 시트 수식으로 실행되지 않게

function doGet(e) {
  var p = (e && e.parameter) || {};
  var sh = sheet_();
  var last = sh.getLastRow();
  var rows = last > 1 ? sh.getRange(2, 1, last - 1, HEADERS.length).getValues() : [];

  // 홈페이지 '유나의 답장': 공개 체크 + 답글 있는 글만
  if (p.action === 'replies') {
    var out = [];
    for (var i = rows.length - 1; i >= 0 && out.length < 60; i--) {
      var r = rows[i];
      if (r[5] === true && String(r[4]).trim()) {
        out.push({ name: String(r[1]) || '익명', type: String(r[2]), text: String(r[3]), reply: String(r[4]),
                   date: r[6] instanceof Date ? Utilities.formatDate(r[6], 'Asia/Seoul', 'yyyy-MM-dd') : String(r[6]).slice(0, 10) });
      }
    }
    return json_({ replies: out });
  }

  // GitHub Actions 전용: 답글을 기다리는 글 (비밀번호 필요)
  if (p.action === 'pending') {
    if (!keyOk_(p.key)) return json_({ error: 'forbidden' });
    var list = [];
    for (var j = 0; j < rows.length && list.length < 40; j++) {
      if (String(rows[j][7]) === '대기' && !String(rows[j][4]).trim()) {
        list.push({ row: j + 2, name: String(rows[j][1]), type: String(rows[j][2]), text: String(rows[j][3]) });
      }
    }
    return json_({ pending: list });
  }
  return json_({ ok: true });
}

function doPost(e) {
  var body = {};
  try { body = JSON.parse(e.postData.contents); } catch (err) { return json_({ error: 'bad json' }); }
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var sh = sheet_();
    // GitHub Actions 가 AI 답글을 적을 때 (비밀번호 필요)
    if (body.action === 'reply') {
      if (!keyOk_(body.key)) return json_({ error: 'forbidden' });
      var n = 0;
      (body.replies || []).forEach(function (r) {
        var row = Number(r.row);
        if (!(row >= 2 && row <= sh.getLastRow())) return;
        var cur = sh.getRange(row, 5, 1, 4).getValues()[0];
        if (String(cur[0]).trim() || String(cur[3]) !== '대기') return; // 이미 답한 글은 건드리지 않음
        if (r.ok) {
          sh.getRange(row, 5, 1, 4).setValues([[cell_(clean_(r.reply, 600)), AUTO_PUBLISH, now_(), '답글 완료']]);
          sh.getRange(row, 6).insertCheckboxes();
          if (AUTO_PUBLISH) sh.getRange(row, 6).check();
        } else {
          sh.getRange(row, 8).setValue('부적절');
        }
        n++;
      });
      return json_({ ok: true, updated: n });
    }
    // 홈페이지에서 시청자가 보낸 글
    var text = clean_(body.text, 500);
    if (!text) return json_({ error: 'empty' });
    var name = clean_(body.name, 30) || '익명';
    var type = TYPES.indexOf(body.type) >= 0 ? body.type : TYPES[0];
    sh.appendRow([now_(), cell_(name), type, cell_(text), '', '', '', '대기']);
    return json_({ ok: true });
  } finally {
    lock.releaseLock();
  }
}
