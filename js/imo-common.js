// イモ日報（imo.html の入力画面 / imo_reports.html の一覧・Excel出力）共通の定義と計算（2026-12-20追加）
//
// imo_reports は 1日・イモの種類（kind）ごとに1件。data の形：
//   {
//     sign,                                        サイン（社員リストの呼び名）
//     materials: [{ type, count, kg? }],           使用原料（入れ物×個数。鉄コン・フレコンは重さを直接入力）
//     timeRows: [{ start, end, people }],          時間と人数
//     produced: [{ kind, pack, caseKg, count, kg? }], 出来高。kind＝通常／やり直し、pack＝'case'（caseKg kg入り×ケース。caseKg がない古いデータは15kg）／'half'（半端：重さを直接入力）
//     todayCondition,                              きょうのようす
//   }

// イモの種類（カードの並び順）。増やすときはここに足す
const IMO_KINDS = [
  { kind: 'じゃがいも', icon: '🥔' },
  { kind: 'さつまいも', icon: '🍠' },
  { kind: 'さといも',   icon: '🟤' },
];

// ── 使用原料の入れ物（玉ねぎ日報と同じ） ──
// 重さ = 個数 × 1個の重さ（自動）。鉄コン・フレコンは既定重量がないため重さ(kg)を毎回直接入力
const IMO_PACKAGES = ['DB(20kg)', 'DB(10kg)', 'DB(5kg)', 'コンテナ(20kg)', 'ネット(20kg)', 'ネット(10kg)', '鉄コン', 'フレコン'];
const IMO_MANUAL_WEIGHT_PACKAGES = ['鉄コン', 'フレコン'];
const IMO_PACKAGE_UNIT_KG = { 'DB(20kg)': 20, 'DB(10kg)': 10, 'DB(5kg)': 5, 'コンテナ(20kg)': 20, 'ネット(20kg)': 20, 'ネット(10kg)': 10 };

// ── 出来高 ──
const IMO_CASE_KG = 15;                     // 1ケースの重さの初期値（行ごとに変えられる。2026-12-22〜）
const IMO_CASE_KG_CHOICES = [15, 10, 5];   // 「何kg入り」のすぐ選べる候補
const IMO_PRODUCED_KINDS = ['通常', 'やり直し'];

// ── 加工日報の作物（2026-12-22〜。イモ日報と同じ画面を ?crop= で切り替えて使う） ──
// 入力：imo.html?crop=ninjin、レポート：imo_reports.html?crop=ninjin（crop がなければイモ）
// テーブルは作物ごとに別（中身の形はどれも同じ）。種類（kinds）は玉ねぎ日報の出荷先カードに当たる分け方
const NIPPO_CROPS = {
  imo:    { title: 'イモ日報',     icon: '🍠', table: 'imo_reports',    kinds: IMO_KINDS,
            titles: { id: 'Laporan Ubi', km: 'របាយការណ៍ដំឡូង' } },
  ninjin: { title: 'ニンジン日報', icon: '🥕', table: 'ninjin_reports', kinds: [{ kind: '福井', icon: '🥕' }, { kind: '石川', icon: '🥕' }],  // 2026-12-24〜 産地で分ける
            titles: { id: 'Laporan Wortel', km: 'របាយការណ៍ការ៉ុត' } },
  kuri:   { title: '栗日報',       icon: '🌰', table: 'kuri_reports',   kinds: [{ kind: '栗', icon: '🌰' }],
            titles: { id: 'Laporan Kastanye', km: 'របាយការណ៍គ្រាប់ចេសណាត់' } },
};
const NIPPO_CROP_KEY = (() => {
  const k = new URLSearchParams(location.search).get('crop');
  return NIPPO_CROPS[k] ? k : 'imo';
})();
const NIPPO = NIPPO_CROPS[NIPPO_CROP_KEY];

// 作業効率（使用原料kg / 人時）の目標（種類ごと）。まだ決まっていない種類は null（目標なしで数字だけ出す）
const IMO_EFFICIENCY_TARGETS = { 'じゃがいも': null, 'さつまいも': null, 'さといも': null, 'にんじん': null, '福井': null, '石川': null, '栗': null };

function imoRoundKg(kg) {
  return Math.round(kg * 10) / 10;
}

// 入れ物1行の重さ(kg)。分からない場合（鉄コン・フレコンの重さが未入力）は null
function imoMaterialKg(m) {
  if (IMO_MANUAL_WEIGHT_PACKAGES.includes(m.type)) {
    return m.kg === '' || m.kg == null ? null : parseFloat(m.kg);
  }
  const unit = IMO_PACKAGE_UNIT_KG[m.type];
  return unit == null ? null : (parseInt(m.count, 10) || 0) * unit;
}

