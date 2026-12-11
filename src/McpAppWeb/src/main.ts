import {
  App,
  applyDocumentTheme,
  applyHostStyleVariables,
} from '@modelcontextprotocol/ext-apps';
import { getMonthNames, resolveLanguage, t, t4, type ResolvedLang } from './i18n';

type TabKey = 'monitor' | 'usage';
type PeriodKey = 'today' | 'days7' | 'days30' | 'all';
type BreakdownDim = 'model' | 'project' | 'session' | 'tool';

interface ProxyConfigDTO {
  configExists: boolean;
  host: string;
  hookPort: number;
  envScheme: string;
  envPort: number;
  hookProxyURL: string;
  envProxyURL: string;
  noProxy: string;
  useOriginalIcon: boolean;
  appLanguage?: string;
  resolvedLanguage?: ResolvedLang;
  chartPalette?: string;
}

interface ProxyHealthDTO {
  level: 'checking' | 'healthy' | 'degraded' | 'failed';
  tcpReachable: boolean;
  socks5HandshakeOK: boolean;
  envPortReachable: boolean;
  internetReachable: boolean | null;
  latencyMs: number | null;
  summaryTitle: string;
  detailMessage: string;
  checkedAtISO: string;
}

interface SessionDTO {
  id: string;
  title: string;
  stepCount: number;
  status: string;
  isRunning: boolean;
  workspaceName?: string;
  branchName?: string;
  parentConversationId?: string;
  nestingDepth?: number;
  agentRole?: string;
}

interface ContextBreakdownItemDTO {
  category: string;
  label: string;
  colorIndex: number;
  tokens: number;
  fraction: number;
}

interface SessionStepItemDTO {
  stepNumber: number;
  modelId: string;
  modelDisplayName: string;
  activeContextTokens: number;
  outputTokens: number;
  thinkingOutputTokens: number;
  responseOutputTokens: number;
  timeToFirstTokenSec: number | null;
  tokensPerSecond: number | null;
  estimatedCostUSD: number;
  isCompactionStep: boolean;
  retryCount: number;
  anomalyKind?: string | null;
  anomalyLabel?: string | null;
  anomalyExcerpt?: string | null;
}

interface ModelTraceDTO {
  modelId: string;
  modelDisplayName: string;
  stepCount: number;
  peakContextTokens: number;
  estimatedCostUSD: number;
}

interface ActiveContextDTO {
  cascadeId: string;
  title: string;
  modelId: string;
  modelDisplayName: string;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  thinkingOutputTokens: number;
  responseOutputTokens: number;
  activeContextTokens: number;
  totalTurnTokens: number;
  contextLimitTokens: number;
  usageFraction: number;
  cacheHitRatio: number;
  timeToFirstTokenSec: number | null;
  tokensPerSecond: number | null;
  sessionStepCount?: number;
  sessionAvgTokensPerSecond?: number | null;
  sessionAvgTTFTSec?: number | null;
  sessionTotalCostUSD?: number;
  anomalyStepCount?: number;
  compactionCount?: number;
  modelTraces?: ModelTraceDTO[];
  contextBreakdown?: ContextBreakdownItemDTO[];
  recentSteps?: SessionStepItemDTO[];
}

interface QuotaBucketDTO {
  id: string;
  windowKind: '5h' | 'weekly' | 'unknown';
  windowLabel: string;
  displayName: string;
  remainingFraction: number;
  remainingPercent: number;
  resetCountdownText: string;
  shortCountdownText: string;
}

interface QuotaPoolDTO {
  id: string;
  title: string;
  remainingFraction: number;
  remainingPercent: number;
  resetCountdownText: string;
  tightestWindowKind?: string;
  buckets?: QuotaBucketDTO[];
  models: Array<{
    id: string;
    label: string;
    modelId: string;
  }>;
}

interface LiveSnapshotDTO {
  connected: boolean;
  activeRunningCount?: number;
  hub?: {
    pid: number;
    lsVersion?: string;
  };
  userProfile?: {
    name: string;
    email: string;
    tierName: string;
    tierKind?: 'free' | 'pro' | 'ultra' | 'unknown';
    monthlyReferenceUSD?: number | null;
  };
  sessions: SessionDTO[];
  selectedCascadeId?: string;
  activeContext?: ActiveContextDTO;
  quotaPools: QuotaPoolDTO[];
  proxyConfig: ProxyConfigDTO;
  proxyHealth: ProxyHealthDTO;
  liveError?: string;
  updatedAtISO: string;
}

interface DailyBucketDTO {
  dateKey: string;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  totalTokens: number;
  requestCount: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
  over200kRequestCount?: number;
  over200kTokens?: number;
  over200kPremiumUSD?: number;
}

interface HeatmapCellDTO {
  dateKey: string;
  level: number;
  totalTokens: number;
  requestCount: number;
  estimatedCostUSD: number;
}

interface ModelUsageDTO {
  modelKey: string;
  displayName: string;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  totalTokens: number;
  requestCount: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
  over200kRequestCount?: number;
  over200kTokens?: number;
  over200kPremiumUSD?: number;
}

interface ProjectUsageDTO {
  projectKey: string;
  displayName: string;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  totalTokens: number;
  requestCount: number;
  sessionCount: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
  over200kRequestCount?: number;
  over200kTokens?: number;
  over200kPremiumUSD?: number;
}

interface SessionUsageDTO {
  cascadeId: string;
  title: string;
  projectName?: string;
  clientSource: 'desktop' | 'cli' | 'gemini_cli' | string;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  totalTokens: number;
  requestCount: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
  over200kRequestCount?: number;
  over200kTokens?: number;
  over200kPremiumUSD?: number;
  lastDateKey: string;
}

interface HourlyBucketDTO {
  hour: number;
  inputTokens: number;
  cacheReadTokens: number;
  outputTokens: number;
  totalTokens: number;
  requestCount: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
}

interface ToolUsageSummaryDTO {
  toolName: string;
  category: string;
  callCount: number;
  share: number;
}

interface UsageHistoryDTO {
  recent14Days: DailyBucketDTO[];
  heatmapWeeks: Array<Array<HeatmapCellDTO | null>>;
  totalsByPeriod: Record<PeriodKey, DailyBucketDTO>;
  modelSummariesByPeriod: Record<PeriodKey, ModelUsageDTO[]>;
  projectSummariesByPeriod?: Record<PeriodKey, ProjectUsageDTO[]>;
  sessionSummariesByPeriod?: Record<PeriodKey, SessionUsageDTO[]>;
  hourlyBucketsByPeriod?: Partial<Record<PeriodKey, HourlyBucketDTO[]>>;
  toolSummariesByPeriod?: Partial<Record<PeriodKey, ToolUsageSummaryDTO[]>>;
  subscriptionTier?: {
    tierKind: 'free' | 'pro' | 'ultra' | 'unknown';
    tierName: string;
    monthlyReferenceUSD: number | null;
  };
  proSubscriptionMonthlyUSD: number;
  scannedFilesCount: number;
  desktopArchiveCount?: number;
  cliArchiveCount?: number;
  geminiCLIArchiveCount?: number;
  scannedAtISO: string;
  chartPalette?: string;
}

interface AppState {
  activeTab: TabKey;
  selectedPeriod: PeriodKey;
  breakdownDim: BreakdownDim;
  breakdownSort: 'cost' | 'tokens';
  pinnedCascadeId: string | null;
  displayedCascadeId: string | null;
  selectedHeatmapDate: string | null;
  hoveredBarDate: string | null;
  showNoProxy: boolean;
  breakdownExpanded: boolean;
  stepsExpanded: boolean;
  showAllSteps: boolean;
  expandedPools: Set<string>;
  collapsedCards: Set<string>;
  didAutoScrollHeatmap: boolean;
  live: LiveSnapshotDTO | null;
  usage: UsageHistoryDTO | null;
  chartPalette: string;
  isProbingProxy: boolean;
  isRefreshingLive: boolean;
  isRefreshingUsage: boolean;
  errorBanner: string | null;
  inFlightCount: number;
  liveRequestSeq: number;
}

const COLLAPSED_STORAGE_KEY = 'pilot.mcp.collapsedCards';

function loadCollapsedCards(): Set<string> {
  try {
    const raw = window.localStorage.getItem(COLLAPSED_STORAGE_KEY);
    if (!raw) return new Set<string>();
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      return new Set<string>(parsed.filter((item): item is string => typeof item === 'string'));
    }
  } catch {
    // Ignore storage errors inside restricted webview sandboxes
  }
  return new Set<string>();
}

function saveCollapsedCards(cards: Set<string>): void {
  try {
    window.localStorage.setItem(COLLAPSED_STORAGE_KEY, JSON.stringify(Array.from(cards)));
  } catch {
    // Ignore storage errors inside restricted webview sandboxes
  }
}

const state: AppState = {
  activeTab: 'monitor',
  selectedPeriod: 'days30',
  breakdownDim: 'model',
  breakdownSort: 'cost',
  pinnedCascadeId: null,
  displayedCascadeId: null,
  selectedHeatmapDate: null,
  hoveredBarDate: null,
  showNoProxy: false,
  breakdownExpanded: false,
  stepsExpanded: false,
  showAllSteps: false,
  expandedPools: new Set<string>(),
  collapsedCards: loadCollapsedCards(),
  didAutoScrollHeatmap: false,
  live: null,
  usage: null,
  chartPalette: 'morandi-classic',
  isProbingProxy: false,
  isRefreshingLive: false,
  isRefreshingUsage: false,
  errorBanner: null,
  inFlightCount: 0,
  liveRequestSeq: 0,
};

const PALETTE = [
  'var(--chart-1)',
  'var(--chart-2)',
  'var(--chart-3)',
  'var(--chart-4)',
  'var(--chart-5)',
  'var(--chart-6)',
];

const CTX_PALETTE = [
  'var(--ctx-1)',
  'var(--ctx-2)',
  'var(--ctx-3)',
  'var(--ctx-4)',
  'var(--ctx-5)',
  'var(--ctx-6)',
  'var(--ctx-7)',
  'var(--ctx-8)',
  'var(--ctx-9)',
  'var(--ctx-10)',
];

function currentLang(): ResolvedLang {
  return resolveLanguage(state.live?.proxyConfig?.resolvedLanguage);
}

function tr(zhHans: string, en: string): string {
  return t(zhHans, en, currentLang());
}

function tr4(zhHans: string, zhHant: string, en: string, ru: string): string {
  return t4(zhHans, zhHant, en, ru, currentLang());
}

function getPeriodLabels(): Array<{ key: PeriodKey; label: string }> {
  return [
    { key: 'today', label: tr('今日', 'Today') },
    { key: 'days7', label: tr('近 7 天', '7 Days') },
    { key: 'days30', label: tr('近 30 天', '30 Days') },
    { key: 'all', label: tr('全部', 'All') },
  ];
}

function getActiveTabCardIds(): string[] {
  if (state.activeTab === 'monitor') {
    return state.live?.connected ? ['proxy', 'context', 'quota'] : ['proxy', 'context'];
  }
  return ['heatmap', 'daily', 'models'];
}

function hasStepsCard(): boolean {
  return state.activeTab === 'monitor'
    && Boolean(state.live?.connected)
    && (state.live?.activeContext?.recentSteps?.length ?? 0) > 0;
}

function isAllActiveCardsCollapsed(): boolean {
  const ids = getActiveTabCardIds();
  const persistedCollapsed = ids.length > 0 && ids.every((id) => state.collapsedCards.has(id));
  if (!hasStepsCard()) return persistedCollapsed;
  return persistedCollapsed && !state.stepsExpanded;
}

function collapseChevron(cardId: string, collapsed: boolean): string {
  return `<button type="button" class="collapse-btn" data-action="toggle-card" data-card-id="${escapeHtml(cardId)}" aria-expanded="${collapsed ? 'false' : 'true'}" title="${collapsed ? tr('展开面板', 'Expand panel') : tr('收起面板', 'Collapse panel')}">▾</button>`;
}

