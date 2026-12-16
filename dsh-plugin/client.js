// DSH 设置 → SiriAIUltra 页：控制面板入口 + Harness / 自有模型后端切换。
window.__ModuleLoader__.load({
  id: 'siriaiultra-dsh-bridge',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const API = '/api/siriaiultra-ui'
    const CONTROL_PANEL_URL = 'https://oauth2-open.qianwen.com/gateway/oauth/banned'

    const S = {
      page: { padding: '4px 2px 30px' },
      heading: { fontSize: 22, fontWeight: 600, margin: '0 0 6px', letterSpacing: '-0.01em' },
      lead: { fontSize: 13, lineHeight: 1.65, color: 'var(--dsw-alias-label-secondary)', margin: '0 0 20px' },
      card: {
        border: '1px solid var(--dsw-alias-border-l1)',
        borderRadius: 14,
        padding: '16px 18px',
        marginBottom: 12,
        background: 'var(--dsw-alias-bg-layer-1)',
      },
      cardHead: { display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12 },
      cardTitle: { fontSize: 14.5, fontWeight: 600, margin: 0 },
      hint: { fontSize: 12.5, lineHeight: 1.65, color: 'var(--dsw-alias-label-secondary)', margin: '5px 0 0' },
      options: { display: 'flex', gap: 8, flexWrap: 'wrap', margin: '13px 0 10px' },
      option: {
        flex: '1 1 210px',
        textAlign: 'left',
        border: 'none',
        outline: 'none',
        borderRadius: 10,
        background: 'transparent',
        color: 'inherit',
        padding: '11px 13px',
        cursor: 'pointer',
        font: 'inherit',
      },
      optionInactive: {
        // Switch the complete border value with the selection state. Changing
        // border-color alone leaves a stale white border in this React setup.
        border: '0.5px solid var(--dsw-alias-border-l1)',
      },
      optionActive: {
        // DSH's dark theme brand token is near-white, so use a literal blue
        // tint for the selected option to make the two choices unmistakable.
        background: 'rgba(59, 130, 246, 0.28)',
      },
      optionTitle: { fontSize: 13.5, fontWeight: 600 },
      optionSub: { fontSize: 12, lineHeight: 1.55, color: 'var(--dsw-alias-label-secondary)', marginTop: 3 },
      row: { display: 'flex', alignItems: 'center', gap: 8, marginTop: 8, fontSize: 12.5 },
      dot: (ok) => ({
        width: 7, height: 7, borderRadius: '50%', flex: '0 0 7px',
        background: ok ? 'var(--dsw-alias-state-success-primary)' : 'var(--dsw-alias-state-idle-primary)',
      }),
      link: {
        display: 'inline-block',
        marginTop: 12,
        padding: '9px 13px',
        border: '1px solid var(--dsw-alias-border-l2)',
        borderRadius: 9,
        color: 'var(--dsw-alias-brand-primary)',
        textDecoration: 'none',
        fontSize: 13,
        fontWeight: 500,
      },
      error: { color: 'var(--dsw-alias-state-error-primary)', fontSize: 12.5, marginTop: 8 },
    }

    function Card({ title, children }) {
      return h('div', { style: S.card },
        h('h3', { style: S.cardTitle }, title),
        children)
    }

    function Option({ active, disabled, title, sub, onClick }) {
      return h('button', {
        type: 'button',
        className: 'siriaiultra-option',
        'aria-pressed': active ? 'true' : 'false',
        disabled,
        onClick,
        style: { ...S.option, ...(active ? S.optionActive : S.optionInactive), opacity: disabled ? 0.6 : 1 },
      },
      h('div', { style: S.optionTitle }, active ? title + ' ✓' : title),
      h('div', { style: S.optionSub }, sub))
    }

    function SiriAIUltraSection() {
      const [state, setState] = React.useState(null)
      const [error, setError] = React.useState('')
      const [saving, setSaving] = React.useState('')
      const [tick, setTick] = React.useState(0)

      React.useEffect(() => {
        let alive = true
        setError('')
        fetch(API + '/state', { cache: 'no-store' })
          .then(async response => {
            if (!response.ok) throw new Error('HTTP ' + response.status)
            return response.json()
          })
          .then(data => { if (alive) setState(data) })
          .catch(() => { if (alive) setError('读不到桥接状态，确认 SiriAIUltra 桥接插件仍启用。') })
        return () => { alive = false }
      }, [tick])

      const choose = async (next) => {
        if (!state || saving || state.backend === next) return
        setSaving(next)
        setError('')
        try {
          const response = await fetch(API + '/backend', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ backend: next }),
          })
          const data = await response.json().catch(() => ({}))
          if (!response.ok || !data.ok) throw new Error(data.error || ('HTTP ' + response.status))
          setState(old => old ? { ...old, backend: data.backend } : old)
        } catch (e) {
          setError('切换失败：' + (e && e.message ? e.message : String(e)))
        } finally {
          setSaving('')
        }
      }

      const backend = state ? state.backend : ''
      const busy = Boolean(state && state.busy)
      return h('div', { style: S.page },
        h('style', null,
          '.siriaiultra-open:hover{text-decoration:underline!important}.siriaiultra-option:focus-visible{outline:none;text-decoration:underline;text-underline-offset:3px}'),
        h('h2', { style: S.heading }, 'SiriAIUltra'),
        h('p', { style: S.lead }, 'Siri 的提问默认交给 Harness。想改用 SiriAIUltra 自己的服务商和模型时，在这里切到「SiriAIUltra 自有模型」，再打开控制面板的「模型」页配置。'),

        h(Card, { title: 'Siri 使用哪个后端？' },
          h('div', { style: S.options },
            h(Option, {
              active: backend === 'harness',
              disabled: Boolean(saving) || !state,
              title: 'DeepSeek Harness',
              sub: '所有 Siri 提问都进同一个 Harness 会话，用 Harness 已配置的模型',
              onClick: () => choose('harness'),
            }),
            h(Option, {
              active: backend === 'direct',
              disabled: Boolean(saving) || !state,
              title: 'SiriAIUltra 自有模型',
              sub: '不走 Harness 会话，使用控制面板里保存的 Provider、密钥和模型',
              onClick: () => choose('direct'),
            })),
          h('p', { style: S.hint }, saving
            ? '正在切换…'
            : '切换立刻生效，不用重启 DSH 或 SiriAIUltra；当前选择会保存在本机。选 Harness 时不用在 SiriAIUltra 控制面板填模型。'),)
        ,

        state ? h(Card, { title: '当前状态' },
          h('div', { style: S.row }, h('span', { style: S.dot(true) }), 'SiriAIUltra 桥接：在线'),
          h('div', { style: S.row }, h('span', { style: S.dot(true) }), state.hasSession ? '固定 Harness 会话：已建立' : '固定 Harness 会话：第一次提问时建立'),
          h('div', { style: S.row }, h('span', { style: S.dot(!busy) }), busy ? 'Harness：正在回答一个 Siri 提问' : (state.queued > 0 ? 'Harness：还有 ' + state.queued + ' 个问题排队' : 'Harness：空闲')),
          state.lastError ? h('p', { style: S.hint }, '上一次错误：' + state.lastError) : null,
          h('button', {
            type: 'button',
            onClick: () => setTick(n => n + 1),
            style: { ...S.link, background: 'transparent', cursor: 'pointer', font: 'inherit' },
          }, '刷新状态'),

        ) : h('p', { style: S.hint }, '正在读取桥接状态…'),

        h(Card, { title: 'SiriAIUltra 控制面板' },
          h('p', { style: S.hint }, '现在这份控制面板用来配置 Provider、API Key、模型、提示词和聊天记录。它会打开在默认浏览器里，页面风格不是 Harness 的。'),
          h('a', {
            className: 'siriaiultra-open',
            href: CONTROL_PANEL_URL,
            target: '_blank',
            rel: 'noopener noreferrer',
            style: S.link,
          }, '打开 SiriAIUltra 控制面板 ↗'),
          backend === 'direct'
            ? h('p', { style: S.hint }, '当前是「SiriAIUltra 自有模型」。请在控制面板的「模型」页填好并保存；没有配置时 Siri 会提示还没配置好。')
            : h('p', { style: S.hint }, '当前是 Harness 模式：这里的模型设置不会参与 Siri 的请求，切到「SiriAIUltra 自有模型」后才会生效。'),
        ),

        error ? h('p', { style: S.error }, error) : null,
      )
    }

    return {
      name: 'siriaiultra-dsh-bridge',
      inject: ['slots'],
      apply(ctx) {
        ctx.slots.inject('settings.section', () => ctx.slots.register({
          name: 'settings.section',
          id: 'siriaiultra',
          order: 22,
          label: () => 'SiriAIUltra',
        }, SiriAIUltraSection))
      },
    }
  },
})
