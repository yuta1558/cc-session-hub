import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Account } from '../types'

interface AccountIdent {
  name: string
  email: string
}

interface AccountEntry {
  label: string
  login: string
  ident: AccountIdent | null
}

type AccountsConfig = Record<Account, AccountEntry>
type CommandAction = Account | 'off' | 'toggle' | 'reload'

interface LoadedAccounts {
  accounts: AccountsConfig | null
  configPath: string
  error: string | null
}

const DEFAULT_CONFIG_REL = '.config/cc-session-hub/accounts.json'
const PLACEHOLDER_LOGINS = new Set(['', 'your-work-github-id', 'your-personal-github-id'])

const WORDS: Record<string, CommandAction> = {
  corp: 'corp', c: 'corp', work: 'corp', 会社: 'corp', 仕事: 'corp',
  pers: 'pers', p: 'pers', personal: 'pers', 個人: 'pers',
  off: 'off', auto: 'off', default: 'off', 既定: 'off',
  toggle: 'toggle', 切替: 'toggle',
  reload: 'reload', 再読込: 'reload',
}

// ボタンを押すショートカットに借りているキー操作名。keybindings.json でこの名前にキーを割り当てる。
// （mod 専用の操作名は作れないため、既定のキーがなく差分パネル以外では何もしない操作を使っている）
const SHORTCUT_ACTION = 'app:toggleDiffNoiseFilter'

// このセッションで選んだアカウント。null なら何も切り替えていない（起動時のまま）。
const selected = atom({ plugin: 'git-account', key: 'account' } as const, null)

// セッション中のメモリキャッシュ（/git-account reload で再読み込み可能）
let cachedLoad: LoadedAccounts | null = null

async function resolveConfigPath($: EngineInterface): Promise<string> {
  const override = (await $.env.get('CC_GIT_ACCOUNTS_FILE'))?.trim()
  if (override) return override
  const home = (await $.env.get('HOME'))?.trim()
  return home ? `${home}/${DEFAULT_CONFIG_REL}` : ''
}

function parseAccountEntry(raw: unknown, fallbackLabel: string): AccountEntry | null {
  if (typeof raw !== 'object' || raw === null) return null
  const rec = raw as Record<string, unknown>
  if (typeof rec.login !== 'string') return null
  const label = typeof rec.label === 'string' && rec.label.trim() !== '' ? rec.label.trim() : fallbackLabel

  let ident: AccountIdent | null = null
  if (rec.ident !== null && rec.ident !== undefined) {
    if (typeof rec.ident !== 'object') return null
    const idRec = rec.ident as Record<string, unknown>
    if (typeof idRec.name !== 'string' || typeof idRec.email !== 'string') return null
    ident = { name: idRec.name, email: idRec.email }
  }

  return { label, login: rec.login.trim(), ident }
}

function isPlaceholderEntry(entry: AccountEntry): boolean {
  if (PLACEHOLDER_LOGINS.has(entry.login)) return true
  if (entry.ident !== null && entry.ident.email.includes('your-work-github-id')) return true
  return false
}

function hasPlaceholder(accounts: AccountsConfig): boolean {
  return isPlaceholderEntry(accounts.corp) || isPlaceholderEntry(accounts.pers)
}

function setupHint(configPath: string): string {
  const displayPath = configPath !== '' ? configPath : `~/.config/cc-session-hub/accounts.json`
  return `${displayPath} を編集して GitHub ID / メールを設定し、/git-account reload を実行してください`
}

