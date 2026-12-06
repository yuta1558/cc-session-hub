import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { ArmedButton, AwakeMode } from '../types'

// スリープ防止のモード。off → 応答中だけ（auto）→ 常時（always）→ off の順で切り替わる。
// 実体は caffeinate のプロセス（Claude Code に -w で結びつけるので、閉じれば自動で止まる）
const awakeMode = atom({ plugin: 'quick-buttons', key: 'awakeMode' } as const, 'auto')
// クリアと compact は押し間違いが痛いので、3 秒以内の 2 回押しで実行する
// 1 回押されて確認待ちのボタン（null ならどれも待っていない）
const armedButton = atom({ plugin: 'quick-buttons', key: 'armed' } as const, null)
const CONFIRM_MS = 3000
// 応答が終わったら音と通知で知らせるか
const notifyOn = atom({ plugin: 'quick-buttons', key: 'notify' } as const, false)
const NOTIFY_SOUND = '/System/Library/Sounds/Glass.aiff'
// 作業フォルダを開く既定のターミナル（CC_TERMINAL_APP で上書き可能）
const DEFAULT_TERMINAL_APP = 'Ghostty'

const AWAKE_NEXT: Record<AwakeMode, AwakeMode> = { off: 'auto', auto: 'always', always: 'off' }
const AWAKE_LABEL: Record<AwakeMode, string> = { off: '☕オフ', auto: '☕応答中', always: '☕常時' }
const AWAKE_TOAST: Record<AwakeMode, string> = {
  off: 'スリープ防止: オフ',
  auto: 'スリープ防止: 応答中だけ（Claude が動いているあいだだけ自動でオン）',
  always: 'スリープ防止: 常時（Claude Code を閉じると自動で切れます）',
}

// ---- スリープ防止 -------------------------------------------------------

async function claudePid($: EngineInterface): Promise<string | undefined> {
  const env = await $.process.hookEnv()
  return env.CLAUDE_PID
}

function pattern(pid: string): string {
  return `caffeinate -dims -w ${pid}$`
}

async function isAwake($: EngineInterface, pid: string): Promise<boolean> {
  const got = await $.process.run(['pgrep', '-f', pattern(pid)])
  return got.exitCode === 0
}

// caffeinate を動かす／止める。すでにその状態なら何もしない。
async function setAwake($: EngineInterface, want: boolean): Promise<boolean> {
  const pid = await claudePid($)
  if (pid === undefined) return false
  const running = await isAwake($, pid)
  if (running === want) return true

  if (!want) {
    await $.process.run(['pkill', '-f', pattern(pid)])
    return true
  }
  // 切り離して起動する（mod の再読み込みや /clear では止まらない）
  await $.process.run([
    '/bin/sh',
    '-c',
    `nohup /usr/bin/caffeinate -dims -w ${pid} </dev/null >/dev/null 2>&1 &`,
  ])
  await $.clock.sleep(300)
  return isAwake($, pid)
}

async function cycleAwake($: EngineInterface): Promise<void> {
  const mode = AWAKE_NEXT[await read($, awakeMode)]
  await update($, awakeMode, () => mode)
  // 応答中だけのときは、ボタンを押した時点（＝待機中）では止めておく
  const ok = await setAwake($, mode === 'always')
  $.ui.toast(ok ? AWAKE_TOAST[mode] : 'スリープ防止: caffeinate を操作できませんでした')
}

// ---- 2 回押しのボタン ---------------------------------------------------

// 2 回目の押下なら true。1 回目なら確認待ちにして false（3 秒で戻る）
async function armed($: EngineInterface, button: ArmedButton): Promise<boolean> {
  if ((await read($, armedButton)) === button) {
    await update($, armedButton, () => null)
    return true
  }
  await update($, armedButton, () => button)
  $.clock.after(CONFIRM_MS, () => {
    void update($, armedButton, now => (now === button ? null : now))
  })
  return false
}

async function pressClear($: EngineInterface): Promise<void> {
  if (await armed($, 'clear')) await $.command.run({ command: 'clear' })
}

async function pressCompact($: EngineInterface): Promise<void> {
  if (!(await armed($, 'compact'))) return
  try {
    const { skip } = await $.session.compact({})
    if (skip !== undefined) $.ui.toast(`圧縮: 実行されませんでした（${skip}）`)
  } catch {
    $.ui.toast('圧縮: 応答中は実行できません。終わってから押してください')
  }
}