const app = new App({ name: 'Antigravity Pilot', version: '0.2.3' }, {});

type HostStyleVariables = Parameters<typeof applyHostStyleVariables>[0];

const VALID_PALETTES = new Set([
  'morandi-classic',
  'morandi-warm',
  'morandi-nordic',
  'system-vibrant',
]);

function applyPalette(raw?: string) {
  const next = raw && VALID_PALETTES.has(raw) ? raw : 'morandi-classic';
  if (document.documentElement.getAttribute('data-palette') !== next) {
    document.documentElement.setAttribute('data-palette', next);
  }
}

function applyTheme(theme?: string, variables?: HostStyleVariables) {
  if (theme) {
    applyDocumentTheme(theme as 'light' | 'dark');
    document.documentElement.setAttribute('data-theme', theme);
  }
  if (variables) {
    applyHostStyleVariables(variables);
  }
}

app.ontoolinput = ({ arguments: args }) => {
  if (args && typeof args === 'object') {
    if (typeof args.cascadeId === 'string' && args.cascadeId) {
      state.pinnedCascadeId = args.cascadeId;
    }
    if (typeof args.period === 'string' && ['today', 'days7', 'days30', 'all'].includes(args.period)) {
      state.selectedPeriod = args.period as PeriodKey;
    }
  }
  render();
};

app.ontoolresult = (result) => {
  const sc = (result?.structuredContent ?? {}) as Record<string, unknown>;
  if (sc.initialTab === 'monitor' || sc.initialTab === 'usage') {
    state.activeTab = sc.initialTab;
  }
  if (typeof sc.initialPeriod === 'string' && ['today', 'days7', 'days30', 'all'].includes(sc.initialPeriod)) {
    state.selectedPeriod = sc.initialPeriod as PeriodKey;
  }
  if (sc.live && typeof sc.live === 'object') {
    state.live = sc.live as LiveSnapshotDTO;
    state.displayedCascadeId = state.live.selectedCascadeId ?? null;
    if (state.live.proxyConfig?.chartPalette) {
      state.chartPalette = state.live.proxyConfig.chartPalette;
    }
  }
  if (sc.usage && typeof sc.usage === 'object') {
    state.usage = sc.usage as UsageHistoryDTO;
    if (state.usage.chartPalette) {
      state.chartPalette = state.usage.chartPalette;
    }
  }
  state.errorBanner = result?.isError
    ? tr('工具调用返回异常，请点击刷新重试。', 'Tool call returned an error. Click Refresh to retry.')
    : null;
  render();
};

app.onhostcontextchanged = (ctx) => {
  applyTheme(ctx.theme, ctx.styles?.variables);
};

async function callServerToolSafe(name: string, args: Record<string, unknown>): Promise<Record<string, unknown> | null> {
  const caps = app.getHostCapabilities();
  if (!caps?.serverTools || state.inFlightCount >= 3) {
    return null;
  }
  state.inFlightCount += 1;
  try {
    const res = await app.callServerTool({ name, arguments: args });
    if (res.isError) {
      state.errorBanner = tr('刷新数据时服务端返回错误。', 'Server returned an error while refreshing data.');
      return null;
    }
    state.errorBanner = null;
    return (res.structuredContent ?? null) as Record<string, unknown> | null;
  } catch (err) {
    state.errorBanner = err instanceof Error ? err.message : String(err);
    return null;
  } finally {
    state.inFlightCount = Math.max(0, state.inFlightCount - 1);
  }
}

async function refreshLive(includeInternetCheck: boolean, force = false) {
  if (!force && state.isRefreshingLive) return;
  state.liveRequestSeq += 1;
  const seq = state.liveRequestSeq;
  state.isRefreshingLive = true;
  render();
  const data = await callServerToolSafe('pilot_get_live_snapshot', {
    ...(state.pinnedCascadeId ? { cascadeId: state.pinnedCascadeId } : {}),
    includeInternetCheck,
  });
  if (seq !== state.liveRequestSeq) return;
  state.isRefreshingLive = false;
  if (data) {
    state.live = data as unknown as LiveSnapshotDTO;
    state.displayedCascadeId = state.live.selectedCascadeId ?? null;
    if (state.live.proxyConfig?.chartPalette) {
      state.chartPalette = state.live.proxyConfig.chartPalette;
    }
  }
  render();
}

async function runProxyProbe() {
  if (state.isProbingProxy) return;
  state.isProbingProxy = true;
  render();
  const data = await callServerToolSafe('pilot_probe_proxy', {});
  state.isProbingProxy = false;
  if (data && state.live) {
    if (data.proxyConfig) {
      state.live.proxyConfig = data.proxyConfig as ProxyConfigDTO;
      if (state.live.proxyConfig.chartPalette) {
        state.chartPalette = state.live.proxyConfig.chartPalette;
      }
    }
    if (data.proxyHealth) state.live.proxyHealth = data.proxyHealth as ProxyHealthDTO;
  }
  render();
}

async function refreshUsage() {
  if (state.isRefreshingUsage) return;
  state.isRefreshingUsage = true;
  render();
  const data = await callServerToolSafe('pilot_get_usage_history', {});
  state.isRefreshingUsage = false;
  if (data) {
    state.usage = data as unknown as UsageHistoryDTO;
    if (state.usage.chartPalette) {
      state.chartPalette = state.usage.chartPalette;
    }
  }
  render();
}

function escapeHtml(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function compactTokens(n: number): string {
  if (n >= 1_000_000_000) return `${(n / 1_000_000_000).toFixed(2)}B`;
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(2)}M`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(1)}K`;
  return String(Math.max(0, Math.round(n)));
}

function compactTokensShort(n: number): string {
  if (n >= 1_000_000_000) return `${(n / 1_000_000_000).toFixed(1)}B`;
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
  if (n >= 1_000) return `${Math.round(n / 1_000)}K`;
  return String(Math.max(0, Math.round(n)));
}

function formatUSD(v: number): string {
  if (v > 0 && v < 0.01) return `$${v.toFixed(4)}`;
  return `$${v.toFixed(2)}`;
}

function healthLevelClass(level: ProxyHealthDTO['level']): 'ok' | 'warn' | 'err' {
  if (level === 'healthy') return 'ok';
  if (level === 'degraded') return 'warn';
  return 'err';
}

function stepBadge(val: boolean | null): string {
  if (val === true) return '<span class="step-mark pass">✓</span>';
  if (val === false) return '<span class="step-mark fail">✕</span>';
  return '<span class="step-mark wait">•</span>';
}

function renderTopBar(): string {
  const live = state.live;
  const connected = live?.connected ?? false;
  const lsVersion = live?.hub?.lsVersion ? `v${escapeHtml(live.hub.lsVersion)}` : '';
  const pidText = live?.hub?.pid ? `PID ${live.hub.pid}` : '';
  const lsJoined = [lsVersion, pidText].filter(Boolean).join(' · ');
  const connText = connected
    ? tr4(
        `已连接 Local LS ${lsJoined}`,
        `已連線 Local LS ${lsJoined}`,
        `Connected Local LS ${lsJoined}`,
        `Подключён Local LS ${lsJoined}`
      )
    : tr('等待 Antigravity 运行', 'Waiting for Antigravity');
  const activeCount = live?.activeRunningCount ?? 0;
  const runningPill = connected && activeCount > 0
    ? `<span class="pill ok">● ${tr4(`${activeCount} 运行中`, `${activeCount} 執行中`, `${activeCount} running`, `${activeCount} активн.`)}</span>`
    : '';
  const userPill = live?.userProfile?.email
    ? `<span class="pill">${escapeHtml(live.userProfile.email)} · ${escapeHtml(live.userProfile.tierName)}</span>`
    : '';

  const isBusy = state.isRefreshingLive || state.isRefreshingUsage;
  const allCollapsed = isAllActiveCardsCollapsed();

  return `
    <div class="topbar">
      <div class="brand-status">
        <span class="status-dot ${connected ? 'ok' : ''}"></span>
        <span class="status-label">${connText}</span>
        ${runningPill}
        ${userPill}
      </div>
      <div class="topbar-controls">
        <div class="segmented" role="tablist">
          <button type="button" data-action="tab" data-tab="monitor" class="${state.activeTab === 'monitor' ? 'active' : ''}">${tr('实时监控', 'Live Monitor')}</button>
          <button type="button" data-action="tab" data-tab="usage" class="${state.activeTab === 'usage' ? 'active' : ''}">${tr('用量与账单', 'Usage & Billing')}</button>
        </div>
        <button type="button" class="btn" data-action="toggle-all-cards">
          ${allCollapsed ? tr('全部展开', 'Expand All') : tr('全部收起', 'Collapse All')}
        </button>
        <button type="button" class="btn" data-action="refresh-all" ${isBusy ? 'disabled' : ''}>
          ${isBusy ? tr('刷新中…', 'Refreshing…') : tr('刷新', 'Refresh')}
        </button>
      </div>
    </div>
  `;
}

function chainNode(title: string, sub: string, val: boolean | null): string {
  const cls = val === true ? 'pass' : val === false ? 'fail' : '';
  return `
    <div class="chain-node ${cls}">
      ${stepBadge(val)}
      <div class="chain-text">
        <span class="chain-title">${escapeHtml(title)}</span>
        <span class="chain-sub">${escapeHtml(sub)}</span>
      </div>
    </div>
  `;
}

function renderProxyCard(live: LiveSnapshotDTO | null): string {
  if (!live) return '';
  const cfg = live.proxyConfig;
  const h = live.proxyHealth;
  const cls = healthLevelClass(h.level);
  const collapsed = state.collapsedCards.has('proxy');

  return `
    <div class="card ${collapsed ? 'is-collapsed' : ''}">
      <div class="card-header collapsible-header" data-collapse-card="proxy">
        <div class="card-title-group">
          ${collapseChevron('proxy', collapsed)}
          <div>
            <h3 class="card-title">${tr('代理健康监控（只读）', 'Proxy Health Monitor (Read-only)')}</h3>
            ${collapsed ? '' : `<div class="muted">${cfg.configExists
              ? tr('同步自 Antigravity Pilot 配置', 'Synced from Antigravity Pilot config')
              : tr('未检测到本地 config.json，使用默认配置探测', 'No local config.json found; probing with defaults')}</div>`}
          </div>
        </div>
        <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
          <span class="pill ${cls}">${escapeHtml(h.summaryTitle)}</span>
          <button type="button" class="btn" data-action="probe-proxy" ${state.isProbingProxy ? 'disabled' : ''}>
            ${state.isProbingProxy ? tr('探测中…', 'Probing…') : tr('三阶重测', 'Re-test')}
          </button>
        </div>
      </div>

      <div class="card-body">
        <div class="kv-grid">
          <div class="kv-item">
            <div class="kv-label">dylib Hook (SOCKS5)</div>
            <div class="kv-val mono">${escapeHtml(cfg.hookProxyURL)}</div>
          </div>
          <div class="kv-item">
            <div class="kv-label">${tr('Env / Chromium 代理', 'Env / Chromium Proxy')}</div>
            <div class="kv-val mono">${escapeHtml(cfg.envProxyURL)}</div>
          </div>
        </div>

        <div class="health-chain">
          ${chainNode('1. TCP', `:${cfg.hookPort}`, h.tcpReachable)}
          <span class="chain-arrow">›</span>
          ${chainNode('2. SOCKS5', '05 01 00', h.socks5HandshakeOK)}
          <span class="chain-arrow">›</span>
          ${(() => {
            const netDetail = h.internetReachable == null
              ? tr('未探测', 'Not probed')
              : (h.internetReachable && h.latencyMs != null ? `${h.latencyMs} ms` : '204');
            return chainNode(tr('3. 外网', '3. Net'), netDetail, h.internetReachable);
          })()}
          <span class="chain-arrow">›</span>
          ${chainNode('ENV', `${cfg.envScheme}:${cfg.envPort}`, h.envPortReachable)}
        </div>

        <div class="muted" style="margin-top:8px;">${escapeHtml(h.detailMessage)}</div>

        <button type="button" class="details-toggle" data-action="toggle-noproxy">
          ${state.showNoProxy
            ? tr('▾ 隐藏 NO_PROXY 绕过规则', '▾ Hide NO_PROXY Bypass Rules')
            : tr('▸ 查看 NO_PROXY 绕过规则', '▸ Show NO_PROXY Bypass Rules')}
        </button>
        ${state.showNoProxy ? `<div class="details-box mono">${escapeHtml(cfg.noProxy)}</div>` : ''}
      </div>
    </div>
  `;
}

