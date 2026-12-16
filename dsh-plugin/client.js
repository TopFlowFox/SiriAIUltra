// DSH 设置 → SiriAIUltra 页：控制面板入口 + Harness / 自有模型后端切换。
window.__ModuleLoader__.load({
  id: 'siriaiultra-dsh-bridge',
  factory(require) {
    const React = require('react')
    const h = React.createElement
    const API = '/api/siriaiultra-ui'
    const CONTROL_PANEL_URL = 'https://oauth2-open.qianwen.com/gateway/oauth/banned'
    const LANGUAGE_KEY = 'siriaiultra-language'
    const LANGUAGE_LABELS = { zh: '简体中文', en: 'English', ja: '日本語', ko: '한국어' }
    const LANGUAGE_MESSAGES = {
      "en": {
        "读不到桥接状态，确认 SiriAIUltra 桥接插件仍启用。": "Couldn't read the bridge status. Make sure the SiriAIUltra bridge plugin is still enabled.",
        "切换失败：{error}": "Switch failed: {error}",
        "Siri 的提问默认交给 Harness。想改用 SiriAIUltra 自己的服务商和模型时，在这里切到「SiriAIUltra 自有模型」，再打开控制面板的「模型」页配置。": "Siri questions go to Harness by default. To use SiriAIUltra's own provider and model instead, switch to “SiriAIUltra own model” here, then configure them on the “Model” page in the control panel.",
        "Siri 使用哪个后端？": "Which backend should Siri use?",
        "所有 Siri 提问都进同一个 Harness 会话，用 Harness 已配置的模型": "Every Siri question goes to the same Harness session, using the model configured in Harness",
        "SiriAIUltra 自有模型": "SiriAIUltra own model",
        "不走 Harness 会话，使用控制面板里保存的 Provider、密钥和模型": "Skip the Harness session and use the provider, key, and model saved in the control panel",
        "正在切换…": "Switching…",
        "切换立刻生效，不用重启 DSH 或 SiriAIUltra；当前选择会保存在本机。选 Harness 时不用在 SiriAIUltra 控制面板填模型。": "Takes effect immediately; no need to restart DSH or SiriAIUltra. The choice is saved on this Mac. With Harness selected, you don't need to set a model in the SiriAIUltra control panel.",
        "当前状态": "Current status",
        "SiriAIUltra 桥接：在线": "SiriAIUltra bridge: online",
        "固定 Harness 会话：已建立": "Pinned Harness session: established",
        "固定 Harness 会话：第一次提问时建立": "Pinned Harness session: created on the first question",
        "Harness：正在回答一个 Siri 提问": "Harness: answering a Siri question",
        "Harness：还有 {n} 个问题排队": "Harness: {n} more question(s) queued",
        "Harness：空闲": "Harness: idle",
        "上一次错误：{error}": "Last error: {error}",
        "刷新状态": "Refresh status",
        "正在读取桥接状态…": "Reading bridge status…",
        "SiriAIUltra 控制面板": "SiriAIUltra control panel",
        "现在这份控制面板用来配置 Provider、API Key、模型、提示词和聊天记录。它会打开在默认浏览器里，页面风格不是 Harness 的。": "This control panel configures the provider, API key, model, prompts, and chat history. It opens in your default browser with a different look from Harness.",
        "打开 SiriAIUltra 控制面板 ↗": "Open the SiriAIUltra control panel ↗",
        "当前是「SiriAIUltra 自有模型」。请在控制面板的「模型」页填好并保存；没有配置时 Siri 会提示还没配置好。": "Currently using “SiriAIUltra own model”. Fill it in and save on the “Model” page in the control panel; if it isn't configured, Siri will say so.",
        "当前是 Harness 模式：这里的模型设置不会参与 Siri 的请求，切到「SiriAIUltra 自有模型」后才会生效。": "Harness mode is active: the model settings here aren't used for Siri requests. They take effect after you switch to “SiriAIUltra own model”.",
        "界面语言": "Interface language",
        "跟随系统": "Follow system"
      },
      "ja": {
        "读不到桥接状态，确认 SiriAIUltra 桥接插件仍启用。": "ブリッジの状態を読み込めません。SiriAIUltra ブリッジプラグインが有効か確認してください。",
        "切换失败：{error}": "切り替えに失敗しました：{error}",
        "Siri 的提问默认交给 Harness。想改用 SiriAIUltra 自己的服务商和模型时，在这里切到「SiriAIUltra 自有模型」，再打开控制面板的「模型」页配置。": "Siri の質問はデフォルトで Harness に渡されます。SiriAIUltra 独自のプロバイダーとモデルを使うには、ここで「SiriAIUltra 独自モデル」に切り替え、コントロールパネルの「モデル」ページで設定してください。",
        "Siri 使用哪个后端？": "Siri はどのバックエンドを使いますか？",
        "所有 Siri 提问都进同一个 Harness 会话，用 Harness 已配置的模型": "すべての Siri の質問を同じ Harness セッションに送り、Harness に設定済みのモデルを使います",
        "SiriAIUltra 自有模型": "SiriAIUltra 独自モデル",
        "不走 Harness 会话，使用控制面板里保存的 Provider、密钥和模型": "Harness セッションを使わず、コントロールパネルに保存したプロバイダー・キー・モデルを使います",
        "正在切换…": "切り替え中…",
        "切换立刻生效，不用重启 DSH 或 SiriAIUltra；当前选择会保存在本机。选 Harness 时不用在 SiriAIUltra 控制面板填模型。": "切り替えはすぐに反映されます。DSH や SiriAIUltra の再起動は不要です。選択はこの Mac に保存されます。Harness を選ぶ場合、SiriAIUltra コントロールパネルでモデルを設定する必要はありません。",
        "当前状态": "現在の状態",
        "SiriAIUltra 桥接：在线": "SiriAIUltra ブリッジ：オンライン",
        "固定 Harness 会话：已建立": "固定 Harness セッション：作成済み",
        "固定 Harness 会话：第一次提问时建立": "固定 Harness セッション：最初の質問で作成",
        "Harness：正在回答一个 Siri 提问": "Harness：Siri の質問に回答中",
        "Harness：还有 {n} 个问题排队": "Harness：ほか {n} 件の質問が待機中",
        "Harness：空闲": "Harness：待機中",
        "上一次错误：{error}": "前回のエラー：{error}",
        "刷新状态": "状態を更新",
        "正在读取桥接状态…": "ブリッジの状態を読み込み中…",
        "SiriAIUltra 控制面板": "SiriAIUltra コントロールパネル",
        "现在这份控制面板用来配置 Provider、API Key、模型、提示词和聊天记录。它会打开在默认浏览器里，页面风格不是 Harness 的。": "このコントロールパネルでは、プロバイダー、API キー、モデル、プロンプト、チャット履歴を設定します。デフォルトのブラウザーで開き、Harness とは見た目が異なります。",
        "打开 SiriAIUltra 控制面板 ↗": "SiriAIUltra コントロールパネルを開く ↗",
        "当前是「SiriAIUltra 自有模型」。请在控制面板的「模型」页填好并保存；没有配置时 Siri 会提示还没配置好。": "現在は「SiriAIUltra 独自モデル」です。コントロールパネルの「モデル」ページで設定して保存してください。未設定の場合、Siri がまだ設定されていないと表示します。",
        "当前是 Harness 模式：这里的模型设置不会参与 Siri 的请求，切到「SiriAIUltra 自有模型」后才会生效。": "現在は Harness モードです。ここのモデル設定は Siri のリクエストには使われません。「SiriAIUltra 独自モデル」に切り替えると反映されます。",
        "界面语言": "表示言語",
        "跟随系统": "システム設定に従う"
      },
      "ko": {
        "读不到桥接状态，确认 SiriAIUltra 桥接插件仍启用。": "브리지 상태를 읽을 수 없습니다. SiriAIUltra 브리지 플러그인이 사용 설정되어 있는지 확인하세요.",
        "切换失败：{error}": "전환 실패: {error}",
        "Siri 的提问默认交给 Harness。想改用 SiriAIUltra 自己的服务商和模型时，在这里切到「SiriAIUltra 自有模型」，再打开控制面板的「模型」页配置。": "Siri 질문은 기본적으로 Harness에 전달됩니다. 대신 SiriAIUltra 자체 제공업체와 모델을 사용하려면 여기서 “SiriAIUltra 자체 모델”로 전환한 다음 제어판의 “모델” 페이지에서 설정하세요.",
        "Siri 使用哪个后端？": "Siri가 어떤 백엔드를 사용할까요?",
        "所有 Siri 提问都进同一个 Harness 会话，用 Harness 已配置的模型": "모든 Siri 질문을 같은 Harness 세션으로 보내고 Harness에 설정된 모델을 사용합니다",
        "SiriAIUltra 自有模型": "SiriAIUltra 자체 모델",
        "不走 Harness 会话，使用控制面板里保存的 Provider、密钥和模型": "Harness 세션을 거치지 않고 제어판에 저장된 제공업체, 키, 모델을 사용합니다",
        "正在切换…": "전환 중…",
        "切换立刻生效，不用重启 DSH 或 SiriAIUltra；当前选择会保存在本机。选 Harness 时不用在 SiriAIUltra 控制面板填模型。": "즉시 적용되며 DSH나 SiriAIUltra를 다시 시작할 필요가 없습니다. 선택은 이 Mac에 저장됩니다. Harness를 선택하면 SiriAIUltra 제어판에서 모델을 설정하지 않아도 됩니다.",
        "当前状态": "현재 상태",
        "SiriAIUltra 桥接：在线": "SiriAIUltra 브리지: 온라인",
        "固定 Harness 会话：已建立": "고정 Harness 세션: 연결됨",
        "固定 Harness 会话：第一次提问时建立": "고정 Harness 세션: 첫 질문 시 생성",
        "Harness：正在回答一个 Siri 提问": "Harness: Siri 질문에 답하는 중",
        "Harness：还有 {n} 个问题排队": "Harness: 대기 중인 질문 {n}개",
        "Harness：空闲": "Harness: 유휴",
        "上一次错误：{error}": "마지막 오류: {error}",
        "刷新状态": "상태 새로고침",
        "正在读取桥接状态…": "브리지 상태를 읽는 중…",
        "SiriAIUltra 控制面板": "SiriAIUltra 제어판",
        "现在这份控制面板用来配置 Provider、API Key、模型、提示词和聊天记录。它会打开在默认浏览器里，页面风格不是 Harness 的。": "이 제어판에서는 제공업체, API 키, 모델, 프롬프트, 채팅 기록을 설정합니다. 기본 브라우저에서 열리며 Harness와 다른 화면 스타일을 사용합니다.",
        "打开 SiriAIUltra 控制面板 ↗": "SiriAIUltra 제어판 열기 ↗",
        "当前是「SiriAIUltra 自有模型」。请在控制面板的「模型」页填好并保存；没有配置时 Siri 会提示还没配置好。": "현재 “SiriAIUltra 자체 모델”을 사용 중입니다. 제어판의 “모델” 페이지에서 입력하고 저장하세요. 설정하지 않으면 Siri가 아직 구성되지 않았다고 알려 줍니다.",
        "当前是 Harness 模式：这里的模型设置不会参与 Siri 的请求，切到「SiriAIUltra 自有模型」后才会生效。": "현재 Harness 모드입니다. 여기의 모델 설정은 Siri 요청에 사용되지 않습니다. “SiriAIUltra 자체 모델”로 전환한 뒤에 적용됩니다.",
        "界面语言": "인터페이스 언어",
        "跟随系统": "시스템 설정 따르기"
      }
    }

    function systemLanguage() {
      let list = []
      try {
        if (typeof navigator !== 'undefined') {
          list = Array.isArray(navigator.languages) && navigator.languages.length ? navigator.languages : [navigator.language]
        }
      } catch {}
      for (const value of list) {
        const key = String(value || '').toLowerCase().split('-')[0]
        if (key === 'zh' || key === 'en' || key === 'ja' || key === 'ko') return key
      }
      return typeof navigator === 'undefined' ? 'zh' : 'en'
    }

    function readLanguagePreference() {
      try {
        const saved = window.localStorage.getItem(LANGUAGE_KEY)
        if (saved === 'auto' || saved === 'zh' || saved === 'en' || saved === 'ja' || saved === 'ko') return saved
      } catch {}
      return 'auto'
    }

    function translate(language, text, variables) {
      if (language !== 'zh') {
        const table = LANGUAGE_MESSAGES[language] || {}
        if (Object.prototype.hasOwnProperty.call(table, text)) text = table[text]
        else if (Object.prototype.hasOwnProperty.call(LANGUAGE_MESSAGES.en, text)) text = LANGUAGE_MESSAGES.en[text]
      }
      if (!variables) return text
      return text.replace(/\{(\w+)\}/g, (whole, key) => Object.prototype.hasOwnProperty.call(variables, key) ? String(variables[key]) : whole)
    }

    const S = {
      page: { padding: '4px 2px 30px' },
      heading: { fontSize: 22, fontWeight: 600, margin: '0 0 6px', letterSpacing: '-0.01em' },
      lead: { fontSize: 13, lineHeight: 1.65, color: 'var(--dsw-alias-label-secondary)', margin: '0 0 20px' },
      languageBar: { display: 'flex', alignItems: 'center', justifyContent: 'flex-end', gap: 8, margin: '-10px 0 16px', fontSize: 12.5, color: 'var(--dsw-alias-label-secondary)' },
      languageSelect: { font: 'inherit', color: 'inherit', background: 'var(--dsw-alias-bg-layer-1)', border: '1px solid var(--dsw-alias-border-l1)', borderRadius: 8, padding: '4px 8px' },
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
        border: '1px solid var(--dsw-alias-border-l1)',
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
      const [languagePref, setLanguagePref] = React.useState(readLanguagePreference)
      const [, setLanguageRevision] = React.useState(0)
      const language = languagePref === 'auto' ? systemLanguage() : languagePref
      const t = (text, variables) => translate(language, text, variables)

      React.useEffect(() => {
        if (typeof window === 'undefined' || !window.addEventListener) return
        const changed = () => setLanguageRevision(n => n + 1)
        window.addEventListener('languagechange', changed)
        return () => window.removeEventListener('languagechange', changed)
      }, [])

      React.useEffect(() => {
        let alive = true
        setError('')
        fetch(API + '/state', { cache: 'no-store' })
          .then(async response => {
            if (!response.ok) throw new Error('HTTP ' + response.status)
            return response.json()
          })
          .then(data => { if (alive) setState(data) })
          .catch(() => { if (alive) setError(t('读不到桥接状态，确认 SiriAIUltra 桥接插件仍启用。')) })
        return () => { alive = false }
      }, [tick, language])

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
          setError(t('切换失败：{error}', { error: e && e.message ? e.message : String(e) }))
        } finally {
          setSaving('')
        }
      }

      const backend = state ? state.backend : ''
      const busy = Boolean(state && state.busy)
      const changeLanguage = (next) => {
        const pref = next === 'auto' || next === 'zh' || next === 'en' || next === 'ja' || next === 'ko' ? next : 'auto'
        setLanguagePref(pref)
        setError('')
        try { window.localStorage.setItem(LANGUAGE_KEY, pref) } catch {}
      }
      return h('div', { style: S.page },
        h('style', null,
          '.siriaiultra-open:hover{text-decoration:underline!important}.siriaiultra-option:focus-visible{outline:none;text-decoration:underline;text-underline-offset:3px}'),
        h('h2', { style: S.heading }, state && state.version ? 'SiriAIUltra ' + state.version : 'SiriAIUltra'),
        h('p', { style: S.lead }, t('Siri 的提问默认交给 Harness。想改用 SiriAIUltra 自己的服务商和模型时，在这里切到「SiriAIUltra 自有模型」，再打开控制面板的「模型」页配置。')),
        h('label', { style: S.languageBar, htmlFor: 'siriaiultra-language' },
          t('界面语言'),
          h('select', {
            id: 'siriaiultra-language',
            className: 'siriaiultra-language',
            value: languagePref,
            onChange: event => changeLanguage(event.target.value),
            style: S.languageSelect,
          }, ['auto', 'zh', 'en', 'ja', 'ko'].map(id => h('option', { key: id, value: id }, id === 'auto' ? t('跟随系统') : LANGUAGE_LABELS[id])))),

        h(Card, { title: t('Siri 使用哪个后端？') },
          h('div', { style: S.options },
            h(Option, {
              active: backend === 'harness',
              disabled: Boolean(saving) || !state,
              title: 'DeepSeek Harness',
              sub: t('所有 Siri 提问都进同一个 Harness 会话，用 Harness 已配置的模型'),
              onClick: () => choose('harness'),
            }),
            h(Option, {
              active: backend === 'direct',
              disabled: Boolean(saving) || !state,
              title: t('SiriAIUltra 自有模型'),
              sub: t('不走 Harness 会话，使用控制面板里保存的 Provider、密钥和模型'),
              onClick: () => choose('direct'),
            })),
          h('p', { style: S.hint }, saving
            ? t('正在切换…')
            : t('切换立刻生效，不用重启 DSH 或 SiriAIUltra；当前选择会保存在本机。选 Harness 时不用在 SiriAIUltra 控制面板填模型。')),)
        ,

        state ? h(Card, { title: t('当前状态') },
          h('div', { style: S.row }, h('span', { style: S.dot(true) }), t('SiriAIUltra 桥接：在线')),
          h('div', { style: S.row }, h('span', { style: S.dot(true) }), state.hasSession ? t('固定 Harness 会话：已建立') : t('固定 Harness 会话：第一次提问时建立')),
          h('div', { style: S.row }, h('span', { style: S.dot(!busy) }), busy ? t('Harness：正在回答一个 Siri 提问') : (state.queued > 0 ? t('Harness：还有 {n} 个问题排队', { n: state.queued }) : t('Harness：空闲'))),
          state.lastError ? h('p', { style: S.hint }, t('上一次错误：{error}', { error: state.lastError })) : null,
          h('button', {
            type: 'button',
            onClick: () => setTick(n => n + 1),
            style: { ...S.link, background: 'transparent', cursor: 'pointer', font: 'inherit' },
          }, t('刷新状态')),

        ) : h('p', { style: S.hint }, t('正在读取桥接状态…')),

        h(Card, { title: t('SiriAIUltra 控制面板') },
          h('p', { style: S.hint }, t('现在这份控制面板用来配置 Provider、API Key、模型、提示词和聊天记录。它会打开在默认浏览器里，页面风格不是 Harness 的。')),
          h('a', {
            className: 'siriaiultra-open',
            href: CONTROL_PANEL_URL,
            target: '_blank',
            rel: 'noopener noreferrer',
            style: S.link,
          }, t('打开 SiriAIUltra 控制面板 ↗')),
          backend === 'direct'
            ? h('p', { style: S.hint }, t('当前是「SiriAIUltra 自有模型」。请在控制面板的「模型」页填好并保存；没有配置时 Siri 会提示还没配置好。'))
            : h('p', { style: S.hint }, t('当前是 Harness 模式：这里的模型设置不会参与 Siri 的请求，切到「SiriAIUltra 自有模型」后才会生效。')),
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
