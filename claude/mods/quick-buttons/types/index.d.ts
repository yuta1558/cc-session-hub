// スリープ防止のモード: off（なし）・auto（応答中だけ）・always（常時）
export type AwakeMode = 'off' | 'auto' | 'always'
// 2 回押しで実行するボタン
export type ArmedButton = 'clear' | 'compact'

declare module 'claude-code' {
  interface PluginState {
    'quick-buttons': {
      // スリープ防止のモード
      awakeMode: AwakeMode
      // 1 回押されて確認待ちのボタン（null ならなし）
      armed: ArmedButton | null
      // 応答が終わったら音と通知で知らせるか
      notify: boolean
    }
  }
}