function formatSessionOption(s: SessionDTO): string {
  const runMark = s.isRunning ? '● ' : '';
  const isSub = (s.nestingDepth ?? 0) > 0 || (Boolean(s.parentConversationId) && s.parentConversationId !== s.id);
  if (isSub) {
    const role = s.agentRole || tr('子代理', 'Subagent');
    const isShortFallback = s.title.toLowerCase() === s.id.slice(0, 8).toLowerCase();
    if (isShortFallback && s.agentRole) {
      return `${runMark}↳ ${role}`;
    }
    return `${runMark}↳ [${role}] ${s.title}`;
  }
  if (s.workspaceName) {
    return `${runMark}[${s.workspaceName}] ${s.title}`;
  }
  return `${runMark}${s.title}`;
}

function renderContextCard(live: LiveSnapshotDTO | null): string {
  if (!live) return '';
  const collapsed = state.collapsedCards.has('context');

  if (!live.connected) {
    return `
      <div class="card ${collapsed ? 'is-collapsed' : ''}">
        <div class="card-header collapsible-header" data-collapse-card="context">
          <div class="card-title-group">
            ${collapseChevron('context', collapsed)}
            <h3 class="card-title">${tr('当前会话上下文', 'Active Session Context')}</h3>
          </div>
          <span class="pill">${tr('未连接', 'Offline')}</span>
        </div>
        <div class="card-body empty-box" style="padding:14px 8px;">
          <div style="font-weight:600;margin-bottom:4px;color:var(--text-primary);">${tr('暂未连接到本地 Language Server', 'Not Connected to Local Language Server')}</div>
          <div class="muted">${tr('请确认 Antigravity 已完成初始化；应用内看板会自动发现当前会话与配额。', 'Ensure Antigravity has finished initializing; the dashboard discovers sessions & quotas automatically.')}</div>
        </div>
      </div>
    `;
  }

  const sessions = live.sessions ?? [];
  const autoLabel = `${tr('自动（最新会话）', 'Auto (Latest)')}${sessions[0] ? ` · ${sessions[0].title}` : ''}`;
  const selectHtml = sessions.length > 0
    ? `<select class="select" data-action="select-session">
        <option value="" ${!state.pinnedCascadeId ? 'selected' : ''}>${escapeHtml(autoLabel)}</option>
        ${sessions.map((s) => `<option value="${escapeHtml(s.id)}" ${s.id === state.pinnedCascadeId ? 'selected' : ''}>${escapeHtml(formatSessionOption(s))}</option>`).join('')}
      </select>`
    : '';

  const ctx = live.activeContext;
  if (!ctx) {
    return `
      <div class="card ${collapsed ? 'is-collapsed' : ''}">
        <div class="card-header collapsible-header" data-collapse-card="context">
          <div class="card-title-group">
            ${collapseChevron('context', collapsed)}
            <h3 class="card-title">${tr('当前会话上下文', 'Active Session Context')}</h3>
          </div>
          ${collapsed ? '' : selectHtml}
        </div>
        <div class="card-body">
          <div class="muted">${tr('当前选定会话暂无模型调用记录。', 'No model usage recorded in the selected session.')}</div>
        </div>
      </div>
    `;
  }

  const pct = Math.min(100, Math.max(0, Math.round(ctx.usageFraction * 100)));
  const r = 27;
  const circ = 2 * Math.PI * r;
  const dashOffset = circ * (1 - Math.min(1, Math.max(0, ctx.usageFraction)));
  const gaugeColor = ctx.usageFraction >= 0.85 ? 'var(--danger)' : ctx.usageFraction >= 0.65 ? 'var(--warning)' : 'var(--accent)';

  const limit = Math.max(1, ctx.contextLimitTokens);
  const cachePct = Math.min(100, (ctx.cacheReadTokens / limit) * 100);
  const inputPct = Math.min(100 - cachePct, (ctx.inputTokens / limit) * 100);
  const cacheRate = Math.round(ctx.cacheHitRatio * 100);

  const avgTtftSub = ctx.sessionAvgTTFTSec != null
    ? tr4(`均 ${ctx.sessionAvgTTFTSec.toFixed(2)} s`, `均 ${ctx.sessionAvgTTFTSec.toFixed(2)} s`, `Avg ${ctx.sessionAvgTTFTSec.toFixed(2)} s`, `Ср. ${ctx.sessionAvgTTFTSec.toFixed(2)} s`)
    : '';
  const avgTpsSub = ctx.sessionAvgTokensPerSecond != null
    ? tr4(`均 ${ctx.sessionAvgTokensPerSecond.toFixed(1)} t/s`, `均 ${ctx.sessionAvgTokensPerSecond.toFixed(1)} t/s`, `Avg ${ctx.sessionAvgTokensPerSecond.toFixed(1)} t/s`, `Ср. ${ctx.sessionAvgTokensPerSecond.toFixed(1)} t/s`)
    : '';
  const stepCount = ctx.sessionStepCount ?? 1;
  const sessionCostSub = tr4(`共 ${stepCount} 步`, `共 ${stepCount} 步`, `${stepCount} steps`, `${stepCount} шаг.`);
  const thkRepSub = `${tr4('思/答', '思/答', 'Thk/Rep', 'Мыс/Отв')} ${compactTokensShort(ctx.thinkingOutputTokens)}/${compactTokensShort(ctx.responseOutputTokens)}`;

  const compactionCount = ctx.compactionCount ?? 0;
  const compactionTitle = tr4(
    `本会话累计发生 ${compactionCount} 次上下文压缩`,
    `本工作階段累計發生 ${compactionCount} 次上下文壓縮`,
    `${compactionCount} context compaction(s) in this session`,
    `Сжатий контекста в сессии: ${compactionCount}`
  );
  const compactionBadge = compactionCount > 0
    ? `<span class="tag-badge compaction" title="${escapeHtml(compactionTitle)}">${tr4(
        `压缩 ×${compactionCount}`,
        `壓縮 ×${compactionCount}`,
        `Compact ×${compactionCount}`,
        `Сжатие ×${compactionCount}`
      )}</span>`
    : '';

  const modelTraces = ctx.modelTraces ?? [];
  const tracesHtml = modelTraces.length >= 2
    ? `
      <div class="model-traces-row">
        <span class="model-traces-label">${tr('多模型轨迹', 'Models Used')}</span>
        <div class="model-traces-chips">
          ${modelTraces.map((m, idx) => {
            const color = PALETTE[idx % PALETTE.length];
            const tip = tr4(
              `${m.modelDisplayName}：${m.stepCount} 步 · 峰值 ${compactTokens(m.peakContextTokens)} · ${formatUSD(m.estimatedCostUSD)}`,
              `${m.modelDisplayName}：${m.stepCount} 步 · 峰值 ${compactTokens(m.peakContextTokens)} · ${formatUSD(m.estimatedCostUSD)}`,
              `${m.modelDisplayName}: ${m.stepCount} steps · Peak ${compactTokens(m.peakContextTokens)} · ${formatUSD(m.estimatedCostUSD)}`,
              `${m.modelDisplayName}: ${m.stepCount} шаг. · Пик ${compactTokens(m.peakContextTokens)} · ${formatUSD(m.estimatedCostUSD)}`
            );
            return `
              <span class="model-trace-chip" title="${escapeHtml(tip)}">
                <span class="dot" style="background:${color};flex-shrink:0;"></span>
                <span class="model-trace-name">${escapeHtml(m.modelDisplayName)}</span>
                <span class="model-trace-meta mono">${m.stepCount}× · ${compactTokensShort(m.peakContextTokens)} · ${formatUSD(m.estimatedCostUSD)}</span>
              </span>
            `;
          }).join('')}
        </div>
      </div>
    `
    : '';

  const breakdown = ctx.contextBreakdown ?? [];
  const top3Summary = breakdown.slice(0, 3).map((b) => `${escapeHtml(b.label)} ${Math.round(b.fraction * 100)}%`).join(' · ');
  const breakdownHtml = breakdown.length > 0
    ? `
      <div class="ctx-breakdown-wrap">
        <div class="ctx-breakdown-bar">
          ${breakdown.map((b) => {
            const color = CTX_PALETTE[b.colorIndex % CTX_PALETTE.length];
            const wPct = Math.max(1.2, b.fraction * 100);
            return `<div class="ctx-breakdown-seg" style="width:${wPct.toFixed(2)}%;background:${color}" title="${escapeHtml(b.label)}: ${compactTokens(b.tokens)}"></div>`;
          }).join('')}
        </div>
        <button type="button" class="details-toggle" data-action="toggle-breakdown">
          ${state.breakdownExpanded ? '▾' : '▸'} ${tr('上下文构成', 'Context Breakdown')}${!state.breakdownExpanded && top3Summary ? ` · ${top3Summary}` : ''}
        </button>
        ${state.breakdownExpanded ? `
          <div class="ctx-breakdown-grid">
            ${breakdown.map((b) => {
              const color = CTX_PALETTE[b.colorIndex % CTX_PALETTE.length];
              return `
                <div class="ctx-breakdown-item">
                  <span class="dot" style="background:${color};flex-shrink:0;"></span>
                  <span class="ctx-breakdown-name">${escapeHtml(b.label)}</span>
                  <span class="mono" style="font-weight:600;flex-shrink:0;">${compactTokens(b.tokens)} · ${Math.round(b.fraction * 100)}%</span>
                </div>
              `;
            }).join('')}
          </div>
        ` : ''}
      </div>
    `
    : '';

  return `
    <div class="card ${collapsed ? 'is-collapsed' : ''}">
      <div class="card-header collapsible-header" data-collapse-card="context">
        <div class="card-title-group">
          ${collapseChevron('context', collapsed)}
          <h3 class="card-title">${tr('当前会话上下文', 'Active Session Context')}</h3>
          ${compactionBadge}
        </div>
        ${collapsed
          ? `<span class="pill">${escapeHtml(ctx.modelDisplayName)} · ${pct}%</span>`
          : selectHtml}
      </div>

      <div class="card-body">
        <div class="context-hero">
          <div class="gauge-wrap">
            <svg viewBox="0 0 68 68" width="68" height="68">
              <circle cx="34" cy="34" r="${r}" fill="none" stroke="var(--bg-tertiary)" stroke-width="6" />
              <circle cx="34" cy="34" r="${r}" fill="none" stroke="${gaugeColor}" stroke-width="6"
                stroke-linecap="round" stroke-dasharray="${circ.toFixed(2)}" stroke-dashoffset="${dashOffset.toFixed(2)}"
                transform="rotate(-90 34 34)" />
            </svg>
            <div class="gauge-label">${pct}%</div>
          </div>

          <div class="context-main">
            <div class="context-top">
              <span style="font-weight:600;">${escapeHtml(ctx.modelDisplayName)}</span>
              <span class="mono" style="font-size:12px;font-weight:600;">${compactTokens(ctx.activeContextTokens)} / ${compactTokens(ctx.contextLimitTokens)}</span>
            </div>
            <div class="stacked-bar">
              <div class="bar-cache" style="width:${cachePct.toFixed(2)}%"></div>
              <div class="bar-input" style="width:${inputPct.toFixed(2)}%"></div>
            </div>
            <div class="legend-row">
              <span class="legend-item"><span class="dot" style="background:var(--accent)"></span>${tr('缓存命中', 'Cached')} ${compactTokens(ctx.cacheReadTokens)}</span>
              <span class="legend-item"><span class="dot" style="background:var(--warning)"></span>${tr('新增输入', 'New In')} ${compactTokens(ctx.inputTokens)}</span>
              <span class="legend-item"><span class="dot" style="background:var(--success)"></span>${tr('输出', 'Output')} ${compactTokens(ctx.outputTokens)}</span>
            </div>
          </div>
        </div>

        <div class="metrics-grid">
          <div class="metric-cell">
            <div class="metric-title">${tr('缓存命中率', 'Cache Hit Rate')}</div>
            <div class="metric-value">${cacheRate}%</div>
            <div class="metric-sub">${thkRepSub}</div>
          </div>
          <div class="metric-cell">
            <div class="metric-title">${tr('首字延迟 (TTFT)', 'TTFT')}</div>
            <div class="metric-value">${ctx.timeToFirstTokenSec != null ? `${ctx.timeToFirstTokenSec.toFixed(2)} s` : '--'}</div>
            ${avgTtftSub ? `<div class="metric-sub">${avgTtftSub}</div>` : ''}
          </div>
          <div class="metric-cell">
            <div class="metric-title">${tr('输出速度', 'Output Speed')}</div>
            <div class="metric-value">${ctx.tokensPerSecond != null ? `${ctx.tokensPerSecond.toFixed(1)} tok/s` : '--'}</div>
            ${avgTpsSub ? `<div class="metric-sub">${avgTpsSub}</div>` : ''}
          </div>
          <div class="metric-cell">
            <div class="metric-title">${tr('本会话费用', 'Session Cost')}</div>
            <div class="metric-value">${formatUSD(ctx.sessionTotalCostUSD ?? 0)}</div>
            <div class="metric-sub">${sessionCostSub}</div>
          </div>
        </div>

        ${tracesHtml}
        ${breakdownHtml}
      </div>
    </div>
  `;
}