async function loadAccounts($: EngineInterface, forceReload = false): Promise<LoadedAccounts> {
  if (!forceReload && cachedLoad !== null) return cachedLoad

  const configPath = await resolveConfigPath($)
  if (configPath === '') {
    cachedLoad = {
      accounts: null,
      configPath: '~/.config/cc-session-hub/accounts.json',
      error: 'HOME が取得できませんでした。$CC_GIT_ACCOUNTS_FILE を指定してください',
    }
    return cachedLoad
  }

  let rawStdout = ''
  try {
    const got = await $.process.run(['/bin/cat', configPath])
    if (got.exitCode !== 0) {
      cachedLoad = {
        accounts: null,
        configPath,
        error: `設定ファイルが見つかりません（${setupHint(configPath)}）`,
      }
      return cachedLoad
    }
    rawStdout = got.stdout
  } catch {
    cachedLoad = {
      accounts: null,
      configPath,
      error: `設定ファイルを読み込めませんでした（${setupHint(configPath)}）`,
    }
    return cachedLoad
  }

  try {
    const parsed: unknown = JSON.parse(rawStdout)
    if (typeof parsed !== 'object' || parsed === null) {
      cachedLoad = {
        accounts: null,
        configPath,
        error: `設定ファイルの形式が不正です（JSON オブジェクトが必要）: ${configPath}`,
      }
      return cachedLoad
    }
    const obj = parsed as Record<string, unknown>
    const corp = parseAccountEntry(obj.corp, 'CORP')
    const pers = parseAccountEntry(obj.pers, 'PERS')
    if (corp === null || pers === null) {
      cachedLoad = {
        accounts: null,
        configPath,
        error: `corp / pers の定義が不足または不正です: ${configPath}`,
      }
      return cachedLoad
    }
    cachedLoad = { accounts: { corp, pers }, configPath, error: null }
    return cachedLoad
  } catch {
    cachedLoad = {
      accounts: null,
      configPath,
      error: `JSON の解析に失敗しました: ${configPath}`,
    }
    return cachedLoad
  }
}

function describe(account: Account | null, loaded: LoadedAccounts): string {
  if (account === null) {
    return '既定（切り替えなし。コミットは ~/.gitconfig、GitHub は gh で選択中のアカウント）'
  }
  if (loaded.accounts === null) {
    return loaded.error ?? setupHint(loaded.configPath)
  }
  const { label, login, ident } = loaded.accounts[account]
  if (isPlaceholderEntry(loaded.accounts[account])) {
    return `${label}（未設定: ${setupHint(loaded.configPath)}）`
  }

  return `${label}（GitHub: ${login} / コミット: ${ident === null ? '~/.gitconfig のまま' : `${ident.name} <${ident.email}>`}）`
}

// 環境変数を差し替える。このセッションと、ここから起動するコマンドにだけ効く。
// account が null なら、この mod が入れた変数をすべて外して起動時の状態に戻す。
async function apply($: EngineInterface, account: Account | null, accounts: AccountsConfig | null): Promise<string[]> {
  const entry = account === null || accounts === null ? null : accounts[account]
  const ident = entry === null ? null : entry.ident
  const problems: string[] = []
  const set = async (result: Promise<{ deny?: string }>) => {
    const { deny } = await result
    if (deny !== undefined) problems.push(deny)
  }

  await set($.env.set('GIT_AUTHOR_NAME', ident?.name))
  await set($.env.set('GIT_AUTHOR_EMAIL', ident?.email))
  await set($.env.set('GIT_COMMITTER_NAME', ident?.name))
  await set($.env.set('GIT_COMMITTER_EMAIL', ident?.email))

  // GitHub のログイン。トークンは gh の保管場所からその都度取り出し、ファイルには書かない。
  let token: string | undefined
  if (entry !== null) {
    try {
      const got = await $.process.run(['gh', 'auth', 'token', '--user', entry.login])
      if (got.exitCode === 0 && got.stdout.trim() !== '') token = got.stdout.trim()
    } catch {
      token = undefined
    }
    if (token === undefined) {
      problems.push(`gh に ${entry.login} のログインがありません（gh auth login が必要です）`)
    }
  }
  await set($.env.set('GH_TOKEN', token))
  // トークンを入れられなかった場合は、どちらとも表示しない（別アカウントで動いてしまうため）
  await set($.env.set('CC_GIT_ACCOUNT', token === undefined ? undefined : (account ?? undefined)))

  return problems
}

// 選択を記録して環境変数に反映する
async function switchTo(
  $: EngineInterface,
  account: Account | null,
  accounts: AccountsConfig | null,
): Promise<string[]> {
  await update($, selected, () => account)

  return apply($, account, accounts)
}

