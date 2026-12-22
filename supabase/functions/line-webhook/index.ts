// LINE公式アカウントからのWebhook。
//
// 1) 友だち追加（follow）：使い方を返事する。
//    ※ 2026-12-22 までは、友だち追加した人を全員「管理者向け通知（押し忘れ・注文リクエスト）」の宛先に
//      登録していた。スタッフも友だち追加するようになるため、通知の宛先には
//      「管理者通知 合言葉」と送った人だけを登録するように変えた（登録済みの宛先はそのまま）。
// 2) メッセージ：スタッフの作業の報告を読み取って記録する（2026-12-22追加。読み取りは parse.ts）
//      登録 合言葉 名前 → line_staff_links に結びつける（合言葉は現場QRと同じ staff_qr_keys.key）
//      ◯◯ スタート      → line_work_sessions に「作業中」を作る（前の作業が残っていれば、その時刻で終わりにする）
//                         今日の作業タスク（tasks）に同じ作業があれば、task_starts にも開始を記録
//      おわり           → 作業中を閉じて daily_work_entries（作業日報）に1行登録。タスクなら task_completions も
//      取り消し         → 直前の記録を取り消す
//    返事は reply API（無料プランの月200通の上限に数えない）。言語はスタッフの区分（インドネシア・カンボジア）で決める。
import { createClient } from 'npm:@supabase/supabase-js@2'
import { matchCropTask, parseMessage } from './parse.ts'

const LINE_CHANNEL_SECRET = Deno.env.get('LINE_CHANNEL_SECRET')!
const LINE_CHANNEL_ACCESS_TOKEN = Deno.env.get('LINE_CHANNEL_ACCESS_TOKEN')!

const supabase = createClient(
  Deno.env.get('SUPABASE_URL')!,
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
)

async function isValidSignature(body: string, signature: string | null): Promise<boolean> {
  if (!signature) return false
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(LINE_CHANNEL_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  const mac = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(body))
  const expected = btoa(String.fromCharCode(...new Uint8Array(mac)))
  return expected === signature
}