function renderQuotaCard(live: LiveSnapshotDTO | null): string {
  if (!live || !live.connected) return '';
  const pools = live.quotaPools ?? [];
  const collapsed = state.collapsedCards.has('quota');
  const firstPool = pools[0];
  const firstColor = firstPool
    ? (firstPool.remainingPercent <= 15 ? 'err' : firstPool.remainingPercent <= 35 ? 'warn' : 'ok')
    : '';

  return `
    <div class="card ${collapsed ? 'is-collapsed' : ''}">
      <div class="card-header collapsible-header" data-collapse-card="quota">
        <div class="card-title-group">
          ${collapseChevron('quota', collapsed)}
          <h3 class="card-title">${tr4(
            `模型共享配额池（${pools.length} 组）`,
            `模型共享配額池（${pools.length} 組）`,
            `Shared Model Quota Pools (${pools.length})`,
            `Пулы квот моделей (${pools.length})`
          )}</h3>
        </div>
        ${collapsed && firstPool
          ? `<span class="pill ${firstColor}">${escapeHtml(firstPool.title)} · ${firstPool.remainingPercent}%</span>`
          : ''}
      </div>
      <div class="card-body">
        ${pools.length === 0
          ? `<div class="muted">${tr('暂未获取到模型配额信息。', 'No model quota information available yet.')}</div>`
          : `<div class="pool-list">
              ${pools.map((p) => {
                const barColor = p.remainingPercent <= 15 ? 'var(--danger)' : p.remainingPercent <= 35 ? 'var(--warning)' : 'var(--success)';
                const expanded = state.expandedPools.has(p.id);
                const buckets = p.buckets ?? [];
                const dualHtml = buckets.length >= 2
                  ? `<div class="dual-buckets">
                      ${buckets.slice(0, 2).map((b) => {
                        const bColor = b.remainingPercent <= 15 ? 'var(--danger)' : b.remainingPercent <= 35 ? 'var(--warning)' : 'var(--success)';
                        return `
                          <div class="bucket-col">
                            <div class="bucket-head">
                              <span class="bucket-label">${escapeHtml(b.windowLabel)}</span>
                              <span class="bucket-cd">${escapeHtml(b.shortCountdownText)}</span>
                              <span class="pool-pct" style="color:${bColor}">${b.remainingPercent}%</span>
                            </div>
                            <div class="linear-track">
                              <div class="linear-fill" style="width:${Math.min(100, Math.max(0, b.remainingPercent))}%;background:${bColor}"></div>
                            </div>
                          </div>
                        `;
                      }).join('')}
                    </div>`
                  : `<div class="linear-track">
                      <div class="linear-fill" style="width:${Math.min(100, Math.max(0, p.remainingPercent))}%;background:${barColor}"></div>
                    </div>`;

                return `
                  <div class="pool-item">
                    <div class="pool-row">
                      <span class="pool-title" title="${escapeHtml(p.title)}">${escapeHtml(p.title)}</span>
                      ${buckets.length < 2 ? `
                        <div class="pool-meta">
                          <span class="muted">${escapeHtml(p.resetCountdownText)}</span>
                          <span class="pool-pct" style="color:${barColor}">${p.remainingPercent}%</span>
                        </div>
                      ` : ''}
                    </div>
                    ${dualHtml}
                    ${p.models.length > 1 ? `
                      <button type="button" class="details-toggle" data-action="toggle-pool" data-pool-id="${escapeHtml(p.id)}">
                        ${expanded ? '▾' : '▸'} ${tr4(
                          `包含 ${p.models.length} 个模型档位`,
                          `包含 ${p.models.length} 個模型檔位`,
                          `Includes ${p.models.length} model tiers`,
                          `Моделей в пуле: ${p.models.length}`
                        )}
                      </button>
                      ${expanded ? `<div class="details-box">${escapeHtml(p.models.map((m) => m.label).join(' · '))}</div>` : ''}
                    ` : ''}
                  </div>
                `;
              }).join('')}
            </div>`
        }
      </div>
    </div>
  `;
}

function renderStepsCard(live: LiveSnapshotDTO | null): string {
  const ctx = live?.activeContext;
  const steps = ctx?.recentSteps ?? [];
  if (!live || !live.connected || !ctx || steps.length === 0) return '';

  const collapsed = !state.stepsExpanded;
  const stepCount = ctx.sessionStepCount ?? steps.length;
  const avgTps = ctx.sessionAvgTokensPerSecond != null ? `${ctx.sessionAvgTokensPerSecond.toFixed(1)} tok/s` : '--';
  const totalCost = formatUSD(ctx.sessionTotalCostUSD ?? 0);
  const anomalyCount = ctx.anomalyStepCount ?? 0;
  const visibleSteps = state.showAllSteps ? steps : steps.slice(0, 20);

  return `
    <div class="card ${collapsed ? 'is-collapsed' : ''}">
      <div class="card-header collapsible-header" data-action="toggle-steps">
        <div class="card-title-group">
          <button type="button" class="collapse-btn" data-action="toggle-steps" aria-expanded="${!collapsed}">▾</button>
          <h3 class="card-title">${tr4(
            `调用步骤明细（${stepCount} 步 · 均速 ${avgTps} · ${totalCost}）`,
            `呼叫步驟明細（${stepCount} 步 · 均速 ${avgTps} · ${totalCost}）`,
            `Step Details (${stepCount} steps · Avg ${avgTps} · ${totalCost})`,
            `Шаги вызовов (${stepCount} · Ср. ${avgTps} · ${totalCost})`
          )}</h3>
        </div>
        ${anomalyCount > 0 ? `<span class="pill warn">${tr4(`${anomalyCount} 异常`, `${anomalyCount} 異常`, `${anomalyCount} anomaly`, `${anomalyCount} сбоев`)}</span>` : ''}
      </div>
      <div class="card-body">
        <div class="steps-table">
          <div class="step-head">
            <span>#</span>
            <span>${tr('模型', 'Model')}</span>
            <span style="text-align:right;">${tr('上下文', 'Context')}</span>
            <span class="step-col-out" style="text-align:right;">${tr('输出', 'Output')}</span>
            <span style="text-align:right;">TTFT / TPS</span>
            <span style="text-align:right;">${tr('费用', 'Cost')}</span>
          </div>
          ${visibleSteps.map((s) => {
            const rowCls = s.anomalyKind ? 'is-anomaly' : s.isCompactionStep ? 'is-compaction' : '';
            const ttftStr = s.timeToFirstTokenSec != null ? `${s.timeToFirstTokenSec.toFixed(1)}s` : '--';
            const tpsStr = s.tokensPerSecond != null ? `${s.tokensPerSecond.toFixed(0)}` : '--';
            return `
              <div class="step-row ${rowCls}" title="${escapeHtml(s.anomalyExcerpt ?? '')}">
                <span class="mono" style="color:var(--text-tertiary)">${s.stepNumber}</span>
                <span style="display:flex;align-items:center;gap:4px;min-width:0;">
                  <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${escapeHtml(s.modelDisplayName)}</span>
                  ${s.isCompactionStep ? `<span class="tag-badge">${tr('压缩', 'Compact')}</span>` : ''}
                  ${s.anomalyLabel ? `<span class="tag-badge warn">${escapeHtml(s.anomalyLabel)}</span>` : ''}
                </span>
                <span class="mono" style="text-align:right;">${compactTokens(s.activeContextTokens)}</span>
                <span class="mono step-col-out" style="text-align:right;color:var(--text-secondary);">${compactTokens(s.outputTokens)}</span>
                <span class="mono" style="text-align:right;color:var(--text-secondary);">${ttftStr} · ${tpsStr}/s</span>
                <span class="mono" style="text-align:right;font-weight:600;">${formatUSD(s.estimatedCostUSD)}</span>
              </div>
            `;
          }).join('')}
          ${steps.length > 20 && !state.showAllSteps ? `
            <button type="button" class="details-toggle" data-action="show-all-steps">
              ${tr4(`显示全部最近 ${steps.length} 步`, `顯示全部最近 ${steps.length} 步`, `Show all ${steps.length} recent steps`, `Показать все ${steps.length} шагов`)}
            </button>
          ` : ''}
        </div>
      </div>
    </div>
  `;
}

function buildMonthLabels(weeks: Array<Array<HeatmapCellDTO | null>>): Array<{ col: number; label: string }> {
  const names = getMonthNames(currentLang());

  const labels: Array<{ col: number; label: string }> = [];
  let prevMonth = -1;

  for (let ci = 0; ci < weeks.length; ci += 1) {
    const firstCell = weeks[ci].find((c): c is HeatmapCellDTO => c != null);
    if (!firstCell) continue;
    const monthNum = Number.parseInt(firstCell.dateKey.slice(5, 7), 10);
    if (!Number.isFinite(monthNum) || monthNum < 1 || monthNum > 12) continue;
    if (monthNum !== prevMonth) {
      labels.push({ col: ci, label: names[monthNum - 1] });
      prevMonth = monthNum;
    }
  }

  if (labels.length >= 2 && labels[0].col === 0 && labels[1].col <= 2) {
    labels.shift();
  }
  return labels;
}

function heatmapFill(level: number): string {
  switch (level) {
    case 0: return 'var(--heatmap-0)';
    case 1: return 'var(--heatmap-1)';
    case 2: return 'var(--heatmap-2)';
    case 3: return 'var(--heatmap-3)';
    default: return 'var(--heatmap-4)';
  }
}

function resolveTierCostSubtitle(usage: UsageHistoryDTO, totalCostUSD: number): string {
  const liveTier = state.live?.userProfile;
  const tierKind = (liveTier?.tierKind && liveTier.tierKind !== 'unknown')
    ? liveTier.tierKind
    : (usage.subscriptionTier?.tierKind ?? 'unknown');
  const monthlyRef = (liveTier?.monthlyReferenceUSD ?? usage.subscriptionTier?.monthlyReferenceUSD) ?? null;

  if (monthlyRef != null && monthlyRef > 0) {
    const ratio = totalCostUSD / monthlyRef;
    if (tierKind === 'ultra') {
      return tr4(
        `≈ ${ratio.toFixed(1)}x $249.99 Ultra 月费`,
        `≈ ${ratio.toFixed(1)}x $249.99 Ultra 月費`,
        `≈ ${ratio.toFixed(1)}x $249.99 Ultra/mo`,
        `≈ ${ratio.toFixed(1)}x $249.99 Ultra/мес`
      );
    }
    if (tierKind === 'pro') {
      return tr4(
        `≈ ${ratio.toFixed(1)}x $20 Pro 月费`,
        `≈ ${ratio.toFixed(1)}x $20 Pro 月費`,
        `≈ ${ratio.toFixed(1)}x $20 Pro/mo`,
        `≈ ${ratio.toFixed(1)}x $20 Pro/мес`
      );
    }
  }
  if (tierKind === 'free') {
    return tr('Free 档 · 参考 API 单价', 'Free tier · API reference');
  }
  return tr('参考 API 公开单价', 'Est. via public API pricing');
}