// ボタンとショートカットの動作: CORP ⇄ PERS（切り替え前なら CORP から）
async function cycle($: EngineInterface): Promise<void> {
  const loaded = await loadAccounts($)
  if (loaded.accounts === null) {
    $.ui.toast(`git: ${loaded.error ?? setupHint(loaded.configPath)}`, { timeoutMs: 7000 })
    return
  }

  const next: Account = (await read($, selected)) === 'corp' ? 'pers' : 'corp'
  if (isPlaceholderEntry(loaded.accounts[next])) {
    $.ui.toast(`git: ${setupHint(loaded.configPath)}`, { timeoutMs: 7000 })
    return
  }

  const problems = await switchTo($, next, loaded.accounts)
  $.ui.toast(
    problems.length > 0
      ? `git: ${problems.join(' / ')}`
      : `git → ${loaded.accounts[next].label}（${loaded.accounts[next].login}）`,
  )
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'git-account',
      description: 'Git / GitHub のアカウントを CORP と PERS でセッションごとに切り替える',
      argumentHint: '[corp|pers|toggle|off|reload]',
    })
    const loaded = await loadAccounts($)
    // 起動時は何も変えない。再読み込みのときだけ、このセッションで選んであったものを入れ直す。
    const account = await read($, selected)
    if (account !== null && loaded.accounts !== null && !isPlaceholderEntry(loaded.accounts[account])) {
      await apply($, account, loaded.accounts)
    }

    return next(e)
  })

  // プロンプトの下の行の左端に切り替えボタンを置く（他の mod のボタンより左）
  on('ui.render', { component: 'PromptHint' }, async ($, e, next) => {
    const { Box, Button, Text } = $.ui.resolve(e)
    const loaded = await loadAccounts($)
    const account = await read($, selected)

    let label: string
    if (account === null) {
      label = loaded.accounts === null || hasPlaceholder(loaded.accounts) ? 'git:要設定' : 'git:既定'
    } else if (loaded.accounts === null) {
      label = 'git:未設定'
    } else {
      label = `git:${loaded.accounts[account].label}`
    }

    return (
      <Box flexDirection="row">
        <Button key="git-account" label={label} action={SHORTCUT_ACTION} onPress={() => cycle($)} />
        <Text> </Text>
        {await next(e)}
      </Box>
    )
  })

  on('command.run', { command: 'git-account' }, async ($, e) => {
    const word = e.args.trim().toLowerCase()
    const now = await read($, selected)

    if (word === '') {
      const loaded = await loadAccounts($)
      const lines = [`現在: ${describe(now, loaded)}`, '切り替え: /git-account corp | pers | toggle | off | reload']
      if (loaded.accounts === null) {
        lines.push(`⚠ ${loaded.error ?? setupHint(loaded.configPath)}`)
      } else if (hasPlaceholder(loaded.accounts)) {
        lines.push(`⚠ 初期プレースホルダが残っています: ${setupHint(loaded.configPath)}`)
      }
      return { text: lines.join('\n') }
    }

    const want = WORDS[word]
    if (want === undefined) {
      return {
        text: `「${e.args.trim()}」は使えません。corp / pers / toggle / off / reload のどれかを指定してください。`,
      }
    }

    if (want === 'reload') {
      const loaded = await loadAccounts($, true)
      if (loaded.accounts === null) {
        await switchTo($, null, null)
        $.ui.invalidate('ui.render')
        return { text: `⚠ 再読み込み失敗: ${loaded.error ?? setupHint(loaded.configPath)}` }
      }
      if (now !== null && isPlaceholderEntry(loaded.accounts[now])) {
        await switchTo($, null, loaded.accounts)
      } else if (now !== null) {
        await apply($, now, loaded.accounts)
      }
      $.ui.invalidate('ui.render')
      const cur = await read($, selected)
      const lines = [`アカウント設定を再読み込みしました: ${loaded.configPath}`, `現在: ${describe(cur, loaded)}`]
      if (hasPlaceholder(loaded.accounts)) {
        lines.push(`⚠ サンプル値のままの項目があります: ${setupHint(loaded.configPath)}`)
      }
      return { text: lines.join('\n') }
    }

    const loaded = await loadAccounts($)
    const target: Account | null =
      want === 'off' ? null : want === 'toggle' ? (now === 'corp' ? 'pers' : 'corp') : want

    if (target !== null) {
      if (loaded.accounts === null) {
        return { text: `⚠ ${loaded.error ?? setupHint(loaded.configPath)}` }
      }
      if (isPlaceholderEntry(loaded.accounts[target])) {
        return { text: `⚠ ${loaded.accounts[target].label} が未設定です。${setupHint(loaded.configPath)}` }
      }
    }

    const problems = await switchTo($, target, loaded.accounts)

    return {
      text: [`Git アカウント: ${describe(target, loaded)}`, ...problems.map(p => `⚠ ${p}`)].join('\n'),
      context: [
        target === null
          ? "The user turned off this session's Git/GitHub account override; git and gh are back to the machine's defaults."
          : `The user switched this session's Git/GitHub account to ${loaded.accounts?.[target].label ?? target} (GitHub login ${loaded.accounts?.[target].login ?? ''}). git and gh commands run from now on use it.`,
      ],
    }
  })
}
