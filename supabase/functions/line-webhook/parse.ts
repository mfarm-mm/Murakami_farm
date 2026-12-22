// LINEで送られた作業の報告を読み取る（2026-12-22追加）
// 決まった書き方（テンプレ）だけを読む。読めない言葉は「unknown」として、書き方の案内を返す。
//
//   登録：     「登録 合言葉 名前」                        → register
//   スタート： 「8:30 こかぶ 収穫 スタート」「草取り 開始」 → start（時刻を省略したら送った時刻）
//   おわり：   「12:00 おわり」「こかぶ 収穫 おわり」       → end
//   取り消し： 「取り消し」                                → undo（直前の記録を取り消す）
//   使い方：   「使い方」「?」                             → help
//
// インドネシア語（mulai / selesai / batal / bantuan / daftar）と
// クメール語（ចាប់ផ្តើម / រួច / លុប / ជំនួយ / ចុះឈ្មោះ）、英語でも同じように送れる。

export type Parsed =
  | { type: 'register'; key: string; name: string }
  | { type: 'start' | 'end'; time: string | null; people: number | null; text: string }
  | { type: 'undo' }
  | { type: 'help' }
  | { type: 'unknown' }

const WORDS = {
  register: ['登録', 'とうろく', 'daftar', 'register', 'ចុះឈ្មោះ'],
  start: ['スタート', 'すたーと', '開始', 'かいし', 'はじめ', '始め', '始まり', 'mulai', 'start', 'ចាប់ផ្តើម'],
  end: ['おわり', '終わり', '終り', 'おわった', '終わった', '終了', '完了', 'しゅうりょう', 'かんりょう', 'selesai', 'finish', 'end', 'done', 'រួចរាល់', 'រួច', 'ចប់'],
  undo: ['取り消し', '取消し', '取消', 'とりけし', 'まちがい', '間違い', 'batal', 'cancel', 'undo', 'លុប'],
  help: ['使い方', 'つかいかた', 'ヘルプ', 'help', 'bantuan', 'ជំនួយ', '?', '？'],
}

export function normalize(text: string): string {
  return text.normalize('NFKC').replace(/[、,。!！]/g, ' ').replace(/[\u3000\s]+/g, ' ').trim()
}

// 時刻：8:30 / 830 / 8時30分 / 8時半 / 8時 / 13.00
export function extractTime(text: string): { time: string | null; rest: string } {
  const patterns: [RegExp, (m: RegExpMatchArray) => [number, number]][] = [
    [/(?:^|\s)(\d{1,2})時半(?=\s|$)/, m => [Number(m[1]), 30]],
    [/(?:^|\s)(\d{1,2})時(?:(\d{1,2})分?)?(?=\s|$)/, m => [Number(m[1]), Number(m[2] ?? 0)]],
    [/(?:^|\s)(\d{1,2})[:.](\d{2})(?=\s|$)/, m => [Number(m[1]), Number(m[2])]],
    [/(?:^|\s)(\d{3,4})(?=\s|$)/, m => [Math.floor(Number(m[1]) / 100), Number(m[1]) % 100]],
  ]
  for (const [re, toHm] of patterns) {
    const m = text.match(re)
    if (!m) continue
    const [h, min] = toHm(m)
    if (h > 23 || min > 59) continue
    const time = `${String(h).padStart(2, '0')}:${String(min).padStart(2, '0')}`
    return { time, rest: (text.slice(0, m.index) + ' ' + text.slice((m.index ?? 0) + m[0].length)).replace(/\s+/g, ' ').trim() }
  }
  return { time: null, rest: text }
}

// 人数：5人 / 5名 / 5 orang / 5នាក់
function extractPeople(text: string): { people: number | null; rest: string } {
  const m = text.match(/(\d{1,3})\s*(人|名|orang|នាក់)/)
  if (!m) return { people: null, rest: text }
  return { people: Number(m[1]), rest: (text.slice(0, m.index) + ' ' + text.slice((m.index ?? 0) + m[0].length)).replace(/\s+/g, ' ').trim() }
}

function findWord(text: string, words: string[]): string | null {
  const lower = text.toLowerCase()
  // 長い言葉から先に探す（「おわった」を「おわり」より先に）
  for (const w of [...words].sort((a, b) => b.length - a.length)) {
    const i = lower.lastIndexOf(w.toLowerCase())
    if (i !== -1) return text.slice(i, i + w.length)
  }
  return null
}

function removeWord(text: string, word: string): string {
  const i = text.toLowerCase().lastIndexOf(word.toLowerCase())
  return (text.slice(0, i) + ' ' + text.slice(i + word.length)).replace(/\s+/g, ' ').trim()
}

export function parseMessage(raw: string): Parsed {
  const text = normalize(raw)
  if (!text) return { type: 'unknown' }

  // 登録 合言葉 名前（名前に空白が入ってもよい）
  const reg = WORDS.register.find(w => text.toLowerCase().startsWith(w.toLowerCase()))
  if (reg) {
    const parts = text.slice(reg.length).trim().split(' ')
    if (parts.length >= 2) return { type: 'register', key: parts[0], name: parts.slice(1).join(' ') }
    return { type: 'help' }
  }

  if (WORDS.help.some(w => text.toLowerCase() === w.toLowerCase())) return { type: 'help' }
  if (findWord(text, WORDS.undo) && text.length <= 12) return { type: 'undo' }

  const endWord = findWord(text, WORDS.end)
  const startWord = findWord(text, WORDS.start)
  // 両方あるときは、うしろに書いた方（「おわり、次の作業スタート」は start）
  let type: 'start' | 'end' | null = null
  let word = ''
  if (startWord && endWord) {
    const si = text.toLowerCase().lastIndexOf(startWord.toLowerCase())
    const ei = text.toLowerCase().lastIndexOf(endWord.toLowerCase())
    ;[type, word] = si > ei ? ['start', startWord] : ['end', endWord]
  } else if (startWord) [type, word] = ['start', startWord]
  else if (endWord) [type, word] = ['end', endWord]
  if (!type) return { type: 'unknown' }

  let rest = removeWord(text, word)
  // 「おわり 10:00 大根 スタート」のように前の作業の「おわり」も書いてあるときは、その言葉を外す（前の作業は自動で終わる）
  if (type === 'start' && endWord) rest = removeWord(rest, endWord)
  const t = extractTime(rest)
  rest = t.rest
  const p = extractPeople(rest)
  rest = p.rest.replace(/^[、,。.\-–ー:]+|[、,。.\-–ー:]+$/g, '').trim()
  return { type, time: t.time, people: p.people, text: rest }
}

// 作物と作業を、日報の選択肢（作物・作業の一覧）から探す。見つからない作業は書いたまま使う
export function matchCropTask(
  text: string,
  crops: { name: string }[],
  tasks: { crop: string; name: string }[],
): { crop: string; task: string } {
  const t = normalize(text)
  const crop = [...crops].sort((a, b) => b.name.length - a.name.length).find(c => t.includes(c.name))?.name ?? null
  const rest = crop ? normalize(t.replace(crop, ' ')) : t
  const candidates = tasks.filter(x => !crop || x.crop === crop).sort((a, b) => b.name.length - a.name.length)
  const task = candidates.find(x => rest.includes(x.name) || x.name.includes(rest) && rest.length >= 2)
  return {
    crop: crop ?? task?.crop ?? 'その他',
    task: task?.name ?? (rest || '作業'),
  }
}