// 戻り値：{ kg, missingWeight }
function calcImoUsedKg(materials) {
  let kg = 0;
  let missingWeight = false;
  (materials ?? []).forEach(m => {
    const w = imoMaterialKg(m);
    if (w == null || isNaN(w)) { missingWeight = true; return; }
    kg += w;
  });
  return { kg: imoRoundKg(kg), missingWeight };
}

// 出来高1行の重さ(kg)
function imoProducedRowKg(r) {
  if (r.pack === 'half') return r.kg === '' || r.kg == null ? null : parseFloat(r.kg);
  return (parseInt(r.count, 10) || 0) * imoCaseKg(r);
}

// ケース1つの重さ(kg)。入っていない古いデータは15kg
function imoCaseKg(r) {
  const v = parseFloat(r.caseKg);
  return v > 0 ? v : IMO_CASE_KG;
}

// 出来高1行の書き方（例：15kg×20、半端 7.5kg）
function imoProducedRowText(r) {
  return r.pack === 'half' ? `半端 ${r.kg}kg` : `${imoCaseKg(r)}kg×${r.count}`;
}

// 戻り値：{ total, usual, redo, usualCases, missingWeight }
function calcImoProducedKg(produced) {
  let total = 0, usual = 0, redo = 0, usualCases = 0;
  let missingWeight = false;
  (produced ?? []).forEach(r => {
    const w = imoProducedRowKg(r);
    if (w == null || isNaN(w)) { missingWeight = true; return; }
    total += w;
    if (r.kind === 'やり直し') redo += w;
    else {
      usual += w;
      if (r.pack !== 'half') usualCases += parseInt(r.count, 10) || 0;
    }
  });
  return { total: imoRoundKg(total), usual: imoRoundKg(usual), redo: imoRoundKg(redo), usualCases, missingWeight };
}

function imoTimeToMinutes(v) {
  const [h, m] = String(v).split(':').map(Number);
  return h * 60 + m;
}

function calcImoPersonHours(timeRows) {
  let total = 0;
  (timeRows ?? []).forEach(r => {
    if (!r.start || !r.end || !r.people) return;
    const hours = (imoTimeToMinutes(r.end) - imoTimeToMinutes(r.start)) / 60;
    const people = parseFloat(r.people) || 0;
    if (hours > 0 && people > 0) total += hours * people;
  });
  return Math.round(total * 100) / 100;
}

// のべ人数（時間帯ごとの人数の最大）
function calcImoMaxPeople(timeRows) {
  return (timeRows ?? []).reduce((m, r) => Math.max(m, parseFloat(r.people) || 0), 0);
}

// 作業効率と歩留まり。人時か原料が0なら効率は null
//   作業効率(kg/人時) = 使用原料kg / 人時（玉ねぎ日報のベスト中国・日本と同じ考え方）
//   歩留まり(%) = 出来高（通常）kg / 使用原料kg
function calcImoEfficiency(kind, data) {
  const personHours = calcImoPersonHours(data?.timeRows);
  const used = calcImoUsedKg(data?.materials).kg;
  const produced = calcImoProducedKg(data?.produced);
  const efficiency = personHours > 0 && used > 0 ? used / personHours : null;
  const yieldPct = used > 0 && produced.usual > 0 ? (produced.usual / used) * 100 : null;
  const target = IMO_EFFICIENCY_TARGETS[kind] ?? null;
  return {
    kind, personHours, used, produced, efficiency, yieldPct, target,
    achieved: efficiency != null && target != null ? efficiency >= target : null,
  };
}

// 入力済みか（入力状況の一覧用）
function imoFilled(data) {
  if (!data) return false;
  return !!(data.sign || (data.materials ?? []).length || (data.produced ?? []).length
    || (data.timeRows ?? []).some(r => r.start || r.end || r.people));
}

function imoAddDaysIso(dateStr, days) {
  const d = new Date(`${dateStr}T00:00:00`);
  d.setDate(d.getDate() + days);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

function imoTodayIso() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

function imoFormatDateJa(dateStr) {
  const d = new Date(`${dateStr}T00:00:00`);
  return `${d.getMonth() + 1}/${d.getDate()}（${['日', '月', '火', '水', '木', '金', '土'][d.getDay()]}）`;
}

function imoEsc(s) {
  return String(s ?? '').replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]));
}