async function reply(replyToken: string, text: string) {
  const res = await fetch('https://api.line.me/v2/bot/message/reply', {
    method: 'POST',
    headers: { Authorization: `Bearer ${LINE_CHANNEL_ACCESS_TOKEN}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ replyToken, messages: [{ type: 'text', text: text.slice(0, 4900) }] }),
  })
  if (!res.ok) console.error('LINE reply failed', res.status, await res.text())
}

// ── 日本時間の今日と今の時刻 ──
function nowJst(): { date: string; time: string } {
  const d = new Date(Date.now() + 9 * 60 * 60 * 1000)
  return { date: d.toISOString().slice(0, 10), time: d.toISOString().slice(11, 16) }
}

// ── 返事の言葉（その人の言語 ＋ 日本語） ──
type Lang = 'ja' | 'id' | 'km'
const MSG: Record<string, Record<Lang, string>> = {
  help: {
    ja: '📝 作業の記録のしかた\n・始めるとき：「8:30 こかぶ 収穫 スタート」\n・終わったとき：「12:00 おわり」\n・次の作業に変わるとき：「13:00 草取り スタート」（前の作業は自動で終わります）\n・まちがえたとき：「取り消し」\n※ 時刻を書かないと、送った時刻で記録します',
    id: '📝 Cara mencatat kerja\n・Mulai: "8:30 こかぶ 収穫 mulai"\n・Selesai: "12:00 selesai"\n・Ganti kerja: "13:00 草取り mulai" (kerja sebelumnya selesai otomatis)\n・Salah: "batal"\n※ Tanpa jam, dicatat jam kirim',
    km: '📝 របៀបកត់ត្រាការងារ\n・ចាប់ផ្តើម៖ "8:30 こかぶ 収穫 ចាប់ផ្តើម"\n・រួច៖ "12:00 រួច"\n・ប្តូរការងារ៖ "13:00 草取り ចាប់ផ្តើម"\n・ខុស៖ "លុប"\n※ បើគ្មានម៉ោង កត់ត្រាម៉ោងផ្ញើ',
  },
  welcome: {
    ja: '友だち追加ありがとうございます。\n作業を記録するには、まず現場に貼ってある「LINE登録」のQRコードを読み取って、自分の名前を送ってください。',
    id: 'Terima kasih sudah menambahkan teman.\nUntuk mencatat kerja, scan QR "LINE登録" di lapangan dan kirim nama Anda.',
    km: 'អរគុណសម្រាប់ការបន្ថែមមិត្ត។\nដើម្បីកត់ត្រាការងារ សូមស្កេន QR "LINE登録" នៅកន្លែងធ្វើការ ហើយផ្ញើឈ្មោះរបស់អ្នក។',
  },
  needRegister: {
    ja: 'まだ登録されていません。現場の「LINE登録」のQRコードを読み取って、自分の名前を送ってください。',
    id: 'Belum terdaftar. Scan QR "LINE登録" di lapangan dan kirim nama Anda.',
    km: 'មិនទាន់ចុះឈ្មោះ។ សូមស្កេន QR "LINE登録" ហើយផ្ញើឈ្មោះរបស់អ្នក។',
  },
  badKey: { ja: '合言葉がちがいます。QRコードから送り直してください。', id: 'Kata sandi salah. Kirim ulang dari QR.', km: 'ពាក្យសម្ងាត់ខុស។ សូមផ្ញើម្តងទៀតពី QR។' },
  unknownName: { ja: '名前が社員リストに見つかりません。リストの呼び名で送ってください：', id: 'Nama tidak ditemukan. Kirim nama sesuai daftar:', km: 'រកឈ្មោះមិនឃើញ។ សូមផ្ញើឈ្មោះតាមបញ្ជី៖' },
  registered: { ja: '登録しました：', id: 'Terdaftar: ', km: 'បានចុះឈ្មោះ៖ ' },
  started: { ja: '▶ 記録しました', id: '▶ Tercatat', km: '▶ បានកត់ត្រា' },
  ended: { ja: '✅ おつかれさまでした。作業日報に記録しました', id: '✅ Terima kasih. Sudah dicatat di laporan kerja', km: '✅ អរគុណ។ បានកត់ត្រាក្នុងរបាយការណ៍' },
  noOpen: { ja: '「スタート」した作業が見つかりません。始めた時刻をつけて「8:30 ◯◯ スタート」と送ってから、「おわり」を送ってください。', id: 'Tidak ada kerja yang dimulai. Kirim "8:30 ... mulai" dulu.', km: 'រកមិនឃើញការងារដែលបានចាប់ផ្តើម។ សូមផ្ញើ "8:30 ... ចាប់ផ្តើម" ជាមុន។' },
  badTime: { ja: '終わりの時刻が、始めた時刻より前になっています。時刻を確かめて送り直してください。', id: 'Jam selesai lebih awal dari jam mulai. Periksa jamnya.', km: 'ម៉ោងបញ្ចប់មុនម៉ោងចាប់ផ្តើម។ សូមពិនិត្យម៉ោង។' },
  undone: { ja: '↩ 取り消しました：', id: '↩ Dibatalkan: ', km: '↩ បានលុប៖ ' },
  nothingToUndo: { ja: '取り消せる記録がありません。', id: 'Tidak ada yang bisa dibatalkan.', km: 'គ្មានអ្វីត្រូវលុប។' },
  notUnderstood: { ja: 'うまく読み取れませんでした。', id: 'Tidak bisa dibaca.', km: 'អានមិនបាន។' },
  error: { ja: '記録できませんでした。もう一度送るか、事務所に知らせてください。', id: 'Gagal mencatat. Coba lagi atau beri tahu kantor.', km: 'កត់ត្រាមិនបាន។ សូមព្យាយាមម្តងទៀត ឬប្រាប់ការិយាល័យ។' },
  adminRegistered: { ja: '管理者向けの通知（押し忘れ・注文リクエスト）の宛先に登録しました。', id: '', km: '' },
}
function msg(key: string, lang: Lang, extra = ''): string {
  const ja = MSG[key].ja + extra
  if (lang === 'ja' || !MSG[key][lang]) return ja
  return `${MSG[key][lang]}${extra}\n―――\n${ja}`
}
function langFromCategory(category: string | null): Lang {
  if (category === 'インドネシア') return 'id'
  if (category === 'カンボジア') return 'km'
  return 'ja'
}

async function staffKey(): Promise<string | null> {
  const { data } = await supabase.from('staff_qr_keys').select('key').eq('id', 1).maybeSingle()
  return data?.key ?? null
}

async function logRow(row: Record<string, unknown>) {
  const { error } = await supabase.from('line_work_log').insert(row)
  if (error) console.error('log failed', error)
}

const toMin = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3, 5))

// 作業中を閉じて作業日報に1行入れる。タスクに当たっていれば完了も記録する
async function closeSession(s: Record<string, any>, endTime: string) {
  const { data: entry, error } = await supabase.from('daily_work_entries').insert({
    work_date: s.work_date, staff_id: s.staff_id, staff_name: s.staff_name,
    crop: s.crop, task_name: s.task_name, start_time: s.start_time, end_time: endTime, created_by: null,
  }).select('id').single()
  if (error) throw error
  let completionId: string | null = null
  if (s.task_id) {
    const { data: done } = await supabase.from('task_completions').select('id').eq('task_id', s.task_id).maybeSingle()
    if (!done) {
      const { data: task } = await supabase.from('tasks').select('scheduled_start').eq('id', s.task_id).maybeSingle()
      const duration = task ? toMin(endTime) - toMin(String(task.scheduled_start).slice(0, 5)) : null
      const { data: c } = await supabase.from('task_completions').insert({
        task_id: s.task_id, completed_by: null, completed_at: new Date().toISOString(),
        duration_minutes: duration, note: `LINE：${s.staff_name}`,
      }).select('id').single()
      completionId = c?.id ?? null
    }
  }
  await supabase.from('line_work_sessions').update({
    status: 'closed', end_time: endTime, entry_id: entry.id, updated_at: new Date().toISOString(),
  }).eq('id', s.id)
  return { entryId: entry.id as string, completionId }
}

async function handleMessage(userId: string, text: string, replyToken: string) {
  const parsed = parseMessage(text)
  const { data: link } = await supabase.from('line_staff_links').select('*').eq('line_user_id', userId).maybeSingle()
  const lang: Lang = (link?.lang as Lang) ?? 'ja'
  const base = { line_user_id: userId, staff_name: link?.staff_name ?? null, message: text }

  // 管理者向け通知の宛先に登録（従来の友だち追加での自動登録の代わり）
  const adminMatch = text.normalize('NFKC').trim().match(/^管理者通知\s+(\S+)$/)
  if (adminMatch) {
    if (adminMatch[1] !== (await staffKey())) { await reply(replyToken, msg('badKey', 'ja')); return }
    await supabase.from('line_recipients').upsert({ label: 'admin_alert', line_user_id: userId, updated_at: new Date().toISOString() })
    await reply(replyToken, MSG.adminRegistered.ja)
    await logRow({ ...base, action: 'register', reply: MSG.adminRegistered.ja })
    return
  }

  if (parsed.type === 'register') {
    if (parsed.key !== (await staffKey())) { await reply(replyToken, msg('badKey', lang)); return }
    const { data: staff } = await supabase.from('kintai_staff').select('id, name, category').eq('active', true)
    const norm = (s: string) => s.normalize('NFKC').replace(/\s/g, '').toLowerCase()
    const hit = (staff ?? []).find(s => norm(s.name) === norm(parsed.name))
    if (!hit) {
      const names = (staff ?? []).map(s => s.name).join('、')
      await reply(replyToken, msg('unknownName', lang, `\n${names}`))
      return
    }
    const l = langFromCategory(hit.category)
    await supabase.from('line_staff_links').upsert({
      line_user_id: userId, staff_id: hit.id, staff_name: hit.name, lang: l, updated_at: new Date().toISOString(),
    })
    const r = `${msg('registered', l, hit.name)}\n\n${msg('help', l)}`
    await reply(replyToken, r)
    await logRow({ ...base, staff_name: hit.name, action: 'register', reply: r })
    return
  }

  if (parsed.type === 'help') { await reply(replyToken, msg('help', lang)); return }
  if (!link) { await reply(replyToken, msg('needRegister', 'ja') + '\n―――\n' + MSG.needRegister.id + '\n' + MSG.needRegister.km); return }

  const now = nowJst()

  if (parsed.type === 'start') {
    const time = parsed.time ?? now.time
    const [{ data: crops }, { data: taskOpts }] = await Promise.all([
      supabase.from('nippo_crops').select('id, name'),
      supabase.from('nippo_tasks').select('name, crop_id'),
    ])
    const cropName = Object.fromEntries((crops ?? []).map(c => [c.id, c.name]))
    const m = matchCropTask(parsed.text, crops ?? [], (taskOpts ?? []).map(t => ({ crop: cropName[t.crop_id], name: t.name })))
    // 前の作業が作業中のまま残っていれば、この開始時刻で終わりにする
    const { data: open } = await supabase.from('line_work_sessions').select('*')
      .eq('line_user_id', userId).eq('status', 'open').order('created_at', { ascending: false })
    let closedNote = ''
    for (const s of open ?? []) {
      if (s.work_date === now.date && toMin(time) > toMin(String(s.start_time).slice(0, 5))) {
        await closeSession(s, time)
        closedNote += `\n（${s.task_name} ${String(s.start_time).slice(0, 5)}〜${time} を日報に記録）`
      } else {
        await supabase.from('line_work_sessions').update({ status: 'cancelled', updated_at: new Date().toISOString() }).eq('id', s.id)
      }
    }
    // 今日の作業タスクに同じ作業があれば、タスクの開始も記録する
    const { data: todays } = await supabase.from('tasks').select('id, crop, task_name').eq('date', now.date)
    const task = (todays ?? []).find(t => t.task_name === m.task && (m.crop === 'その他' || t.crop === m.crop))
    let taskStartId: string | null = null
    if (task) {
      const { data: started } = await supabase.from('task_starts').select('id').eq('task_id', task.id).maybeSingle()
      if (!started) {
        const { data: ts } = await supabase.from('task_starts').insert({ task_id: task.id, started_by: null }).select('id').single()
        taskStartId = ts?.id ?? null
      }
    }
    const { data: session, error } = await supabase.from('line_work_sessions').insert({
      line_user_id: userId, staff_id: link.staff_id, staff_name: link.staff_name, work_date: now.date,
      crop: task?.crop ?? m.crop, task_name: m.task, task_id: task?.id ?? null, start_time: time,
    }).select('id').single()
    if (error) throw error
    const r = msg('started', lang, `：${link.staff_name} ${m.crop === 'その他' ? '' : m.crop + ' '}${m.task} ${time}〜${parsed.people ? ` ${parsed.people}人` : ''}`) + closedNote
    await reply(replyToken, r)
    await logRow({ ...base, action: 'start', session_id: session.id, task_start_id: taskStartId, reply: r })
    return
  }

  if (parsed.type === 'end') {
    const time = parsed.time ?? now.time
    const { data: open } = await supabase.from('line_work_sessions').select('*')
      .eq('line_user_id', userId).eq('status', 'open').eq('work_date', now.date).order('created_at', { ascending: false })
    let s = (open ?? [])[0]
    if (parsed.text && open?.length) s = open.find(x => parsed.text.includes(x.task_name) || x.task_name.includes(parsed.text)) ?? s
    if (!s) { await reply(replyToken, msg('noOpen', lang)); await logRow({ ...base, action: 'unknown', reply: 'noOpen' }); return }
    if (toMin(time) <= toMin(String(s.start_time).slice(0, 5))) { await reply(replyToken, msg('badTime', lang)); return }
    const { entryId, completionId } = await closeSession(s, time)
    const r = msg('ended', lang, `：${s.staff_name} ${s.crop === 'その他' ? '' : s.crop + ' '}${s.task_name} ${String(s.start_time).slice(0, 5)}〜${time}`)
    await reply(replyToken, r)
    await logRow({ ...base, action: 'end', session_id: s.id, entry_id: entryId, task_completion_id: completionId, reply: r })
    return
  }

  if (parsed.type === 'undo') {
    const { data: last } = await supabase.from('line_work_log').select('*')
      .eq('line_user_id', userId).in('action', ['start', 'end']).eq('undone', false)
      .order('created_at', { ascending: false }).limit(1).maybeSingle()
    if (!last) { await reply(replyToken, msg('nothingToUndo', lang)); return }
    if (last.action === 'start') {
      await supabase.from('line_work_sessions').update({ status: 'cancelled', updated_at: new Date().toISOString() }).eq('id', last.session_id)
      if (last.task_start_id) await supabase.from('task_starts').delete().eq('id', last.task_start_id)
    } else {
      if (last.entry_id) await supabase.from('daily_work_entries').delete().eq('id', last.entry_id)
      if (last.task_completion_id) await supabase.from('task_completions').delete().eq('id', last.task_completion_id)
      await supabase.from('line_work_sessions').update({ status: 'open', end_time: null, entry_id: null, updated_at: new Date().toISOString() }).eq('id', last.session_id)
    }
    await supabase.from('line_work_log').update({ undone: true }).eq('id', last.id)
    const r = msg('undone', lang, `「${last.message}」`)
    await reply(replyToken, r)
    await logRow({ ...base, action: 'undo', reply: r })
    return
  }

  const r = `${msg('notUnderstood', lang)}\n\n${msg('help', lang)}`
  await reply(replyToken, r)
  await logRow({ ...base, action: 'unknown', reply: r })
}

Deno.serve(async (req) => {
  const body = await req.text()
  const signature = req.headers.get('x-line-signature')

  if (!(await isValidSignature(body, signature))) {
    return new Response('invalid signature', { status: 401 })
  }

  const { events } = JSON.parse(body)

  for (const event of events ?? []) {
    const userId = event.source?.type === 'user' ? event.source.userId : null
    if (!userId) continue
    try {
      if (event.type === 'follow') {
        await reply(event.replyToken, `${MSG.welcome.ja}\n―――\n${MSG.welcome.id}\n―――\n${MSG.welcome.km}`)
      } else if (event.type === 'message' && event.message?.type === 'text') {
        await handleMessage(userId, event.message.text, event.replyToken)
      }
    } catch (err) {
      console.error(err)
      await logRow({ line_user_id: userId, message: event.message?.text ?? event.type, action: 'error', reply: String(err) })
      if (event.replyToken) await reply(event.replyToken, msg('error', 'ja'))
    }
  }

  return new Response('ok')
})