function compactBadgeUSD(value: number): string {
  if (value >= 100) return `$${Math.round(value)}`;
  if (value >= 10) return `$${value.toFixed(1)}`;
  return `$${value.toFixed(2)}`;
}

function renderUsageTab(usage: UsageHistoryDTO | null): string {
  if (!usage) {
    return `<div class="card empty-box">${tr('正在加载本地会话用量归档…', 'Loading local session usage archives…')}</div>`;
  }

  const period = state.selectedPeriod;
  const total: DailyBucketDTO = usage.totalsByPeriod[period] ?? {
    dateKey: '',
    inputTokens: 0,
    cacheReadTokens: 0,
    outputTokens: 0,
    totalTokens: 0,
    requestCount: 0,
    estimatedCostUSD: 0,
    cacheSavingsUSD: 0,
    over200kRequestCount: 0,
    over200kTokens: 0,
    over200kPremiumUSD: 0,
  };
  const models = usage.modelSummariesByPeriod[period] ?? [];
  const projects = usage.projectSummariesByPeriod?.[period] ?? [];
  const sessions = usage.sessionSummariesByPeriod?.[period] ?? [];
  const hourlyBuckets = usage.hourlyBucketsByPeriod?.[period] ?? [];
  const tools = usage.toolSummariesByPeriod?.[period] ?? [];

  const promptTotal = total.inputTokens + total.cacheReadTokens;
  const cacheRate = promptTotal > 0 ? Math.round((total.cacheReadTokens / promptTotal) * 100) : 0;
  const cacheBaseSub = tr4(
    `命中 ${compactTokens(total.cacheReadTokens)}`,
    `命中 ${compactTokens(total.cacheReadTokens)}`,
    `Cached ${compactTokens(total.cacheReadTokens)}`,
    `Кэш ${compactTokens(total.cacheReadTokens)}`
  );
  const cacheSaved = total.cacheSavingsUSD ?? 0;
  const grossCost = total.estimatedCostUSD + cacheSaved;
  const discountPct = grossCost > 0 ? Math.round((cacheSaved / grossCost) * 100) : 0;
  const cacheBadge = cacheSaved >= 0.005 ? `<span class="kpi-badge good">-${compactBadgeUSD(cacheSaved)}</span>` : '';

  const overReqs = total.over200kRequestCount ?? 0;
  const overRatePct = total.requestCount > 0 ? Math.round((overReqs / total.requestCount) * 100) : 0;
  const overPrem = total.over200kPremiumUSD ?? 0;
  const callsBadge = overReqs > 0 ? `<span class="kpi-badge warn">&gt;200K ${overRatePct > 0 ? `${overRatePct}%` : ''}</span>` : '';

  const periodLabels = getPeriodLabels();
  const periodLabel = periodLabels.find((p) => p.key === period)?.label ?? period;
  const callsSub = overPrem >= 0.005
    ? `&gt;200K +${formatUSD(overPrem)}`
    : overReqs > 0
      ? `${overReqs} &gt;200K`
      : tr4(
          `${periodLabel} PLANNER 轮次`,
          `${periodLabel} PLANNER 輪次`,
          `${periodLabel} turns`,
          `${periodLabel} шагов`
        );

  const topCostProject = [...projects].sort((a, b) => b.estimatedCostUSD - a.estimatedCostUSD)[0];
  const topProjName = topCostProject
    ? (topCostProject.projectKey === '__unassigned__'
        ? tr4('未绑定工作区', '未綁定工作區', 'Unassigned Workspace', 'Без проекта')
        : topCostProject.displayName)
    : null;

  const costSub = resolveTierCostSubtitle(usage, total.estimatedCostUSD);

  const weeks = usage.heatmapWeeks ?? [];
  let selectedCell: HeatmapCellDTO | null = null;
  for (const col of weeks) {
    for (const c of col) {
      if (c && c.dateKey === state.selectedHeatmapDate) {
        selectedCell = c;
      }
    }
  }

  const cellSize = 13;
  const gap = 3;
  const monthStep = cellSize + gap;
  const selStroke = 1.3;
  const selInset = selStroke / 2;
  const cellRx = 3;
  const svgW = Math.max(1, weeks.length) * monthStep - gap;
  const svgH = 7 * monthStep - gap;
  const monthLabelsHtml = buildMonthLabels(weeks).map((m) => {
    const posStyle = weeks.length >= 2 && m.col >= weeks.length - 1
      ? 'right:0;'
      : `left:${(((m.col * monthStep) / svgW) * 100).toFixed(4)}%;`;
    return `<span class="heatmap-month-label" style="${posStyle}">${m.label}</span>`;
  }).join('');

  const recent = usage.recent14Days ?? [];
  const hoveredDay = recent.find((d) => d.dateKey === state.hoveredBarDate) ?? null;

  const cliCount = usage.cliArchiveCount ?? 0;
  const geminiCount = usage.geminiCLIArchiveCount ?? 0;
  const deskCount = usage.desktopArchiveCount ?? usage.scannedFilesCount;
  const archiveLabel = (cliCount > 0 || geminiCount > 0)
    ? [
        `App ${deskCount}`,
        cliCount > 0 ? `CLI ${cliCount}` : '',
        geminiCount > 0 ? `Gemini ${geminiCount}` : '',
      ].filter(Boolean).join(' · ')
    : tr4(
        `已扫描 ${usage.scannedFilesCount} 个本地会话归档`,
        `已掃描 ${usage.scannedFilesCount} 個本機工作階段歸檔`,
        `${usage.scannedFilesCount} local archives scanned`,
        `Просканировано архивов: ${usage.scannedFilesCount}`
      );

  const heatmapCollapsed = state.collapsedCards.has('heatmap');
  const dailyCollapsed = state.collapsedCards.has('daily');
  const modelsCollapsed = state.collapsedCards.has('models');
  const totalToolCalls = tools.reduce((acc, item) => acc + item.callCount, 0);
  const breakdownRightMeta = state.breakdownDim === 'tool'
    ? (tools.length > 0
        ? tr4(
            `${totalToolCalls} 次调用 · ${tools.length} 种工具`,
            `${totalToolCalls} 次呼叫 · ${tools.length} 種工具`,
            `${totalToolCalls} calls · ${tools.length} tools`,
            `${totalToolCalls} вызов. · ${tools.length} инстр.`
          )
        : tr('按调用频次与工具分类统计', 'By call frequency & category'))
    : tr('参考 API 定价估算，非实际扣费', 'Estimated via API pricing, not actual billing');

  return `
    <div class="stack">
      <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;flex-wrap:wrap;">
        <div class="segmented">
          ${periodLabels.map((p) => `<button type="button" data-action="period" data-period="${p.key}" class="${period === p.key ? 'active' : ''}">${p.label}</button>`).join('')}
        </div>
        <span class="muted">${archiveLabel}</span>
      </div>

      <div class="kpi-grid">
        <div class="kpi-card">
          <div class="kpi-title">${tr('总消耗 Token', 'Total Tokens')}</div>
          <div class="kpi-value">${compactTokens(total.totalTokens)}</div>
          <div class="kpi-sub">${tr4(
            `入 ${compactTokens(total.inputTokens)} · 出 ${compactTokens(total.outputTokens)}`,
            `入 ${compactTokens(total.inputTokens)} · 出 ${compactTokens(total.outputTokens)}`,
            `In ${compactTokens(total.inputTokens)} · Out ${compactTokens(total.outputTokens)}`,
            `Вх ${compactTokens(total.inputTokens)} · Вых ${compactTokens(total.outputTokens)}`
          )}</div>
        </div>
        <div class="kpi-card">
          <div class="kpi-title">${tr('缓存命中率', 'Cache Hit Rate')}</div>
          <div class="kpi-value-row"><span class="kpi-value">${cacheRate}%</span>${cacheBadge}</div>
          <div class="kpi-sub">${cacheBaseSub}</div>
        </div>
        <div class="kpi-card">
          <div class="kpi-title">${tr('模型调用次数', 'Model Calls')}</div>
          <div class="kpi-value-row"><span class="kpi-value">${total.requestCount}</span>${callsBadge}</div>
          <div class="kpi-sub">${callsSub}</div>
        </div>
        <div class="kpi-card">
          <div class="kpi-title">${tr('估算 API 账单', 'Est. API Cost')}</div>
          <div class="kpi-value">${formatUSD(total.estimatedCostUSD)}</div>
          <div class="kpi-sub">${costSub}</div>
        </div>
      </div>

      ${(cacheSaved >= 0.005 || overReqs > 0 || topProjName) ? `
        <div class="insight-strip">
          ${cacheSaved >= 0.005 ? `
            <span class="insight-item">
              <span class="tag-badge good">${tr4(`缓存省 ${formatUSD(cacheSaved)}`, `快取省 ${formatUSD(cacheSaved)}`, `Saved ${formatUSD(cacheSaved)}`, `Кэш -${formatUSD(cacheSaved)}`)}</span>
              <span class="muted">${tr4(`原价 ${formatUSD(grossCost)}（省 ${discountPct}%）`, `原價 ${formatUSD(grossCost)}（省 ${discountPct}%）`, `Gross ${formatUSD(grossCost)} (${discountPct}% off)`, `Без кэша ${formatUSD(grossCost)} (-${discountPct}%)`)}</span>
            </span>
          ` : ''}
          ${overReqs > 0 ? `
            <span class="insight-item">
              <span class="tag-badge warn">&gt;200K · ${overReqs} (${overRatePct}%)</span>
              <span class="muted">${overPrem >= 0.005
                ? tr4(`阶梯溢价 +${formatUSD(overPrem)}`, `階梯溢價 +${formatUSD(overPrem)}`, `Tiered +${formatUSD(overPrem)}`, `Доплата +${formatUSD(overPrem)}`)
                : tr4(`${compactTokens(total.over200kTokens ?? 0)} 长上下文`, `${compactTokens(total.over200kTokens ?? 0)} 長上下文`, `${compactTokens(total.over200kTokens ?? 0)} long prompt`, `${compactTokens(total.over200kTokens ?? 0)} длинный промпт`)}</span>
            </span>
          ` : ''}
          ${topCostProject && topProjName ? `
            <button type="button" class="insight-jump" data-action="jump-top-project">
              <span>${tr4(`最耗费项目：${escapeHtml(topProjName)}`, `最耗費專案：${escapeHtml(topProjName)}`, `Top Project: ${escapeHtml(topProjName)}`, `Топ проект: ${escapeHtml(topProjName)}`)}</span>
              <strong>${formatUSD(topCostProject.estimatedCostUSD)}</strong>
            </button>
          ` : ''}
        </div>
      ` : ''}

      ${renderHourlyRhythmStrip(hourlyBuckets)}

      <div class="card ${heatmapCollapsed ? 'is-collapsed' : ''}">
        <div class="card-header collapsible-header" data-collapse-card="heatmap">
          <div class="card-title-group">
            ${collapseChevron('heatmap', heatmapCollapsed)}
            <h3 class="card-title">${tr('近一年 Token 活跃热力图', '1-Year Token Heatmap')}</h3>
          </div>
          <span class="muted">
            ${selectedCell
              ? tr4(
                  `${selectedCell.dateKey}：${compactTokens(selectedCell.totalTokens)} · ${selectedCell.requestCount} 次 · ${formatUSD(selectedCell.estimatedCostUSD)}`,
                  `${selectedCell.dateKey}：${compactTokens(selectedCell.totalTokens)} · ${selectedCell.requestCount} 次 · ${formatUSD(selectedCell.estimatedCostUSD)}`,
                  `${selectedCell.dateKey}: ${compactTokens(selectedCell.totalTokens)} · ${selectedCell.requestCount} req · ${formatUSD(selectedCell.estimatedCostUSD)}`,
                  `${selectedCell.dateKey}: ${compactTokens(selectedCell.totalTokens)} · ${selectedCell.requestCount} вызов. · ${formatUSD(selectedCell.estimatedCostUSD)}`
                )
              : tr('点击方格查看单日明细', 'Click a cell for day details')}
          </span>
        </div>
        <div class="card-body">
          <div class="heatmap-wrap">
            <div class="heatmap-weekdays">
              <span style="grid-row:1">${tr('一', 'M')}</span>
              <span style="grid-row:3">${tr('三', 'W')}</span>
              <span style="grid-row:5">${tr('五', 'F')}</span>
            </div>
            <div class="heatmap-scroll">
              <div class="heatmap-track">
                <div class="heatmap-months">
                  ${monthLabelsHtml}
                </div>
                <svg class="heatmap-svg" viewBox="0 0 ${svgW} ${svgH}">
                  ${weeks.map((col, ci) => col.map((cell, ri) => {
                    if (!cell) return '';
                    const x = ci * monthStep;
                    const y = ri * monthStep;
                    const isSelected = cell.dateKey === state.selectedHeatmapDate;
                    const baseRect = `<rect class="heatmap-cell" data-date="${escapeHtml(cell.dateKey)}" x="${x}" y="${y}" width="${cellSize}" height="${cellSize}" rx="${cellRx}" fill="${heatmapFill(cell.level)}"><title>${cell.dateKey}: ${compactTokens(cell.totalTokens)} (${formatUSD(cell.estimatedCostUSD)})</title></rect>`;
                    if (!isSelected) return baseRect;
                    return `${baseRect}<rect class="heatmap-cell-selected" x="${x + selInset}" y="${y + selInset}" width="${cellSize - selStroke}" height="${cellSize - selStroke}" rx="${cellRx - selInset}" fill="none" stroke="var(--text-primary)" stroke-width="${selStroke}" pointer-events="none" />`;
                  }).join('')).join('')}
                </svg>
              </div>
            </div>
          </div>
          <div class="heatmap-legend">
            <span class="legend-squares">
              <span>${tr('低', 'Less')}</span>
              ${[0, 1, 2, 3, 4].map((lv) => `<span class="legend-sq" style="background:${heatmapFill(lv)}"></span>`).join('')}
              <span>${tr('高', 'More')}</span>
            </span>
            <span>${tr('按本地自然日统计', 'By local calendar day')}</span>
          </div>
        </div>
      </div>

      <div class="card ${dailyCollapsed ? 'is-collapsed' : ''}">
        <div class="card-header collapsible-header" data-collapse-card="daily">
          <div class="card-title-group">
            ${collapseChevron('daily', dailyCollapsed)}
            <h3 class="card-title">${tr('近 14 日 Token 趋势', '14-Day Token Trend')}</h3>
          </div>
          <span class="muted" data-daily-detail>
            ${hoveredDay
              ? `${hoveredDay.dateKey} · ${compactTokens(hoveredDay.totalTokens)} · ${formatUSD(hoveredDay.estimatedCostUSD)}`
              : tr('悬停或点击柱条查看当日详情', 'Hover or click a bar for details')}
          </span>
        </div>
        <div class="card-body">
          ${renderDailyChart(recent)}
        </div>
      </div>

      <div class="card ${modelsCollapsed ? 'is-collapsed' : ''}">
        <div class="card-header collapsible-header" data-collapse-card="models">
          <div class="card-title-group" style="flex-wrap:wrap;">
            ${collapseChevron('models', modelsCollapsed)}
            <div class="segmented" style="margin-left:2px;">
              <button type="button" data-action="breakdown-dim" data-dim="model" class="${state.breakdownDim === 'model' ? 'active' : ''}">${tr('按模型', 'By Model')}</button>
              <button type="button" data-action="breakdown-dim" data-dim="project" class="${state.breakdownDim === 'project' ? 'active' : ''}">${tr('按项目', 'By Project')}</button>
              <button type="button" data-action="breakdown-dim" data-dim="session" class="${state.breakdownDim === 'session' ? 'active' : ''}">${tr('按会话', 'By Session')}</button>
              <button type="button" data-action="breakdown-dim" data-dim="tool" class="${state.breakdownDim === 'tool' ? 'active' : ''}">${tr('工具矩阵', 'Tools')}</button>
            </div>
            ${state.breakdownDim !== 'tool' ? `
              <div class="segmented">
                <button type="button" data-action="breakdown-sort" data-sort="cost" class="${state.breakdownSort === 'cost' ? 'active' : ''}">${tr4('费用', '費用', 'Cost', 'Цена')}</button>
                <button type="button" data-action="breakdown-sort" data-sort="tokens" class="${state.breakdownSort === 'tokens' ? 'active' : ''}">${tr4('Token', 'Token', 'Tokens', 'Токены')}</button>
              </div>
            ` : ''}
          </div>
          <span class="muted">${breakdownRightMeta}</span>
        </div>
        <div class="card-body">
          ${state.breakdownDim === 'model'
            ? renderDonutBreakdown(models.map((m) => ({
                key: m.modelKey,
                displayName: m.displayName,
                totalTokens: m.totalTokens,
                estimatedCostUSD: m.estimatedCostUSD,
                cacheSavingsUSD: m.cacheSavingsUSD ?? 0,
                over200kRequestCount: m.over200kRequestCount ?? 0,
                over200kPremiumUSD: m.over200kPremiumUSD ?? 0,
              })), tr('所选周期暂无模型调用记录。', 'No model usage recorded in this period.'))
            : state.breakdownDim === 'project'
              ? renderDonutBreakdown(projects.map((p) => ({
                  key: p.projectKey,
                  displayName: p.projectKey === '__unassigned__'
                    ? tr4('未绑定工作区', '未綁定工作區', 'Unassigned Workspace', 'Без проекта')
                    : p.displayName,
                  totalTokens: p.totalTokens,
                  estimatedCostUSD: p.estimatedCostUSD,
                  cacheSavingsUSD: p.cacheSavingsUSD ?? 0,
                  sessionCount: p.sessionCount,
                  over200kRequestCount: p.over200kRequestCount ?? 0,
                  over200kPremiumUSD: p.over200kPremiumUSD ?? 0,
                })), tr('所选周期暂无项目用量记录。', 'No project usage recorded in this period.'))
              : state.breakdownDim === 'session'
                ? renderSessionBreakdown(sessions)
                : renderToolBreakdown(tools)}
        </div>
      </div>
    </div>
  `;
}

