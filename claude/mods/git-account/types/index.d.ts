export type Account = 'corp' | 'pers'

declare module 'claude-code' {
  interface PluginState {
    // このセッションで選んだアカウント。null は「切り替えなし」（起動時のまま）
    'git-account': { account: Account | null }
  }
}