// ---- 完了通知 -----------------------------------------------------------

async function toggleNotify($: EngineInterface): Promise<void> {
  const next = !(await read($, notifyOn))
  await update($, notifyOn, () => next)
  $.ui.toast(next ? '完了通知: オン（応答が終わると音と通知で知らせます）' : '完了通知: オフ')
}

function formatDuration(ms: number): string {
  const sec = Math.round(ms / 1000)
  if (sec < 60) return `${sec}秒`
  const min = Math.floor(sec / 60)
  if (min < 60) return `${min}分${sec % 60}秒`
  return `${Math.floor(min / 60)}時間${min % 60}分`
}

// 音は afplay、通知は Claude Code の通知経路、だめなら macOS の通知センター。
async function announce($: EngineInterface, text: string): Promise<void> {
  void $.process.run(['afplay', NOTIFY_SOUND]).catch(() => undefined)
  let sent = false
  try {
    sent = (await $.ui.notify(text, { title: 'Claude Code' })).isSent
  } catch {
    sent = false
  }
  if (!sent) {
    const safe = text.replace(/["\\]/g, ' ')
    await $.process
      .run(['osascript', '-e', `display notification "${safe}" with title "Claude Code"`])
      .catch(() => undefined)
  }
}

// ---- 開く・コピー・確認 -------------------------------------------------

async function openInFinder($: EngineInterface): Promise<void> {
  const dir = await $.session.cwd()
  const got = await $.process.run(['open', dir])
  $.ui.toast(got.exitCode === 0 ? `Finder: ${dir}` : `Finder で開けませんでした: ${got.stderr.trim()}`)
}

async function openInTerminal($: EngineInterface): Promise<void> {
  const dir = await $.session.cwd()
  const envApp = (await $.env.get('CC_TERMINAL_APP'))?.trim()
  const terminalApp = envApp && envApp !== '' ? envApp : DEFAULT_TERMINAL_APP
  const got = await $.process.run(['open', '-a', terminalApp, dir])
  $.ui.toast(got.exitCode === 0 ? `${terminalApp}: ${dir}` : `${terminalApp} で開けませんでした: ${got.stderr.trim()}`)
}

// メモリのフォルダ。プロファイル（CLAUDE_CONFIG_DIR）とプロジェクトに合わせて決める。
// プロジェクトのフォルダが無ければ、ホームディレクトリのメモリ（例: -Users-alice）を開く。
async function openMemory($: EngineInterface): Promise<void> {
  const home = await $.env.get('HOME')
  if (home === undefined) {
    $.ui.toast('メモリ: ホームフォルダが取れませんでした')
    return
  }
  const config = (await $.env.get('CLAUDE_CONFIG_DIR')) ?? `${home}/.claude`
  const slug = (path: string) => path.replace(/[^A-Za-z0-9]/g, '-')
  const candidates = [`${config}/projects/${slug(await $.session.root())}/memory`, `${config}/projects/${slug(home)}/memory`]

  for (const dir of candidates) {
    const got = await $.process.run(['open', dir])
    if (got.exitCode === 0) {
      $.ui.toast(`メモリ: ${dir}`)
      return
    }
  }
  $.ui.toast(`メモリのフォルダが見つかりませんでした: ${candidates[0]}`)
}

// 直前の Claude の返事をクリップボードへ
async function copyLastAnswer($: EngineInterface): Promise<void> {
  const messages = await $.session.messages()
  const last = [...messages].reverse().find(m => m.role === 'assistant' && m.text.trim() !== '')
  if (last === undefined) {
    $.ui.toast('コピー: まだ返事がありません')
    return
  }
  const { isCopied } = await $.ui.copy({ text: last.text })
  $.ui.toast(isCopied ? `コピー: 直前の返事（${last.text.length}文字）` : 'コピー: クリップボードに入れられませんでした')
}

// ブランチ名と変更ファイル数
async function showGitStatus($: EngineInterface): Promise<void> {
  const dir = await $.session.cwd()
  const status = await $.process.run(['git', '-C', dir, 'status', '--porcelain=v1', '--branch'])
  if (status.exitCode !== 0) {
    $.ui.toast('git: ここは git リポジトリではありません')
    return
  }
  const lines = status.stdout.split('\n').filter(l => l !== '')
  const head = (lines[0] ?? '').replace(/^## /, '')
  const files = lines.slice(1)
  const untracked = files.filter(l => l.startsWith('??')).length
  const changed = files.length - untracked
  const summary =
    files.length === 0 ? '変更なし' : `変更 ${changed}件${untracked > 0 ? `・未追跡 ${untracked}件` : ''}`
  $.ui.toast(`git: ${head}｜${summary}`, { timeoutMs: 6000 })
}

// 最新のスクリーンショットのパスをプロンプトのカーソル位置に入れる
async function insertScreenshot($: EngineInterface): Promise<void> {
  const script = [
    'dir=$(defaults read com.apple.screencapture location 2>/dev/null)',
    '[ -d "$dir" ] || dir="$HOME/Desktop"',
    'ls -t "$dir" 2>/dev/null | grep -iE "^(Screenshot|スクリーンショット|Screen Shot)" | head -1 | sed "s|^|$dir/|"',
  ].join('\n')
  const got = await $.process.run(['/bin/sh', '-c', script])
  const path = got.stdout.trim()
  if (got.exitCode !== 0 || path === '') {
    $.ui.toast('スクショ: 見つかりませんでした')
    return
  }
  const { isFilled } = await $.prompt.fill({ text: `"${path}" `, mode: 'insert' })
  if (!isFilled) {
    const copied = await $.ui.copy({ text: path })
    $.ui.toast(copied.isCopied ? `スクショ: パスをコピーしました（${path}）` : `スクショ: ${path}`)
  }
}

// ---- 登録 ---------------------------------------------------------------

export const register: Register = on => {
  // 起動・再読み込みのとき、caffeinate をモードに合わせる（待機中なので「応答中だけ」は止める）
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    await setAwake($, (await read($, awakeMode)) === 'always')
    await update($, armedButton, () => null)

    return started
  })

  // 応答中だけスリープ防止: メインの応答が始まったらオン
  on('turn.start', async ($, e, next) => {
    if (e.agentId === undefined && (await read($, awakeMode)) === 'auto') {
      void setAwake($, true).catch(() => undefined)
    }

    return next(e)
  })

  // 応答が終わったら: 応答中だけのスリープ防止を止め、完了通知を出す
  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId !== undefined) return result

    if ((await read($, awakeMode)) === 'auto') await setAwake($, false).catch(() => false)
    if (!e.isAborted && (await read($, notifyOn))) {
      const took = formatDuration(e.durationMs)
      await announce($, e.reason === 'answer' ? `応答が終わりました（${took}）` : `応答が止まりました（${e.reason}・${took}）`)
    }

    return result
  })

  // プロンプトの下の行にボタンを足す（git-account のボタンの右に並ぶ）
  on('ui.render', { component: 'PromptHint' }, async ($, e, next) => {
    const { Box, Button, Text } = $.ui.resolve(e)
    const mode = await read($, awakeMode)
    const waiting = await read($, armedButton)
    const notifying = await read($, notifyOn)
    const gap = () => <Text> </Text>

    return (
      <Box flexDirection="row">
        {await next(e)}
        {gap()}
        <Button key="qb-git" label="状態" onPress={() => showGitStatus($)} />
        {gap()}
        <Button key="qb-shot" label="スクショ" onPress={() => insertScreenshot($)} />
        {gap()}
        <Button key="qb-copy" label="コピー" onPress={() => copyLastAnswer($)} />
        {gap()}
        <Button
          key="qb-notify"
          label={notifying ? '🔔通知' : '通知'}
          variant={notifying ? 'primary' : undefined}
          onPress={() => toggleNotify($)}
        />
        {gap()}
        <Button key="qb-compact" label={waiting === 'compact' ? 'もう一度' : '圧縮'} onPress={() => pressCompact($)} />
        {gap()}
        <Button
          key="qb-awake"
          label={AWAKE_LABEL[mode]}
          variant={mode === 'always' ? 'primary' : undefined}
          onPress={() => cycleAwake($)}
        />
        {gap()}
        <Button key="qb-clear" label={waiting === 'clear' ? 'もう一度' : 'クリア'} onPress={() => pressClear($)} />
        {gap()}
        <Button key="qb-finder" label="Finder" onPress={() => openInFinder($)} />
        {gap()}
        <Button key="qb-term" label="端末" onPress={() => openInTerminal($)} />
        {gap()}
        <Button key="qb-memory" label="メモリ" onPress={() => openMemory($)} />
      </Box>
    )
  })
}