function renderDailyChart(recent: DailyBucketDTO[]): string {
  if (recent.length === 0) {
    return `<div class="empty-box">${tr('暂无近 14 日用量记录', 'No usage data in the last 14 days')}</div>`;
  }
  const maxVal = Math.max(1, ...recent.map((d) => d.totalTokens));
  const yLabels = [
    compactTokensShort(maxVal),
    compactTokensShort(Math.round(maxVal * 0.5)),
    '0',
  ];

  const colsHtml = recent.map((d) => {
    const pctH = d.totalTokens > 0 ? Math.max(2, (d.totalTokens / maxVal) * 100) : 0;
    const active = d.dateKey === state.hoveredBarDate;
    return `
      <div class="bar-col">
        <button type="button" class="bar-item ${active ? 'active' : ''}" data-bar-date="${escapeHtml(d.dateKey)}" style="height:${pctH.toFixed(2)}%" title="${escapeHtml(d.dateKey)}: ${compactTokens(d.totalTokens)} (${formatUSD(d.estimatedCostUSD)})"></button>
      </div>
    `;
  }).join('');

  const xLabelsHtml = recent.map((d, idx) => {
    const showLabel = recent.length <= 8 || idx % 2 === 0 || idx === recent.length - 1;
    return `<span class="bar-x-label">${showLabel ? escapeHtml(d.dateKey.slice(5)) : ''}</span>`;
  }).join('');

  return `
    <div class="bar-chart">
      <div class="bar-chart-main">
        <div class="bar-y-axis mono">
          ${yLabels.map((lbl) => `<span>${lbl}</span>`).join('')}
        </div>
        <div class="bar-plot">
          <div class="bar-grid">
            <div class="bar-grid-line"></div>
            <div class="bar-grid-line"></div>
            <div class="bar-grid-line"></div>
          </div>
          <div class="bar-cols">${colsHtml}</div>
        </div>
      </div>
      <div class="bar-x-axis mono">${xLabelsHtml}</div>
    </div>
  `;
}

interface DonutItem {
  key: string;
  displayName: string;
  totalTokens: number;
  estimatedCostUSD: number;
  cacheSavingsUSD?: number;
  sessionCount?: number;
  over200kRequestCount?: number;
  over200kPremiumUSD?: number;
}

function renderDonutBreakdown(items: DonutItem[], emptyText: string): string {
  if (items.length === 0) {
    return `<div class="muted">${escapeHtml(emptyText)}</div>`;
  }

  const sorted = [...items].sort((a, b) => {
    if (state.breakdownSort === 'cost') {
      if (Math.abs(a.estimatedCostUSD - b.estimatedCostUSD) > 1e-9) {
        return b.estimatedCostUSD - a.estimatedCostUSD;
      }
      return b.totalTokens - a.totalTokens;
    }
    return b.totalTokens - a.totalTokens;
  });

  let displayed: DonutItem[];
  if (sorted.length <= 6) {
    displayed = sorted;
  } else {
    const top5 = sorted.slice(0, 5);
    const rest = sorted.slice(5);
    const others: DonutItem = {
      key: '__others__',
      displayName: tr4(
        `其他 (${rest.length})`,
        `其他 (${rest.length})`,
        `Others (${rest.length})`,
        `Прочие (${rest.length})`
      ),
      totalTokens: rest.reduce((acc, m) => acc + m.totalTokens, 0),
      estimatedCostUSD: rest.reduce((acc, m) => acc + m.estimatedCostUSD, 0),
      cacheSavingsUSD: rest.reduce((acc, m) => acc + (m.cacheSavingsUSD ?? 0), 0),
      over200kRequestCount: rest.reduce((acc, m) => acc + (m.over200kRequestCount ?? 0), 0),
      over200kPremiumUSD: rest.reduce((acc, m) => acc + (m.over200kPremiumUSD ?? 0), 0),
    };
    displayed = [...top5, others];
  }

  const useCost = state.breakdownSort === 'cost' && displayed.some((m) => m.estimatedCostUSD > 0);
  const weightOf = (m: DonutItem) => (useCost ? Math.max(0.0001, m.estimatedCostUSD) : Math.max(1, m.totalTokens));
  const sumDisplayed = Math.max(0.0001, displayed.reduce((acc, m) => acc + weightOf(m), 0));
  const r = 42;
  const circ = 2 * Math.PI * r;
  let offset = 0;

  const slices = displayed.map((m, idx) => {
    const frac = weightOf(m) / sumDisplayed;
    const len = frac * circ;
    const strokeDash = `${Math.max(1, len - 2).toFixed(2)} ${(circ - Math.max(1, len - 2)).toFixed(2)}`;
    const seg = `<circle cx="58" cy="58" r="${r}" fill="none" stroke="${PALETTE[idx % PALETTE.length]}" stroke-width="16" stroke-dasharray="${strokeDash}" stroke-dashoffset="${(-offset).toFixed(2)}" transform="rotate(-90 58 58)" />`;
    offset += len;
    return seg;
  }).join('');

  const maxWeight = Math.max(0.0001, ...displayed.map(weightOf));
  const rows = displayed.map((m, idx) => {
    const pct = Math.max(2, (weightOf(m) / maxWeight) * 100);
    const color = PALETTE[idx % PALETTE.length];
    const saved = m.cacheSavingsUSD ?? 0;
    const overReqs = m.over200kRequestCount ?? 0;
    const badgesHtml = [
      typeof m.sessionCount === 'number' ? `<span class="tag-badge breakdown-meta-badge">${m.sessionCount}</span>` : '',
      saved >= 0.01 ? `<span class="tag-badge good breakdown-meta-badge">-${compactBadgeUSD(saved)}</span>` : '',
      overReqs > 0 ? `<span class="tag-badge warn breakdown-meta-badge">&gt;200K</span>` : '',
    ].filter(Boolean).join('');
    return `
      <div class="model-row">
        <span class="model-name" title="${escapeHtml(m.displayName)}">
          <span class="dot" style="display:inline-block;margin-right:5px;background:${color}"></span>${escapeHtml(m.displayName)}
        </span>
        <span class="model-badges">${badgesHtml}</span>
        <div class="linear-track">
          <div class="linear-fill" style="width:${pct.toFixed(1)}%;background:${color}"></div>
        </div>
        <span class="model-num mono" style="font-weight:${state.breakdownSort === 'tokens' ? '600' : '400'};">${compactTokens(m.totalTokens)}</span>
        <span class="model-num mono" style="font-weight:${state.breakdownSort === 'cost' ? '600' : '400'};">${formatUSD(m.estimatedCostUSD)}</span>
      </div>
    `;
  }).join('');

  return `
    <div class="model-breakdown">
      <svg class="donut-svg" viewBox="0 0 116 116">${slices}</svg>
      <div class="model-rows">${rows}</div>
    </div>
  `;
}

function renderSessionBreakdown(sessions: SessionUsageDTO[]): string {
  if (sessions.length === 0) {
    return `<div class="muted">${tr('所选周期暂无会话调用记录。', 'No session usage recorded in this period.')}</div>`;
  }
  const sorted = [...sessions].sort((a, b) => {
    if (state.breakdownSort === 'cost') {
      if (Math.abs(a.estimatedCostUSD - b.estimatedCostUSD) > 1e-9) {
        return b.estimatedCostUSD - a.estimatedCostUSD;
      }
      return b.totalTokens - a.totalTokens;
    }
    return b.totalTokens - a.totalTokens;
  });
  const top = sorted.slice(0, 20);
  const useCost = state.breakdownSort === 'cost' && top.some((s) => s.estimatedCostUSD > 0);
  const maxWeight = Math.max(0.0001, ...top.map((s) => (useCost ? Math.max(0.0001, s.estimatedCostUSD) : Math.max(1, s.totalTokens))));

  return `
    <div class="session-rows">
      ${top.map((s, idx) => {
        const w = useCost ? Math.max(0.0001, s.estimatedCostUSD) : Math.max(1, s.totalTokens);
        const pct = Math.max(2, (w / maxWeight) * 100);
        const color = PALETTE[idx % PALETTE.length];
        return `
          <div class="session-row">
            <span class="model-name" title="${escapeHtml(s.title)}">${escapeHtml(s.title)}</span>
            <span class="session-row-tags">
              ${s.projectName ? `<span class="tag-badge breakdown-meta-badge">${escapeHtml(s.projectName)}</span>` : ''}
              ${(s.over200kRequestCount ?? 0) > 0 ? `<span class="tag-badge warn breakdown-meta-badge">200K</span>` : ''}
              ${s.clientSource === 'cli'
                ? `<span class="tag-badge cli">CLI</span>`
                : s.clientSource === 'gemini_cli'
                  ? `<span class="tag-badge gemini">Gemini</span>`
                  : ''}
            </span>
            <div class="linear-track">
              <div class="linear-fill" style="width:${pct.toFixed(1)}%;background:${color}"></div>
            </div>
            <span class="model-num mono" style="font-weight:${state.breakdownSort === 'tokens' ? '600' : '400'};">${compactTokens(s.totalTokens)}</span>
            <span class="model-num mono" style="font-weight:${state.breakdownSort === 'cost' ? '600' : '400'};">${formatUSD(s.estimatedCostUSD)}</span>
          </div>
        `;
      }).join('')}
    </div>
  `;
}

function renderHourlyRhythmStrip(buckets: HourlyBucketDTO[]): string {
  if (!Array.isArray(buckets) || buckets.length === 0) return '';
  const byHour = new Map<number, HourlyBucketDTO>();
  for (const b of buckets) {
    if (typeof b.hour === 'number' && b.hour >= 0 && b.hour < 24) {
      byHour.set(b.hour, b);
    }
  }
  const normalized: HourlyBucketDTO[] = Array.from({ length: 24 }, (_, hour) => (
    byHour.get(hour) ?? {
      hour,
      inputTokens: 0,
      cacheReadTokens: 0,
      outputTokens: 0,
      totalTokens: 0,
      requestCount: 0,
      estimatedCostUSD: 0,
    }
  ));

  const maxTokens = Math.max(0, ...normalized.map((b) => b.totalTokens));
  const maxReqs = Math.max(0, ...normalized.map((b) => b.requestCount));
  if (maxTokens <= 0 && maxReqs <= 0) return '';

  const useTokens = maxTokens > 0;
  const maxMetric = useTokens ? maxTokens : maxReqs;
  let peak = normalized[0];
  for (const b of normalized) {
    const val = useTokens ? b.totalTokens : b.requestCount;
    const peakVal = useTokens ? peak.totalTokens : peak.requestCount;
    if (val > peakVal) peak = b;
  }

  const peakHourStr = `${String(peak.hour).padStart(2, '0')}:00`;
  const peakMeta = tr4(
    `峰值 ${peakHourStr} · ${compactTokensShort(peak.totalTokens)} (${peak.requestCount} 次)`,
    `峰值 ${peakHourStr} · ${compactTokensShort(peak.totalTokens)} (${peak.requestCount} 次)`,
    `Peak ${peakHourStr} · ${compactTokensShort(peak.totalTokens)} (${peak.requestCount} req)`,
    `Пик ${peakHourStr} · ${compactTokensShort(peak.totalTokens)} (${peak.requestCount})`
  );

  const svgW = 920;
  const svgH = 52;
  const padTop = 7;
  const baseY = svgH - 1;
  const usableH = baseY - padTop;
  const stepX = svgW / 24;

  const points = normalized.map((b, i) => {
    const metric = useTokens ? b.totalTokens : b.requestCount;
    const ratio = maxMetric > 0 ? metric / maxMetric : 0;
    const x = (i + 0.5) * stepX;
    const y = baseY - ratio * usableH;
    const xPct = (((i + 0.5) / 24) * 100).toFixed(4);
    const yPct = ((y / svgH) * 100).toFixed(4);
    const hh = String(b.hour).padStart(2, '0');
    const tip = tr4(
      `${hh}:00–${hh}:59 · ${compactTokens(b.totalTokens)} · ${b.requestCount} 次 · ${formatUSD(b.estimatedCostUSD)}`,
      `${hh}:00–${hh}:59 · ${compactTokens(b.totalTokens)} · ${b.requestCount} 次 · ${formatUSD(b.estimatedCostUSD)}`,
      `${hh}:00–${hh}:59 · ${compactTokens(b.totalTokens)} · ${b.requestCount} req · ${formatUSD(b.estimatedCostUSD)}`,
      `${hh}:00–${hh}:59 · ${compactTokens(b.totalTokens)} · ${b.requestCount} вызов. · ${formatUSD(b.estimatedCostUSD)}`
    );
    return { hour: b.hour, x, y, xPct, yPct, tip, isPeak: b.hour === peak.hour && metric > 0 };
  });

  const deltas = points.slice(0, -1).map((p, i) => points[i + 1].y - p.y);
  const tangents = points.map((_, i) => {
    if (i === 0) return deltas[0] ?? 0;
    if (i === points.length - 1) return deltas[deltas.length - 1] ?? 0;
    const d0 = deltas[i - 1];
    const d1 = deltas[i];
    if (d0 * d1 <= 0) return 0;
    return (2 * d0 * d1) / (d0 + d1);
  });

  const lineCmds = [`M ${points[0].x.toFixed(2)} ${points[0].y.toFixed(2)}`];
  for (let i = 0; i < points.length - 1; i += 1) {
    const p1 = points[i];
    const p2 = points[i + 1];
    const c1x = p1.x + stepX / 3;
    const c1y = p1.y + tangents[i] / 3;
    const c2x = p2.x - stepX / 3;
    const c2y = p2.y - tangents[i + 1] / 3;
    lineCmds.push(`C ${c1x.toFixed(2)} ${c1y.toFixed(2)}, ${c2x.toFixed(2)} ${c2y.toFixed(2)}, ${p2.x.toFixed(2)} ${p2.y.toFixed(2)}`);
  }
  const linePath = lineCmds.join(' ');
  const areaPath = `${linePath} L ${points[points.length - 1].x.toFixed(2)} ${baseY.toFixed(2)} L ${points[0].x.toFixed(2)} ${baseY.toFixed(2)} Z`;
  const peakPt = points.find((p) => p.isPeak);

  const hitsHtml = points.map((p) => `
    <div class="rhythm-hit" data-rhythm-x="${p.xPct}" data-rhythm-y="${p.yPct}" data-rhythm-tip="${escapeHtml(p.tip)}" title="${escapeHtml(p.tip)}"></div>
  `).join('');

  return `
    <div class="rhythm-strip">
      <div class="rhythm-head">
        <span class="rhythm-title">${tr('24h 活跃节律', '24h Activity Rhythm')}</span>
        <span class="muted mono" data-rhythm-detail data-default="${escapeHtml(peakMeta)}">${escapeHtml(peakMeta)}</span>
      </div>
      <div class="rhythm-plot">
        <svg class="rhythm-svg" viewBox="0 0 ${svgW} ${svgH}" preserveAspectRatio="none" aria-hidden="true">
          <defs>
            <linearGradient id="rhythmAreaGrad" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="var(--trend-top)" stop-opacity="0.34" />
              <stop offset="100%" stop-color="var(--trend-bottom)" stop-opacity="0.03" />
            </linearGradient>
          </defs>
          <path d="${areaPath}" fill="url(#rhythmAreaGrad)" />
          <path d="${linePath}" fill="none" stroke="var(--trend-top)" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke" />
        </svg>
        ${peakPt ? `<span class="rhythm-peak-dot" style="left:${peakPt.xPct}%;top:${peakPt.yPct}%;"></span>` : ''}
        <span class="rhythm-hover-line" data-rhythm-line></span>
        <span class="rhythm-hover-dot" data-rhythm-dot></span>
        <div class="rhythm-hits">${hitsHtml}</div>
      </div>
      <div class="rhythm-axis mono">
        <span style="grid-column:1">00</span>
        <span style="grid-column:7">06</span>
        <span style="grid-column:13">12</span>
        <span style="grid-column:19">18</span>
        <span style="grid-column:24">23</span>
      </div>
    </div>
  `;
}

function toolCategoryMeta(category: string): { label: string; color: string } {
  switch (category) {
    case 'file': return { label: tr('文件', 'File'), color: 'var(--chart-1)' };
    case 'search': return { label: tr('检索', 'Search'), color: 'var(--chart-2)' };
    case 'shell': return { label: tr('终端', 'Shell'), color: 'var(--chart-3)' };
    case 'mcp': return { label: 'MCP', color: 'var(--chart-4)' };
    case 'web': return { label: tr('网页', 'Web'), color: 'var(--chart-6)' };
    case 'agent': return { label: tr('协同', 'Agent'), color: 'var(--chart-5)' };
    default: return { label: tr('其他', 'Other'), color: 'var(--text-tertiary)' };
  }
}

function renderToolBreakdown(tools: ToolUsageSummaryDTO[]): string {
  if (!Array.isArray(tools) || tools.length === 0) {
    return `<div class="muted">${tr('所选周期暂无工具调用记录。', 'No tool usage recorded in this period.')}</div>`;
  }

  const totalCalls = Math.max(1, tools.reduce((acc, item) => acc + item.callCount, 0));
  const categoryTotals = new Map<string, number>();
  for (const item of tools) {
    categoryTotals.set(item.category, (categoryTotals.get(item.category) ?? 0) + item.callCount);
  }
  const categoryEntries = Array.from(categoryTotals.entries())
    .map(([category, count]) => ({ category, count, share: count / totalCalls }))
    .sort((a, b) => b.count - a.count);

  const sortedTools = [...tools].sort((a, b) => (
    b.callCount !== a.callCount ? b.callCount - a.callCount : a.toolName.localeCompare(b.toolName)
  ));
  const topTools = sortedTools.slice(0, 24);
  const maxCalls = Math.max(1, topTools[0]?.callCount ?? 1);

  const catBarHtml = `
    <div class="tool-cat-bar">
      ${categoryEntries.map((c) => {
        const meta = toolCategoryMeta(c.category);
        const wPct = Math.max(2, c.share * 100);
        return `<div class="tool-cat-seg" style="width:${wPct.toFixed(2)}%;background:${meta.color}" title="${escapeHtml(meta.label)}: ${c.count} (${Math.round(c.share * 100)}%)"></div>`;
      }).join('')}
    </div>
    <div class="tool-cat-pills">
      ${categoryEntries.map((c) => {
        const meta = toolCategoryMeta(c.category);
        return `
          <span class="tool-cat-pill">
            <span class="dot" style="background:${meta.color};flex-shrink:0;"></span>
            <span>${escapeHtml(meta.label)}</span>
            <span class="mono" style="color:var(--text-tertiary);">${c.count} · ${Math.round(c.share * 100)}%</span>
          </span>
        `;
      }).join('')}
    </div>
  `;

  const rowsHtml = topTools.map((tool) => {
    const meta = toolCategoryMeta(tool.category);
    const pct = Math.max(2, (tool.callCount / maxCalls) * 100);
    const sharePct = tool.share * 100;
    const shareStr = sharePct >= 10 ? `${Math.round(sharePct)}%` : `${sharePct.toFixed(1)}%`;
    return `
      <div class="tool-row">
        <span class="tool-name mono" title="${escapeHtml(tool.toolName)}">
          <span class="dot" style="display:inline-block;margin-right:5px;background:${meta.color}"></span>${escapeHtml(tool.toolName)}
        </span>
        <span class="tag-badge breakdown-meta-badge">${escapeHtml(meta.label)}</span>
        <div class="linear-track">
          <div class="linear-fill" style="width:${pct.toFixed(1)}%;background:${meta.color}"></div>
        </div>
        <span class="model-num mono" style="font-weight:600;">${tool.callCount}</span>
        <span class="model-num mono" style="color:var(--text-secondary);">${shareStr}</span>
      </div>
    `;
  }).join('');

  return `
    <div class="tool-matrix">
      ${catBarHtml}
      <div class="tool-rows">${rowsHtml}</div>
    </div>
  `;
}

function render() {
  const root = document.getElementById('app');
  if (!root) return;

  document.documentElement.lang = currentLang();
  applyPalette(state.chartPalette);
  const prevScroller = root.querySelector('.heatmap-scroll') as HTMLElement | null;
  const prevScrollLeft = prevScroller ? prevScroller.scrollLeft : null;

  const bodyHtml = state.activeTab === 'monitor'
    ? (state.live
        ? `<div class="stack">${renderProxyCard(state.live)}${renderContextCard(state.live)}${renderQuotaCard(state.live)}${renderStepsCard(state.live)}</div>`
        : `<div class="card empty-box">${tr('正在加载实时监控…', 'Loading live monitor…')}</div>`)
    : renderUsageTab(state.usage);

  root.innerHTML = `
    <div class="shell">
      ${renderTopBar()}
      ${state.errorBanner ? `<div class="banner" style="margin-bottom:12px;">${escapeHtml(state.errorBanner)}</div>` : ''}
      ${state.live?.liveError ? `<div class="banner" style="margin-bottom:12px;">${tr('本地监控刷新异常：', 'Local monitor refresh error: ')}${escapeHtml(state.live.liveError)}</div>` : ''}
      ${bodyHtml}
    </div>
  `;

  if (state.activeTab === 'usage') {
    const scroller = root.querySelector('.heatmap-scroll') as HTMLElement | null;
    if (scroller) {
      if (!state.didAutoScrollHeatmap) {
        if (scroller.scrollWidth > scroller.clientWidth) {
          scroller.scrollLeft = scroller.scrollWidth;
        }
        state.didAutoScrollHeatmap = true;
      } else if (prevScrollLeft !== null) {
        scroller.scrollLeft = prevScrollLeft;
      }
    }
  } else {
    state.didAutoScrollHeatmap = false;
  }
}

function updateHoveredDailyBar(dateKey: string): void {
  if (state.hoveredBarDate === dateKey) return;
  state.hoveredBarDate = dateKey;

  const root = document.getElementById('app');
  if (!root) return;

  root.querySelectorAll<HTMLElement>('.bar-item').forEach((el) => {
    el.classList.toggle('active', el.dataset.barDate === dateKey);
  });

  const detailEl = root.querySelector<HTMLElement>('[data-daily-detail]');
  const day = state.usage?.recent14Days?.find((d) => d.dateKey === dateKey);
  if (detailEl && day) {
    detailEl.textContent = `${day.dateKey} · ${compactTokens(day.totalTokens)} · ${formatUSD(day.estimatedCostUSD)}`;
  }
}

document.addEventListener('mouseover', (e) => {
  const target = e.target as HTMLElement | null;
  const bar = target?.closest('.bar-item') as HTMLElement | null;
  if (bar?.dataset.barDate) {
    updateHoveredDailyBar(bar.dataset.barDate);
  }
  const hit = target?.closest('.rhythm-hit') as HTMLElement | null;
  if (hit?.dataset.rhythmTip) {
    const plot = hit.closest('.rhythm-plot');
    const strip = hit.closest('.rhythm-strip');
    const detail = strip?.querySelector<HTMLElement>('[data-rhythm-detail]');
    const line = plot?.querySelector<HTMLElement>('[data-rhythm-line]');
    const dot = plot?.querySelector<HTMLElement>('[data-rhythm-dot]');
    if (detail) detail.textContent = hit.dataset.rhythmTip;
    if (line && hit.dataset.rhythmX) line.style.left = `${hit.dataset.rhythmX}%`;
    if (dot && hit.dataset.rhythmX && hit.dataset.rhythmY) {
      dot.style.left = `${hit.dataset.rhythmX}%`;
      dot.style.top = `${hit.dataset.rhythmY}%`;
    }
    plot?.classList.add('is-hovering');
  }
});

document.addEventListener('mouseout', (e) => {
  const target = e.target as HTMLElement | null;
  const plot = target?.closest('.rhythm-plot') as HTMLElement | null;
  if (!plot) return;
  const related = e.relatedTarget as HTMLElement | null;
  if (related && plot.contains(related)) return;
  plot.classList.remove('is-hovering');
  const detail = plot.closest('.rhythm-strip')?.querySelector<HTMLElement>('[data-rhythm-detail]');
  if (detail?.dataset.default) {
    detail.textContent = detail.dataset.default;
  }
});

document.addEventListener('click', (e) => {
  const target = e.target as HTMLElement | null;
  if (!target) return;

  const cell = target.closest('.heatmap-cell') as HTMLElement | null;
  if (cell?.dataset.date) {
    state.selectedHeatmapDate = cell.dataset.date;
    render();
    return;
  }

  const bar = target.closest('.bar-item') as HTMLElement | null;
  if (bar?.dataset.barDate) {
    state.hoveredBarDate = bar.dataset.barDate;
    render();
    return;
  }

  const actionEl = target.closest('[data-action]') as HTMLElement | null;
  const action = actionEl?.dataset.action;

  if (action === 'tab') {
    const tab = actionEl?.dataset.tab as TabKey;
    if (tab === 'monitor' || tab === 'usage') {
      state.activeTab = tab;
      render();
    }
    return;
  }
  if (action === 'period') {
    const p = actionEl?.dataset.period as PeriodKey;
    if (p) {
      state.selectedPeriod = p;
      render();
    }
    return;
  }
  if (action === 'breakdown-dim' && actionEl?.dataset.dim) {
    const dim = actionEl.dataset.dim as BreakdownDim;
    if (dim === 'model' || dim === 'project' || dim === 'session' || dim === 'tool') {
      state.breakdownDim = dim;
      render();
    }
    return;
  }
  if (action === 'breakdown-sort' && actionEl?.dataset.sort) {
    const sort = actionEl.dataset.sort;
    if (sort === 'cost' || sort === 'tokens') {
      state.breakdownSort = sort;
      render();
    }
    return;
  }
  if (action === 'jump-top-project') {
    state.breakdownDim = 'project';
    state.breakdownSort = 'cost';
    state.collapsedCards.delete('models');
    render();
    return;
  }
  if (action === 'refresh-all') {
    void refreshLive(true);
    void refreshUsage();
    return;
  }
  if (action === 'probe-proxy') {
    void runProxyProbe();
    return;
  }
  if (action === 'toggle-noproxy') {
    state.showNoProxy = !state.showNoProxy;
    render();
    return;
  }
  if (action === 'toggle-breakdown') {
    state.breakdownExpanded = !state.breakdownExpanded;
    render();
    return;
  }
  if (action === 'toggle-steps') {
    state.stepsExpanded = !state.stepsExpanded;
    render();
    return;
  }
  if (action === 'show-all-steps') {
    state.showAllSteps = true;
    render();
    return;
  }
  if (action === 'toggle-pool' && actionEl?.dataset.poolId) {
    const id = actionEl.dataset.poolId;
    if (state.expandedPools.has(id)) state.expandedPools.delete(id);
    else state.expandedPools.add(id);
    render();
    return;
  }
  if (action === 'toggle-all-cards') {
    const ids = getActiveTabCardIds();
    const allCollapsed = isAllActiveCardsCollapsed();
    for (const id of ids) {
      if (allCollapsed) state.collapsedCards.delete(id);
      else state.collapsedCards.add(id);
    }
    if (hasStepsCard()) {
      state.stepsExpanded = allCollapsed;
    }
    saveCollapsedCards(state.collapsedCards);
    render();
    return;
  }
  if (action === 'toggle-card' && actionEl?.dataset.cardId) {
    const id = actionEl.dataset.cardId;
    if (state.collapsedCards.has(id)) state.collapsedCards.delete(id);
    else state.collapsedCards.add(id);
    saveCollapsedCards(state.collapsedCards);
    render();
    return;
  }

  const headerEl = target.closest('[data-collapse-card]') as HTMLElement | null;
  if (headerEl?.dataset.collapseCard) {
    if (target.closest('button:not([data-action="toggle-card"]), select, input, a')) {
      return;
    }
    const id = headerEl.dataset.collapseCard;
    if (state.collapsedCards.has(id)) state.collapsedCards.delete(id);
    else state.collapsedCards.add(id);
    saveCollapsedCards(state.collapsedCards);
    render();
  }
});

document.addEventListener('change', (e) => {
  const target = e.target as HTMLSelectElement | null;
  if (target?.dataset.action === 'select-session') {
    state.pinnedCascadeId = target.value || null;
    if (state.pinnedCascadeId) {
      state.displayedCascadeId = state.pinnedCascadeId;
    }
    void refreshLive(false, true);
  }
});

async function bootstrap() {
  render();
  try {
    await app.connect();
    const ctx = app.getHostContext();
    applyTheme(ctx?.theme, ctx?.styles?.variables);
  } catch (err) {
    state.errorBanner = err instanceof Error ? err.message : String(err);
    render();
  }

  let tick = 0;
  setInterval(() => {
    if (document.visibilityState !== 'visible') return;
    tick += 1;
    if (state.activeTab === 'monitor') {
      void refreshLive(false);
    } else if (tick % 12 === 0) {
      void refreshUsage();
    }
  }, 5000);
}

void bootstrap();
