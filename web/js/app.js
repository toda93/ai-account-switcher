// Antigravity Switcher - Native WebKit Bridge & UI

const pendingCalls = new Map();
let callCounter = 0;
const eventListeners = new Map();

window.nativeCall = function(action, params = {}) {
  return new Promise((resolve) => {
    const callId = 'call_' + (++callCounter) + '_' + Date.now();
    pendingCalls.set(callId, resolve);
    const payload = Object.assign({ action, callId }, params);

    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antigravityBridge) {
      window.webkit.messageHandlers.antigravityBridge.postMessage(payload);
    } else {
      resolve({ success: false, error: 'Native bridge unavailable' });
    }
  });
};

window.__onAntigravityResponse = function(callId, data) {
  const resolve = pendingCalls.get(callId);
  if (resolve) {
    pendingCalls.delete(callId);
    resolve(data);
  }
};

window.__onAntigravityEvent = function(eventName, data) {
  const list = eventListeners.get(eventName) || [];
  list.forEach((cb) => cb(data));
};

function addNativeEventListener(eventName, cb) {
  if (!eventListeners.has(eventName)) eventListeners.set(eventName, []);
  eventListeners.get(eventName).push(cb);
}

// i18n
const I18N = {
  vi: {
    appTitle: 'AI Account Switcher',
    ideRunning: 'Antigravity đang chạy',
    ideStopped: 'Antigravity đang tắt',
    importSession: '+ Lấy phiên hiện tại',
    smartSwitch: '⚡ Smart Switch',
    autoSwitchOn: '⚡ Auto: BẬT',
    autoSwitchOff: '⚡ Auto: TẮT',
    googleLogin: '+ Đăng nhập Google',
    noActiveAccount: 'Chưa có tài khoản đang hoạt động. Hãy bấm "+ Lấy phiên hiện tại" để lưu tài khoản đang đăng nhập trong Antigravity.',
    emptyAccounts: 'Chưa có tài khoản nào được lưu.',
    active: 'Đang dùng',
    switchBtn: 'Chuyển sang',
    refreshBtn: 'Làm mới',
    editBtn: 'Sửa',
    deleteBtn: 'Xóa',
    relaunchIde: 'Mở lại Antigravity',
    editAccount: 'Cài đặt tài khoản',
    labelName: 'Nhãn (ví dụ: Work, Personal)',
    accountPriority: 'Độ ưu tiên tài khoản',
    tierOverrideLabel: 'Loại gói (Phân biệt Pro Paid / Pro Trial)',
    protectAccount: 'Bảo vệ tài khoản (không cho xóa nhầm)',
    cancel: 'Hủy',
    close: 'Đóng',
    save: 'Lưu',
    settings: 'Cài đặt',
    language: 'Ngôn ngữ',
    launchAtLogin: 'Khởi động cùng macOS',
    relaunchAfterSwitch: 'Tự mở lại Antigravity sau khi chuyển tài khoản',
    autoImportNew: 'Tự động lưu khi đăng nhập tài khoản mới',
    autoCheckQuota: 'Tự động kiểm tra quota định kỳ',
    checkInterval: 'Chu kỳ kiểm tra (phút)',
    oauthNote: 'Tùy chọn: Nhập Google OAuth Client ID & Secret (lưu trong macOS Keychain) để dùng nút + Đăng nhập Google trực tiếp.',
    openDataDir: 'Mở thư mục dữ liệu',
    googlePerms: 'Quyền tài khoản Google',
    oauthWaiting: 'Đang chờ đăng nhập Google trên trình duyệt...',
    searchPlaceholder: 'Tìm email hoặc nhãn...',
    reloginNeeded: 'Cần đăng nhập lại',
    protected: 'Đã bảo vệ',
    noQuota: 'Chưa có dữ liệu quota',
    priorityNote: 'Ưu tiên Tài khoản & Model (còn quota thì giữ nguyên đến hết mới switch)',
    tierPriority: 'Thứ tự ưu tiên Tài khoản (cách nhau dấu phẩy)',
    modelPriority: 'Thứ tự ưu tiên Model (cách nhau dấu phẩy)',
    modelMode: 'Chế độ Model (Mode)',
    autoSwitchExhausted: 'Tự động switch khi tài khoản hiện tại hết quota',
    switchThreshold: 'Ngưỡng % còn lại để tự switch',
    recommendedModel: 'Model khuyên dùng',
    exhaustedSwitch: 'Hết quota — Chuyển sang',
    lanSyncTitle: 'Đồng bộ mạng nội bộ (LAN Sync)',
    lanServerNote: 'Máy nguồn (Máy 1): Bật chia sẻ để máy khác trong cùng Wi-Fi/LAN lấy danh sách tài khoản.',
    lanEnableShare: 'Bật chia sẻ qua mạng LAN',
    copy: 'Copy',
    syncPin: 'Mã PIN:',
    regenPin: 'Đổi PIN',
    lanClientNote: 'Máy nhận (Máy 2): Nhập IP và Mã PIN của Máy 1 để đồng bộ tài khoản 2 chiều (tự gắn nhãn máy nguồn).',
    peerIpLabel: 'IP hoặc Cloudflare URL của Máy 1',
    peerPinLabel: 'Mã PIN của Máy 1',
    syncNow: 'Đồng bộ Acc',
    updateAppLan: '⬇ Cập nhật App',
    cfNote: 'Cloudflare Tunnel (để sync khác mạng; để trống Token nếu dùng TryCloudflare miễn phí)',
    cfTokenLabel: 'Cloudflare Tunnel Token (tùy chọn)',
    cfDomainLabel: 'Cloudflare Domain (khi dùng Token)',
    cfEnableShare: 'Mở Cloudflare Tunnel (Sync ngoài LAN)',
    cfLoginBtn: '☁️ Đăng nhập Cloudflare (1-click)',
    cfLoggedIn: '✅ Đã đăng nhập Cloudflare',
    syncSkills: '🧩 Đồng bộ Skills',
    skillsCompareTitle: 'So sánh & Đồng bộ Skills (2 chiều)',
    diffSplit: '2 cột',
    diffUnified: '1 cột',
    keepLocal: '← Giữ máy này',
    useRemote: '→ Dùng máy kia',
    skipSkill: 'Bỏ qua',
    applySkillsSync: 'Áp dụng & Đồng bộ',
    prio1: '1 - Cao nhất (Family / Ưu tiên)',
    prio2: '2 - Cao',
    prio3: '3 - Bình thường (Mặc định)',
    prio4: '4 - Thấp',
    prio5: '5 - Dự phòng',
    tierAuto: 'Tự động (theo Google API)',
    thresholdZero: '0% (Hết sạch)',
    thresholdDefault: '10% (Mặc định)',
    skillsComparing: 'Đang so sánh Skills giữa 2 máy...',
    skillsAllSynced: 'Tất cả {n} skill đều đã đồng bộ giống nhau!',
    skillsNoneFound: 'Chưa có custom skill nào (~/.gemini/config/skills).',
    skillsAutoMerged: 'Đã merge Skills 2 chiều: nhận {pulled}, gửi {pushed}, giống nhau {same}',
    skillsSelectResolution: 'Hãy chọn cách xử lý cho skill /{name} trước khi áp dụng.',
    skillsSyncDone: 'Đồng bộ Skills xong: nhận {pulled}, gửi {pushed}, xử lý {resolved}, bỏ qua {skipped}',
    skillsSummaryPull: '↓ Tự động nhận: {n}',
    skillsSummaryPush: '↑ Tự động gửi: {n}',
    skillsSummarySame: '✓ Giống nhau: {n}',
    skillsSummaryConflict: '⚠ Khác nhau cần so sánh: {n}',
    skillsResolvedProgress: 'Đã chọn xử lý: {done}/{total} skill',
    skillsNoFileToCompare: 'Không có file để so sánh.',
    skillsMissingFile: ' [Chưa có file]',
    skillsFileIdentical: 'File <strong>{file}</strong> giống hệt nhau trên cả 2 máy.',
    localMachineDefault: 'Máy này',
    remoteMachineDefault: 'Máy kia',
    githubUpdateNote: 'Cập nhật ứng dụng từ GitHub Releases',
    githubRepoLabel: 'GitHub Repository (owner/repo)',
    updateFromGitHub: '⬇ Cập nhật từ GitHub',
    checkingGitHub: 'Đang kiểm tra bản mới trên GitHub...',
    alreadyLatest: 'Đang ở phiên bản mới nhất (v{v})!',
    updatingFromGitHub: 'Đang tải & cài đặt bản v{v} từ GitHub...',
    tabAccounts: 'Antigravity',
    tabSkills: 'AG Skills',
    tabChatGPT: 'ChatGPT',
    tabChatGPTSkills: 'GPT Skills',
    chatgptRunning: 'ChatGPT đang chạy',
    chatgptStopped: 'ChatGPT đang tắt',
    chatgptNoActive: 'Chưa có phiên ChatGPT nào được lưu. Bấm "+ Lấy phiên hiện tại" để lưu ~/.codex/auth.json.',
    chatgptEmpty: 'Chưa có tài khoản ChatGPT nào được lưu.',
    chatgptRelaunch: 'Mở lại ChatGPT',
    chatgptSyncBtn: '⇄ Đồng bộ 2 chiều',
    chatgptSkillsEmpty: 'Chưa có custom skill nào trong ~/.codex/skills/.',
    chatgptSearchPlaceholder: 'Tìm email, nhãn hoặc tên máy...',
    chatgptSynced: 'Đã đồng bộ ChatGPT 2 chiều: {n} tài khoản (nhận {pulled}, gửi {pushed})!',
    skillsSearchPlaceholder: 'Tìm skill...',
    skillsEmpty: 'Chưa có custom skill nào trong ~/.gemini/config/skills/.',
    skillsColName: 'Skill',
    skillsColVersion: 'Version',
    skillsColFiles: 'Files',
    skillsColUpdated: 'Cập nhật',
    skillsOpenDir: '📂 Mở thư mục',
    skillsSync2Way: '⇄ Đồng bộ 2 chiều',
    skillsNeedPeerSetup: 'Hãy nhập IP / Cloudflare URL và Mã PIN của máy kia để đồng bộ Skills.',
    cfInitializingPlaceholder: 'Đang khởi tạo domain Cloudflare...',
    peerHostPlaceholder: '192.168.1.100 hoặc https://...',
    skillsExpandTitle: 'Mở rộng cửa sổ',
    skillsRefreshTitle: 'Làm mới',
    skillsOpenDirTitle: 'Mở thư mục Skills',
    toastSmartSwitching: 'Đang chuyển tài khoản thông minh...',
    toastSwitchedTo: 'Đã chuyển sang {email}',
    toastNoEligibleAccount: 'Không tìm thấy tài khoản khả dụng.',
    toastImported: 'Đã lưu phiên {email}',
    toastImportFailed: 'Lấy phiên thất bại.',
    toastSwitching: 'Đang chuyển tài khoản...',
    toastSwitchFailed: 'Chuyển tài khoản thất bại.',
    toastQuotaUpdated: 'Đã cập nhật quota.',
    toastRefreshFailed: 'Làm mới quota thất bại.',
    toastAllRefreshed: 'Đã làm mới toàn bộ tài khoản.',
    toastSomeFailed: '{n} tài khoản lỗi.',
    toastAccountRemoved: 'Đã xóa tài khoản.',
    toastDeleteFailed: 'Xóa tài khoản thất bại.',
    toastLaunched: 'Đã mở Antigravity.',
    toastLaunchFailed: 'Mở Antigravity thất bại.',
    toastSaveFailed: 'Lưu thất bại.',
    toastSettingsSaved: 'Đã lưu cài đặt.',
    toastLanEnabled: 'Đã bật chia sẻ mạng LAN.',
    toastLanDisabled: 'Đã tắt chia sẻ mạng LAN.',
    toastLanToggleFailed: 'Không thể bật/tắt chia sẻ mạng LAN.',
    toastPinRegenerated: 'Đã tạo mã PIN mới.',
    toastCopied: 'Đã copy {val}',
    toastCfStarting: 'Đang khởi tạo Cloudflare Tunnel (2-5s)...',
    toastCfReady: 'Tunnel sẵn sàng: {url}',
    toastCfStarted: 'Đã bật Cloudflare Tunnel.',
    toastCfStopped: 'Đã tắt Cloudflare Tunnel.',
    toastCfToggleFailed: 'Không thể bật/tắt Cloudflare Tunnel.',
    toastCfOpeningLogin: 'Đang mở đăng nhập Cloudflare trên trình duyệt...',
    toastCfLoginSaved: 'Đã lưu đăng nhập Cloudflare (~/.cloudflared/cert.pem)!',
    toastCfLoginFailed: 'Đăng nhập Cloudflare thất bại.',
    toastSyncedAccounts: 'Đã đồng bộ Acc 2 chiều: {n} tài khoản (nhận {pulled}, gửi {pushed})!',
    toastLanSyncFailed: 'Đồng bộ LAN thất bại.',
    toastGitHubUpdateFailed: 'Cập nhật từ GitHub thất bại.',
    toastSkillCompareFailed: 'So sánh Skills thất bại.',
    toastSkillSyncFailed: 'Đồng bộ Skills thất bại.',
    updateBannerText: '✨ Có bản mới v{v}',
    viewReleaseNotes: 'Xem thay đổi',
    updateNow: '⬇ Cập nhật',
    githubCheckInterval: 'Chu kỳ kiểm tra cập nhật GitHub',
    ghInt10: '10 phút (Mặc định / Thấp nhất)',
    ghInt15: '15 phút',
    ghInt30: '30 phút',
    ghInt60: '1 giờ',
    ghInt180: '3 giờ',
    ghInt360: '6 giờ'
  },
  en: {
    appTitle: 'AI Account Switcher',
    ideRunning: 'Antigravity Running',
    ideStopped: 'Antigravity Stopped',
    importSession: '+ Import Active Session',
    smartSwitch: '⚡ Smart Switch',
    autoSwitchOn: '⚡ Auto: ON',
    autoSwitchOff: '⚡ Auto: OFF',
    googleLogin: '+ Google Sign-in',
    noActiveAccount: 'No active account matched. Click "+ Import Active Session" to save your current Antigravity account.',
    emptyAccounts: 'No saved accounts yet.',
    active: 'Active',
    switchBtn: 'Switch',
    refreshBtn: 'Refresh',
    editBtn: 'Edit',
    deleteBtn: 'Delete',
    relaunchIde: 'Relaunch Antigravity',
    editAccount: 'Account Settings',
    labelName: 'Label (e.g. Work, Personal)',
    accountPriority: 'Account Priority',
    tierOverrideLabel: 'Plan Tier (Pro Paid / Pro Trial)',
    protectAccount: 'Protect account (prevent accidental deletion)',
    cancel: 'Cancel',
    close: 'Close',
    save: 'Save',
    settings: 'Settings',
    language: 'Language',
    launchAtLogin: 'Launch at Login',
    relaunchAfterSwitch: 'Relaunch Antigravity after switching',
    autoImportNew: 'Auto-import when signing into a new account',
    autoCheckQuota: 'Auto-check quota periodically',
    checkInterval: 'Check interval (minutes)',
    oauthNote: 'Optional: Enter Google OAuth Client ID & Secret (stored in macOS Keychain) to use + Google Sign-in directly.',
    openDataDir: 'Open Data Folder',
    googlePerms: 'Google Permissions',
    oauthWaiting: 'Waiting for Google sign-in in browser...',
    searchPlaceholder: 'Search email or label...',
    reloginNeeded: 'Re-login required',
    protected: 'Protected',
    noQuota: 'No quota data yet',
    priorityNote: 'Account & Model Priority (stay on highest tier until exhausted, then switch)',
    tierPriority: 'Tier Priority Order (comma-separated)',
    modelPriority: 'Model Priority Order (comma-separated)',
    modelMode: 'Model Mode',
    autoSwitchExhausted: 'Auto-switch when current account is exhausted',
    switchThreshold: 'Auto-switch threshold (%)',
    recommendedModel: 'Recommended Model',
    exhaustedSwitch: 'Exhausted — Switch to',
    lanSyncTitle: 'Local Network Sync (LAN Sync)',
    lanServerNote: 'Source Machine (Machine 1): Enable sharing so other Macs on the same LAN can pull accounts.',
    lanEnableShare: 'Enable LAN Sharing Server',
    copy: 'Copy',
    syncPin: 'Sync PIN:',
    regenPin: 'New PIN',
    lanClientNote: 'Target Machine (Machine 2): Enter Machine 1 IP and PIN to sync accounts 2-way (tagged with source machine).',
    peerIpLabel: 'Machine 1 IP or Cloudflare URL',
    peerPinLabel: 'Machine 1 PIN',
    syncNow: 'Sync Accounts',
    updateAppLan: '⬇ Update App',
    cfNote: 'Cloudflare Tunnel (for syncing outside LAN; leave Token empty for free TryCloudflare)',
    cfTokenLabel: 'Cloudflare Tunnel Token (optional)',
    cfDomainLabel: 'Cloudflare Domain (when using Token)',
    cfEnableShare: 'Enable Cloudflare Tunnel (Remote Sync)',
    cfLoginBtn: '☁️ Cloudflare Login (1-click)',
    cfLoggedIn: '✅ Cloudflare Logged In',
    syncSkills: '🧩 Sync Skills',
    skillsCompareTitle: 'Compare & Sync Skills (2-way)',
    diffSplit: 'Split',
    diffUnified: 'Unified',
    keepLocal: '← Keep Local',
    useRemote: '→ Use Remote',
    skipSkill: 'Skip',
    applySkillsSync: 'Apply & Sync',
    prio1: '1 - Highest (Family / Priority)',
    prio2: '2 - High',
    prio3: '3 - Normal (Default)',
    prio4: '4 - Low',
    prio5: '5 - Backup',
    tierAuto: 'Auto (from Google API)',
    thresholdZero: '0% (Empty)',
    thresholdDefault: '10% (Default)',
    skillsComparing: 'Comparing skills between both machines...',
    skillsAllSynced: 'All {n} skills are already in sync!',
    skillsNoneFound: 'No custom skills found (~/.gemini/config/skills).',
    skillsAutoMerged: 'Auto-merged skills (2-way): pulled {pulled}, pushed {pushed}, identical {same}',
    skillsSelectResolution: 'Please choose how to resolve /{name} before applying.',
    skillsSyncDone: 'Skills sync complete: pulled {pulled}, pushed {pushed}, resolved {resolved}, skipped {skipped}',
    skillsSummaryPull: '↓ Auto pull: {n}',
    skillsSummaryPush: '↑ Auto push: {n}',
    skillsSummarySame: '✓ Identical: {n}',
    skillsSummaryConflict: '⚠ Conflicts to compare: {n}',
    skillsResolvedProgress: 'Resolved: {done}/{total} skill(s)',
    skillsNoFileToCompare: 'No file to compare.',
    skillsMissingFile: ' [Missing file]',
    skillsFileIdentical: 'File <strong>{file}</strong> is identical on both machines.',
    localMachineDefault: 'Local',
    remoteMachineDefault: 'Remote',
    githubUpdateNote: 'Update app from GitHub Releases',
    githubRepoLabel: 'GitHub Repository (owner/repo)',
    updateFromGitHub: '⬇ Update from GitHub',
    checkingGitHub: 'Checking GitHub for updates...',
    alreadyLatest: 'Already on the latest version (v{v})!',
    updatingFromGitHub: 'Downloading & installing v{v} from GitHub...',
    tabAccounts: 'Antigravity',
    tabSkills: 'AG Skills',
    tabChatGPT: 'ChatGPT',
    tabChatGPTSkills: 'GPT Skills',
    chatgptRunning: 'ChatGPT Running',
    chatgptStopped: 'ChatGPT Stopped',
    chatgptNoActive: 'No ChatGPT session matched. Click "+ Import Active Session" to save ~/.codex/auth.json.',
    chatgptEmpty: 'No saved ChatGPT accounts yet.',
    chatgptRelaunch: 'Relaunch ChatGPT',
    chatgptSyncBtn: '⇄ 2-Way Sync',
    chatgptSkillsEmpty: 'No custom skills found in ~/.codex/skills/.',
    chatgptSearchPlaceholder: 'Search email, label, or machine...',
    chatgptSynced: '2-way ChatGPT sync complete: {n} account(s) (pulled {pulled}, pushed {pushed})!',
    skillsSearchPlaceholder: 'Search skills...',
    skillsEmpty: 'No custom skills found in ~/.gemini/config/skills/.',
    skillsColName: 'Skill',
    skillsColVersion: 'Version',
    skillsColFiles: 'Files',
    skillsColUpdated: 'Updated',
    skillsOpenDir: '📂 Open Folder',
    skillsSync2Way: '⇄ 2-Way Sync',
    skillsNeedPeerSetup: 'Please enter the peer IP / Cloudflare URL and Sync PIN first.',
    cfInitializingPlaceholder: 'Initializing Cloudflare domain...',
    peerHostPlaceholder: '192.168.1.100 or https://...',
    skillsExpandTitle: 'Expand Window',
    skillsRefreshTitle: 'Refresh',
    skillsOpenDirTitle: 'Open Skills Folder',
    toastSmartSwitching: 'Smart switching...',
    toastSwitchedTo: 'Switched to {email}',
    toastNoEligibleAccount: 'No eligible account found.',
    toastImported: 'Imported {email}',
    toastImportFailed: 'Import failed.',
    toastSwitching: 'Switching account...',
    toastSwitchFailed: 'Switch failed.',
    toastQuotaUpdated: 'Quota updated.',
    toastRefreshFailed: 'Refresh failed.',
    toastAllRefreshed: 'All accounts refreshed.',
    toastSomeFailed: '{n} failed.',
    toastAccountRemoved: 'Account removed.',
    toastDeleteFailed: 'Delete failed.',
    toastLaunched: 'Antigravity launched.',
    toastLaunchFailed: 'Launch failed.',
    toastSaveFailed: 'Save failed.',
    toastSettingsSaved: 'Settings saved.',
    toastLanEnabled: 'LAN Sharing enabled.',
    toastLanDisabled: 'LAN Sharing disabled.',
    toastLanToggleFailed: 'Failed to toggle LAN Sharing.',
    toastPinRegenerated: 'Sync PIN regenerated.',
    toastCopied: 'Copied {val}',
    toastCfStarting: 'Starting Cloudflare Tunnel (2-5s)...',
    toastCfReady: 'Tunnel ready: {url}',
    toastCfStarted: 'Cloudflare Tunnel started.',
    toastCfStopped: 'Cloudflare Tunnel stopped.',
    toastCfToggleFailed: 'Failed to toggle Cloudflare Tunnel.',
    toastCfOpeningLogin: 'Opening Cloudflare login in browser...',
    toastCfLoginSaved: 'Cloudflare login saved (~/.cloudflared/cert.pem)!',
    toastCfLoginFailed: 'Cloudflare login failed.',
    toastSyncedAccounts: '2-way Account Sync complete: {n} account(s) (pulled {pulled}, pushed {pushed})!',
    toastLanSyncFailed: 'LAN Sync failed.',
    toastGitHubUpdateFailed: 'GitHub update failed.',
    toastSkillCompareFailed: 'Skill compare failed.',
    toastSkillSyncFailed: 'Skill sync failed.',
    updateBannerText: '✨ New version v{v} available',
    viewReleaseNotes: "What's new",
    updateNow: '⬇ Update',
    githubCheckInterval: 'GitHub update check interval',
    ghInt10: '10 minutes (Default / Min)',
    ghInt15: '15 minutes',
    ghInt30: '30 minutes',
    ghInt60: '1 hour',
    ghInt180: '3 hours',
    ghInt360: '6 hours'
  }
};

let state = {
  accounts: [],
  current_account_id: null,
  ide_running: false,
  auto_switch_on_exhausted: true,
  recommendation: null,
  locale: 'vi',
  editingAccountId: null,
  skillCompare: null,
  activeConflictIdx: 0,
  activeSkillFile: '',
  diffViewMode: 'split',
  skillResolutions: {},
  activeTab: 'accounts',
  skills: {},
  viewingSkillName: null,
  viewingSkillProvider: 'antigravity',
  skillCompareProvider: 'antigravity',
  chatgptAccounts: [],
  chatgptCurrentId: null,
  chatgptRunning: false,
  chatgptSkills: {},
  editingChatGPTAccountId: null,
  availableUpdate: null,
  updateDismissed: false
};

function t(key) {
  return (I18N[state.locale] && I18N[state.locale][key]) || I18N.vi[key] || key;
}

function applyLocale() {
  document.documentElement.lang = state.locale || 'vi';
  document.querySelectorAll('[data-i18n]').forEach((el) => {
    const key = el.getAttribute('data-i18n');
    if (key) el.textContent = t(key);
  });
  const search = document.getElementById('search-input');
  if (search) search.placeholder = t('searchPlaceholder');
  const skSearch = document.getElementById('skills-search-input');
  if (skSearch) skSearch.placeholder = t('skillsSearchPlaceholder');
  const gptSearch = document.getElementById('chatgpt-search-input');
  if (gptSearch) gptSearch.placeholder = t('chatgptSearchPlaceholder');
  const gptSkSearch = document.getElementById('chatgpt-skills-search-input');
  if (gptSkSearch) gptSkSearch.placeholder = t('skillsSearchPlaceholder');
  const cfAddr = document.getElementById('cf-address');
  if (cfAddr) cfAddr.placeholder = t('cfInitializingPlaceholder');
  const peerHost = document.getElementById('lan-peer-host');
  if (peerHost) peerHost.placeholder = t('peerHostPlaceholder');
  const detachSkillsBtn = document.getElementById('btn-skills-detach');
  if (detachSkillsBtn) detachSkillsBtn.title = t('skillsExpandTitle');
  const refreshSkillsBtn = document.getElementById('btn-skills-refresh');
  if (refreshSkillsBtn) refreshSkillsBtn.title = t('skillsRefreshTitle');
  const openDirSkillsBtn = document.getElementById('btn-skills-open-dir');
  if (openDirSkillsBtn) openDirSkillsBtn.title = t('skillsOpenDirTitle');
  const langBtn = document.getElementById('btn-lang-toggle');
  if (langBtn) langBtn.textContent = (state.locale === 'en') ? 'EN' : 'VI';
  if (typeof renderUpdateBanner === 'function') renderUpdateBanner();
}

function showToast(msg, type = 'info') {
  const container = document.getElementById('toast-container');
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.textContent = msg;
  container.appendChild(el);
  setTimeout(() => el.remove(), 3500);
}

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function barClass(pct) {
  if (pct <= 15) return 'low';
  if (pct <= 40) return 'mid';
  return '';
}

function formatResetTime(resetAt) {
  if (!resetAt) return '';
  const dt = new Date(resetAt);
  if (isNaN(dt.getTime())) return '';
  const diffMs = dt.getTime() - Date.now();
  if (diffMs <= 0) {
    return state.locale === 'en' ? 'Reset' : 'Đã reset';
  }
  const totalMins = Math.ceil(diffMs / 60000);
  const hrs = Math.floor(totalMins / 60);
  const mins = totalMins % 60;
  const hhmm = dt.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  let dur;
  if (hrs >= 24) {
    const days = Math.floor(hrs / 24);
    const remHrs = hrs % 24;
    dur = remHrs > 0 ? `${days}d${remHrs}h` : `${days}d`;
  } else {
    dur = hrs > 0 ? `${hrs}h${mins > 0 ? mins + 'm' : ''}` : `${mins}m`;
  }
  return `${dur} (${hhmm})`;
}

function renderQuotaHtml(quota, limit = 4) {
  if (!Array.isArray(quota) || quota.length === 0) {
    return `<div class="muted" style="font-size:11px;color:var(--muted)">${t('noQuota')}</div>`;
  }
  const rows = quota.slice(0, limit).map((q) => {
    const rawPct = Math.max(0, Math.min(100, Number(q.percent_remaining || 0)));
    const resetLabel = formatResetTime(q.reset_at);
    const isReset = q.reset_at && !isNaN(new Date(q.reset_at).getTime()) && new Date(q.reset_at).getTime() <= Date.now();
    const pct = isReset ? 100 : rawPct;
    const rightText = resetLabel ? `${resetLabel} · ${pct}%` : `${pct}%`;
    return `
      <div class="quota-item">
        <div class="quota-row-top">
          <span>${escapeHtml(q.model_name)}</span>
          <span>${escapeHtml(rightText)}</span>
        </div>
        <div class="quota-bar-bg">
          <div class="quota-bar-fill ${barClass(pct)}" style="width:${pct}%"></div>
        </div>
      </div>
    `;
  }).join('');
  return `<div class="quota-list">${rows}</div>`;
}

function displayTierLabel(acc) {
  const ov = (acc.tier_override || '').toLowerCase();
  if (ov === 'ultra') return 'ULTRA';
  if (ov === 'pro_paid') return 'PRO PAID';
  if (ov === 'pro_trial') return 'PRO TRIAL';
  if (ov === 'free') return 'FREE';
  return acc.tier || '';
}

function render() {
  applyLocale();

  const autoBtn = document.getElementById('btn-toggle-autoswitch');
  if (autoBtn) {
    autoBtn.classList.toggle('on', !!state.auto_switch_on_exhausted);
    autoBtn.textContent = state.auto_switch_on_exhausted ? t('autoSwitchOn') : t('autoSwitchOff');
  }

  // IDE status
  const pill = document.getElementById('ide-status-pill');
  const pillText = document.getElementById('ide-status-text');
  pill.classList.toggle('running', !!state.ide_running);
  pillText.textContent = state.ide_running ? t('ideRunning') : t('ideStopped');

  // Active Hero
  const hero = document.getElementById('active-hero');
  const activeAcc = state.accounts.find((a) => a.id === state.current_account_id);
  if (!activeAcc) {
    hero.innerHTML = `<div style="font-size:12px;color:var(--muted)">${t('noActiveAccount')}</div>`;
  } else {
    const rec = state.recommendation || {};
    const modeLabel = (rec.model_mode || 'medium').toUpperCase();
    const recBadge = rec.active_model
      ? `<span class="badge badge-tier">⚡ ${escapeHtml(rec.active_model)} · ${modeLabel} (${rec.active_model_percent || 0}%)</span>`
      : `<span class="badge badge-tier">⚡ Mode: ${modeLabel}</span>`;
    const switchAlert = (rec.should_switch && rec.recommended_email)
      ? `<div style="margin-bottom:10px;padding:8px 10px;border-radius:8px;background:rgba(245,158,11,0.14);border:1px solid rgba(245,158,11,0.35);display:flex;justify-content:space-between;align-items:center;gap:8px;font-size:12px;">
           <span>⚠️ ${t('exhaustedSwitch')}: <b>${escapeHtml(rec.recommended_email)}</b> (${escapeHtml((rec.recommended_tier || '').toUpperCase())})</span>
           <button class="btn btn-primary btn-sm" onclick="smartSwitch()">${t('smartSwitch')}</button>
         </div>`
      : '';
    hero.innerHTML = `
      ${switchAlert}
      <div class="hero-header">
        <div>
          <div class="hero-email">${escapeHtml(activeAcc.email)}</div>
          <div class="hero-meta">
            <span class="badge badge-active">${t('active')}</span>
            ${(activeAcc.priority && activeAcc.priority < 3) ? `<span class="badge badge-warn">⭐ P${activeAcc.priority}</span>` : ''}
            ${displayTierLabel(activeAcc) ? `<span class="badge badge-tier">${escapeHtml(displayTierLabel(activeAcc))}</span>` : ''}
            ${recBadge}
            ${activeAcc.source_machine ? `<span class="badge badge-machine">💻 ${escapeHtml(activeAcc.source_machine)}</span>` : ''}
            ${activeAcc.label ? `<span class="badge">${escapeHtml(activeAcc.label)}</span>` : ''}
          </div>
        </div>
        <button class="btn btn-secondary btn-sm" onclick="relaunchIde()">${t('relaunchIde')}</button>
      </div>
      ${renderQuotaHtml(activeAcc.quota, 12)}
    `;
  }

  // Accounts list
  const q = (document.getElementById('search-input').value || '').trim().toLowerCase();
  const filtered = state.accounts.filter((a) => {
    if (!q) return true;
    return (a.email || '').toLowerCase().includes(q) || (a.label || '').toLowerCase().includes(q) || (a.source_machine || '').toLowerCase().includes(q);
  });

  const listEl = document.getElementById('accounts-list');
  if (filtered.length === 0) {
    listEl.innerHTML = `<div class="empty-state">${t('emptyAccounts')}</div>`;
    return;
  }

  listEl.innerHTML = filtered.map((acc) => {
    const isActive = acc.id === state.current_account_id;
    return `
      <div class="account-card ${isActive ? 'active' : ''}">
        <div class="card-top">
          <div>
            <div class="card-email">${escapeHtml(acc.email)}</div>
            <div class="hero-meta">
              ${isActive ? `<span class="badge badge-active">${t('active')}</span>` : ''}
              ${(acc.priority && acc.priority !== 3) ? `<span class="badge ${acc.priority < 3 ? 'badge-warn' : ''}">⭐ P${acc.priority}</span>` : ''}
              ${displayTierLabel(acc) ? `<span class="badge badge-tier">${escapeHtml(displayTierLabel(acc))}</span>` : ''}
              ${acc.source_machine ? `<span class="badge badge-machine">💻 ${escapeHtml(acc.source_machine)}</span>` : ''}
              ${acc.label ? `<span class="badge">${escapeHtml(acc.label)}</span>` : ''}
              ${acc.protected ? `<span class="badge">🔒 ${t('protected')}</span>` : ''}
              ${acc.needs_relogin ? `<span class="badge badge-warn">${t('reloginNeeded')}</span>` : ''}
            </div>
          </div>
        </div>
        ${renderQuotaHtml(acc.quota, 12)}
        ${acc.last_error ? `<div class="card-error">${escapeHtml(acc.last_error)}</div>` : ''}
        <div class="card-actions">
          ${!isActive ? `<button class="btn btn-primary btn-sm" onclick="switchAccount('${acc.id}')">${t('switchBtn')}</button>` : ''}
          <button class="btn btn-secondary btn-sm" onclick="refreshAccount('${acc.id}')">${t('refreshBtn')}</button>
          <button class="btn btn-secondary btn-sm" onclick="openEditModal('${acc.id}')">${t('editBtn')}</button>
          ${!acc.protected ? `<button class="btn btn-danger btn-sm" onclick="deleteAccount('${acc.id}')">${t('deleteBtn')}</button>` : ''}
        </div>
      </div>
    `;
  }).join('');
}

async function loadAccounts() {
  const res = await nativeCall('listAccounts');
  if (res.success) {
    state.accounts = res.accounts || [];
    state.current_account_id = res.current_account_id || null;
    state.ide_running = !!res.ide_running;
    state.recommendation = res.recommendation || null;
    const accCount = document.getElementById('tab-accounts-count');
    if (accCount) accCount.textContent = String(state.accounts.length);
    render();
  }
}

async function smartSwitch() {
  showToast(t('toastSmartSwitching'), 'info');
  const res = await nativeCall('smartSwitch');
  if (res.success) {
    showToast(t('toastSwitchedTo').replace('{email}', res.account.email || 'best account'), 'success');
    await loadAccounts();
  } else {
    showToast(res.error || t('toastNoEligibleAccount'), 'error');
  }
}

async function importSession() {
  const res = await nativeCall('importCurrentSession');
  if (res.success) {
    showToast(t('toastImported').replace('{email}', res.account.email), 'success');
    await loadAccounts();
  } else {
    showToast(res.error || t('toastImportFailed'), 'error');
  }
}

async function switchAccount(accountId) {
  showToast(t('toastSwitching'), 'info');
  const res = await nativeCall('switchAccount', { accountId });
  if (res.success) {
    showToast(t('toastSwitchedTo').replace('{email}', res.account.email || 'account'), 'success');
    await loadAccounts();
  } else {
    showToast(res.error || t('toastSwitchFailed'), 'error');
  }
}

async function refreshAccount(accountId) {
  const res = await nativeCall('refreshAccount', { accountId });
  if (res.success) {
    showToast(t('toastQuotaUpdated'), 'success');
  } else {
    showToast(res.error || t('toastRefreshFailed'), 'error');
  }
  await loadAccounts();
}

async function refreshAll() {
  const btn = document.getElementById('btn-refresh-all');
  btn.disabled = true;
  const res = await nativeCall('refreshAllAccounts');
  btn.disabled = false;
  if (res.failed_count > 0) {
    showToast(res.error_summary || t('toastSomeFailed').replace('{n}', res.failed_count), 'error');
  } else {
    showToast(t('toastAllRefreshed'), 'success');
  }
  await loadAccounts();
}

async function deleteAccount(accountId) {
  const res = await nativeCall('deleteAccount', { accountId });
  if (res.success) {
    showToast(t('toastAccountRemoved'), 'success');
    await loadAccounts();
  } else {
    showToast(res.error || t('toastDeleteFailed'), 'error');
  }
}

async function relaunchIde() {
  const res = await nativeCall('relaunchAntigravity');
  if (res.success) {
    showToast(t('toastLaunched'), 'success');
    setTimeout(loadAccounts, 1500);
  } else {
    showToast(res.error || t('toastLaunchFailed'), 'error');
  }
}

function openEditModal(accountId) {
  const acc = state.accounts.find((a) => a.id === accountId);
  if (!acc) return;
  state.editingAccountId = accountId;
  document.getElementById('edit-email').textContent = acc.email;
  document.getElementById('edit-label-input').value = acc.label || '';
  document.getElementById('edit-priority-input').value = String(acc.priority || 3);
  document.getElementById('edit-tier-input').value = acc.tier_override || 'auto';
  document.getElementById('edit-protected-input').checked = !!acc.protected;
  document.getElementById('edit-modal').classList.remove('hidden');
}

function closeModal(id) {
  document.getElementById(id).classList.add('hidden');
}

async function openSettingsModal() {
  const res = await nativeCall('getSettings');
  if (res.success) {
    document.getElementById('set-locale').value = res.ui_locale || 'vi';
    document.getElementById('set-launch-login').checked = !!res.launch_at_login;
    document.getElementById('set-relaunch-ide').checked = !!res.relaunch_after_switch;
    document.getElementById('set-auto-import').checked = res.auto_import_new_session !== false;
    document.getElementById('set-auto-quota').checked = !!res.auto_check_quota;
    document.getElementById('set-interval').value = String(res.auto_check_interval_minutes || 10);
    document.getElementById('set-tier-priority').value = (res.tier_priority || ['ultra', 'pro_paid', 'pro_trial', 'free']).join(', ');
    document.getElementById('set-model-priority').value = (res.model_priority || ['neon', 'hydrogen']).join(', ');
    document.getElementById('set-model-mode').value = res.model_mode || 'medium';
    document.getElementById('set-auto-switch').checked = res.auto_switch_on_exhausted !== false;
    document.getElementById('set-switch-threshold').value = String(res.auto_switch_threshold_percent != null ? res.auto_switch_threshold_percent : 10);
    document.getElementById('set-cf-token').value = res.cf_tunnel_token || '';
    document.getElementById('set-cf-domain').value = res.cf_tunnel_domain || '';
    document.getElementById('set-github-repo').value = res.github_update_repo || '';
    document.getElementById('set-github-interval').value = String(Math.max(10, Number(res.github_check_interval_minutes) || 10));
    document.getElementById('app-version-label').textContent = `v${res.app_version || '1.0.0'}`;
    document.getElementById('settings-modal').classList.remove('hidden');
  }
}

function updateLanModalFields(res) {
  document.getElementById('lan-enabled').checked = !!res.enabled;
  document.getElementById('lan-address').value = `${res.ip || '127.0.0.1'}:${res.port || 48721}`;
  document.getElementById('lan-server-pin').value = res.pin || '';
  document.getElementById('cf-enabled').checked = !!res.cf_enabled;
  const cfLoginBtn = document.getElementById('btn-cf-login');
  if (cfLoginBtn) {
    cfLoginBtn.textContent = res.cf_logged_in ? t('cfLoggedIn') : t('cfLoginBtn');
  }
  const cfRow = document.getElementById('cf-address-row');
  if (res.cf_enabled) {
    cfRow.classList.remove('hidden');
    cfRow.style.display = 'flex';
    document.getElementById('cf-address').value = res.cf_url || '';
  } else {
    cfRow.classList.add('hidden');
    cfRow.style.display = 'none';
  }
  if (res.peer_host && !document.getElementById('lan-peer-host').value) {
    document.getElementById('lan-peer-host').value = res.peer_host;
  }
  if (res.peer_pin && !document.getElementById('lan-peer-pin').value) {
    document.getElementById('lan-peer-pin').value = res.peer_pin;
  }
}

async function openLanSyncModal() {
  const res = await nativeCall('getLanSyncStatus');
  if (res.success) {
    updateLanModalFields(res);
    document.getElementById('lan-modal').classList.remove('hidden');
  }
}

// Event bindings
document.addEventListener('DOMContentLoaded', async () => {
  const settings = await nativeCall('getSettings');
  if (settings) {
    if (settings.ui_locale) state.locale = settings.ui_locale;
    state.auto_switch_on_exhausted = settings.auto_switch_on_exhausted !== false;
  }
  await loadAccounts();
  await loadSkills();
  await loadChatGPTAccounts();
  await loadChatGPTSkills();

  document.getElementById('btn-banner-notes').addEventListener('click', () => {
    if (state.availableUpdate && state.availableUpdate.release_url) {
      nativeCall('openExternalUrl', { url: state.availableUpdate.release_url });
    }
  });
  document.getElementById('btn-banner-install').addEventListener('click', async () => {
    if (!state.availableUpdate) return;
    const btn = document.getElementById('btn-banner-install');
    btn.disabled = true;
    showToast(t('updatingFromGitHub').replace('{v}', state.availableUpdate.latest_version || ''), 'info');
    const res = await nativeCall('updateAppFromGitHub', { repo: state.availableUpdate.repo || '' });
    btn.disabled = false;
    if (!res.success) {
      showToast(res.error || t('toastGitHubUpdateFailed'), 'error');
    }
  });
  document.getElementById('btn-banner-dismiss').addEventListener('click', () => {
    state.updateDismissed = true;
    renderUpdateBanner();
  });

  setTimeout(checkForAppUpdate, 3000);
  scheduleGitHubUpdateTimer((settings && settings.github_check_interval_minutes) || 10);

  document.getElementById('tab-accounts').addEventListener('click', () => switchMainTab('accounts'));
  document.getElementById('tab-skills').addEventListener('click', () => switchMainTab('skills'));
  document.getElementById('tab-chatgpt').addEventListener('click', () => switchMainTab('chatgpt'));
  document.getElementById('tab-chatgpt-skills').addEventListener('click', () => switchMainTab('chatgpt-skills'));

  document.getElementById('chatgpt-search-input').addEventListener('input', renderChatGPT);
  document.getElementById('btn-chatgpt-refresh-all').addEventListener('click', refreshAllChatGPTAccounts);
  document.getElementById('btn-chatgpt-new-login').addEventListener('click', prepareNewChatGPTLogin);
  document.getElementById('btn-chatgpt-import').addEventListener('click', importChatGPTSession);
  document.getElementById('btn-chatgpt-sync').addEventListener('click', async () => {
    const st = await nativeCall('getLanSyncStatus');
    const host = (st && st.peer_host) || document.getElementById('lan-peer-host').value || '';
    const pin = (st && st.peer_pin) || document.getElementById('lan-peer-pin').value || '';
    if (!host || !pin) {
      await openLanSyncModal();
      showToast(t('skillsNeedPeerSetup'), 'info');
      return;
    }
    const btn = document.getElementById('btn-chatgpt-sync');
    btn.disabled = true;
    const res = await nativeCall('syncChatGPTFromLanPeer', { host, pin });
    btn.disabled = false;
    if (res.success) {
      showToast(t('chatgptSynced').replace('{n}', res.synced_count || 0).replace('{pulled}', res.pulled_count || 0).replace('{pushed}', res.pushed_count || 0), 'success');
      await loadChatGPTAccounts();
    } else {
      showToast(res.error || t('toastLanSyncFailed'), 'error');
    }
  });
  document.getElementById('btn-chatgpt-save-edit').addEventListener('click', async () => {
    if (!state.editingChatGPTAccountId) return;
    const label = document.getElementById('chatgpt-edit-label-input').value;
    const isProtected = document.getElementById('chatgpt-edit-protected-input').checked;
    const res = await nativeCall('updateChatGPTAccountMeta', {
      accountId: state.editingChatGPTAccountId,
      label,
      protected: isProtected
    });
    if (res.success) {
      closeModal('chatgpt-edit-modal');
      await loadChatGPTAccounts();
    } else {
      showToast(res.error || t('toastSaveFailed'), 'error');
    }
  });

  document.getElementById('chatgpt-skills-search-input').addEventListener('input', renderChatGPTSkillsTable);
  document.getElementById('btn-chatgpt-skills-refresh').addEventListener('click', loadChatGPTSkills);
  document.getElementById('btn-chatgpt-skills-open-dir').addEventListener('click', () => nativeCall('openChatGPTSkillsFolder', { skillName: '' }));
  document.getElementById('btn-chatgpt-skills-sync').addEventListener('click', async () => {
    const st = await nativeCall('getLanSyncStatus');
    const host = (st && st.peer_host) || document.getElementById('lan-peer-host').value || '';
    const pin = (st && st.peer_pin) || document.getElementById('lan-peer-pin').value || '';
    if (host && pin) {
      document.getElementById('lan-peer-host').value = host;
      document.getElementById('lan-peer-pin').value = pin;
      await runTwoWaySkillSync(host, pin, document.getElementById('btn-chatgpt-skills-sync'), 'chatgpt');
    } else {
      await openLanSyncModal();
      showToast(t('skillsNeedPeerSetup'), 'info');
    }
  });

  document.getElementById('skills-search-input').addEventListener('input', renderSkillsTable);
  document.getElementById('btn-skills-refresh').addEventListener('click', loadSkills);
  document.getElementById('btn-skills-open-dir').addEventListener('click', () => nativeCall('openSkillsFolder', { skillName: '' }));
  document.getElementById('btn-skill-view-open-dir').addEventListener('click', () => {
    const action = state.viewingSkillProvider === 'chatgpt' ? 'openChatGPTSkillsFolder' : 'openSkillsFolder';
    nativeCall(action, { skillName: state.viewingSkillName || '' });
  });
  document.getElementById('skill-view-file-select').addEventListener('change', (e) => {
    const map = state.viewingSkillProvider === 'chatgpt' ? state.chatgptSkills : state.skills;
    const sk = map && map[state.viewingSkillName];
    if (!sk || !sk.files) return;
    document.getElementById('skill-view-content').textContent = sk.files[e.target.value] || '';
  });
  document.getElementById('btn-skills-tab-sync').addEventListener('click', async () => {
    const st = await nativeCall('getLanSyncStatus');
    const host = (st && st.peer_host) || document.getElementById('lan-peer-host').value || '';
    const pin = (st && st.peer_pin) || document.getElementById('lan-peer-pin').value || '';
    if (host && pin) {
      document.getElementById('lan-peer-host').value = host;
      document.getElementById('lan-peer-pin').value = pin;
      await runTwoWaySkillSync(host, pin, document.getElementById('btn-skills-tab-sync'));
    } else {
      await openLanSyncModal();
      showToast(t('skillsNeedPeerSetup'), 'info');
    }
  });

  document.getElementById('search-input').addEventListener('input', render);
  document.getElementById('btn-toggle-autoswitch').addEventListener('click', async () => {
    const nextVal = !state.auto_switch_on_exhausted;
    const res = await nativeCall('saveSettings', { settings: { auto_switch_on_exhausted: nextVal } });
    if (res.success) {
      state.auto_switch_on_exhausted = res.auto_switch_on_exhausted !== false;
      render();
      showToast(state.auto_switch_on_exhausted ? t('autoSwitchOn') : t('autoSwitchOff'), 'success');
    }
  });
  document.getElementById('btn-lan-sync').addEventListener('click', openLanSyncModal);
  document.getElementById('btn-smart-switch').addEventListener('click', smartSwitch);
  document.getElementById('btn-import-session').addEventListener('click', importSession);
  document.getElementById('btn-refresh-all').addEventListener('click', refreshAll);
  document.getElementById('btn-settings').addEventListener('click', openSettingsModal);
  document.getElementById('btn-detach').addEventListener('click', () => nativeCall('detachWindow'));

  document.getElementById('btn-save-edit').addEventListener('click', async () => {
    if (!state.editingAccountId) return;
    const label = document.getElementById('edit-label-input').value;
    const priority = Number(document.getElementById('edit-priority-input').value || 3);
    const tierOverride = document.getElementById('edit-tier-input').value || 'auto';
    const isProtected = document.getElementById('edit-protected-input').checked;
    const res = await nativeCall('updateAccountMeta', {
      accountId: state.editingAccountId,
      label,
      priority,
      tierOverride,
      protected: isProtected
    });
    if (res.success) {
      closeModal('edit-modal');
      await loadAccounts();
    } else {
      showToast(res.error || t('toastSaveFailed'), 'error');
    }
  });

  document.getElementById('btn-save-settings').addEventListener('click', async () => {
    const payload = {
      ui_locale: document.getElementById('set-locale').value,
      launch_at_login: document.getElementById('set-launch-login').checked,
      relaunch_after_switch: document.getElementById('set-relaunch-ide').checked,
      auto_import_new_session: document.getElementById('set-auto-import').checked,
      auto_check_quota: document.getElementById('set-auto-quota').checked,
      auto_check_interval_minutes: Number(document.getElementById('set-interval').value),
      tier_priority: document.getElementById('set-tier-priority').value.split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
      model_priority: document.getElementById('set-model-priority').value.split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
      model_mode: document.getElementById('set-model-mode').value,
      auto_switch_on_exhausted: document.getElementById('set-auto-switch').checked,
      auto_switch_threshold_percent: Number(document.getElementById('set-switch-threshold').value),
      cf_tunnel_token: document.getElementById('set-cf-token').value,
      cf_tunnel_domain: document.getElementById('set-cf-domain').value,
      github_update_repo: document.getElementById('set-github-repo').value,
      github_check_interval_minutes: Math.max(10, Number(document.getElementById('set-github-interval').value) || 10)
    };
    const res = await nativeCall('saveSettings', { settings: payload });
    if (res.success) {
      state.locale = res.ui_locale || 'vi';
      state.auto_switch_on_exhausted = res.auto_switch_on_exhausted !== false;
      scheduleGitHubUpdateTimer(res.github_check_interval_minutes || 10);
      closeModal('settings-modal');
      applyLocale();
      render();
      renderSkillsTable();
      showToast(t('toastSettingsSaved'), 'success');
    }
  });

  document.getElementById('btn-open-data').addEventListener('click', () => nativeCall('openAppSupportFolder'));
  document.getElementById('btn-google-perms').addEventListener('click', () =>
    nativeCall('openExternalUrl', { url: 'https://myaccount.google.com/permissions' })
  );

  // LAN Sync bindings
  document.getElementById('lan-enabled').addEventListener('change', async (e) => {
    const res = await nativeCall('setLanSyncEnabled', { enabled: e.target.checked, port: 48721, regeneratePin: false });
    if (res.success) {
      updateLanModalFields(res);
      showToast(res.enabled ? t('toastLanEnabled') : t('toastLanDisabled'), 'success');
    } else {
      e.target.checked = !e.target.checked;
      showToast(res.error || t('toastLanToggleFailed'), 'error');
    }
  });

  document.getElementById('btn-regen-pin').addEventListener('click', async () => {
    const enabled = document.getElementById('lan-enabled').checked;
    const res = await nativeCall('setLanSyncEnabled', { enabled, port: 48721, regeneratePin: true });
    if (res.success) {
      updateLanModalFields(res);
      showToast(t('toastPinRegenerated'), 'success');
    }
  });

  document.getElementById('btn-copy-lan-ip').addEventListener('click', () => {
    const val = document.getElementById('lan-address').value;
    if (navigator.clipboard && val) {
      navigator.clipboard.writeText(val);
      showToast(t('toastCopied').replace('{val}', val), 'success');
    }
  });

  document.getElementById('cf-enabled').addEventListener('change', async (e) => {
    if (e.target.checked) {
      showToast(t('toastCfStarting'), 'info');
    }
    const res = await nativeCall('setCloudflareTunnelEnabled', { enabled: e.target.checked });
    if (res.success) {
      updateLanModalFields(res);
      showToast(res.cf_enabled ? (res.cf_url ? t('toastCfReady').replace('{url}', res.cf_url) : t('toastCfStarted')) : t('toastCfStopped'), 'success');
    } else {
      e.target.checked = !e.target.checked;
      showToast(res.error || t('toastCfToggleFailed'), 'error');
    }
  });

  document.getElementById('btn-cf-login').addEventListener('click', async () => {
    const btn = document.getElementById('btn-cf-login');
    btn.disabled = true;
    showToast(t('toastCfOpeningLogin'), 'info');
    const res = await nativeCall('loginCloudflare');
    btn.disabled = false;
    if (res.success) {
      showToast(t('toastCfLoginSaved'), 'success');
      const status = await nativeCall('getLanSyncStatus');
      if (status.success) updateLanModalFields(status);
    } else {
      showToast(res.error || t('toastCfLoginFailed'), 'error');
    }
  });

  document.getElementById('btn-copy-cf-url').addEventListener('click', () => {
    const val = document.getElementById('cf-address').value;
    if (navigator.clipboard && val) {
      navigator.clipboard.writeText(val);
      showToast(t('toastCopied').replace('{val}', val), 'success');
    }
  });

  document.getElementById('btn-sync-from-peer').addEventListener('click', async () => {
    const host = document.getElementById('lan-peer-host').value;
    const pin = document.getElementById('lan-peer-pin').value;
    const btn = document.getElementById('btn-sync-from-peer');
    btn.disabled = true;
    const res = await nativeCall('syncFromLanPeer', { host, pin });
    btn.disabled = false;
    if (res.success) {
      showToast(t('toastSyncedAccounts').replace('{n}', res.synced_count || 0).replace('{pulled}', res.pulled_count || 0).replace('{pushed}', res.pushed_count || 0), 'success');
      closeModal('lan-modal');
      await loadAccounts();
    } else {
      showToast(res.error || t('toastLanSyncFailed'), 'error');
    }
  });

  document.getElementById('btn-update-github').addEventListener('click', async () => {
    const repo = document.getElementById('set-github-repo').value;
    const btn = document.getElementById('btn-update-github');
    btn.disabled = true;
    showToast(t('checkingGitHub'), 'info');
    const res = await nativeCall('updateAppFromGitHub', { repo });
    btn.disabled = false;
    if (res.success && res.up_to_date) {
      showToast(t('alreadyLatest').replace('{v}', res.current_version || res.latest_version || '1.0.0'), 'success');
    } else if (res.success) {
      showToast(t('updatingFromGitHub').replace('{v}', res.latest_version || ''), 'success');
    } else {
      showToast(res.error || t('toastGitHubUpdateFailed'), 'error');
    }
  });

  // 1-click VI / EN language toggle
  const langBtn = document.getElementById('btn-lang-toggle');
  if (langBtn) {
    langBtn.addEventListener('click', async () => {
      const nextLocale = state.locale === 'en' ? 'vi' : 'en';
      state.locale = nextLocale;
      applyLocale();
      render();
      renderSkillsTable();
      if (!document.getElementById('skills-compare-modal').classList.contains('hidden')) {
        renderSkillsSummary();
        updateSkillsResolveStatus();
        renderSkillsDiff();
      }
      await nativeCall('saveSettings', { settings: { ui_locale: nextLocale } });
    });
  }

  // 2-Way Custom Skill Sync bindings
  document.getElementById('btn-sync-skills').addEventListener('click', async () => {
    const host = document.getElementById('lan-peer-host').value;
    const pin = document.getElementById('lan-peer-pin').value;
    await runTwoWaySkillSync(host, pin, document.getElementById('btn-sync-skills'));
  });

  document.getElementById('btn-skills-detach').addEventListener('click', () => {
    nativeCall('detachWindow');
  });

  document.getElementById('skills-file-select').addEventListener('change', (e) => {
    state.activeSkillFile = e.target.value;
    renderSkillsDiff();
  });

  document.getElementById('btn-diff-split').addEventListener('click', () => {
    state.diffViewMode = 'split';
    document.getElementById('btn-diff-split').classList.add('active');
    document.getElementById('btn-diff-unified').classList.remove('active');
    renderSkillsDiff();
  });

  document.getElementById('btn-diff-unified').addEventListener('click', () => {
    state.diffViewMode = 'unified';
    document.getElementById('btn-diff-unified').classList.add('active');
    document.getElementById('btn-diff-split').classList.remove('active');
    renderSkillsDiff();
  });

  ['use_local', 'use_remote', 'skip'].forEach((choice) => {
    const idMap = { use_local: 'btn-resolve-local', use_remote: 'btn-resolve-remote', skip: 'btn-resolve-skip' };
    document.getElementById(idMap[choice]).addEventListener('click', () => {
      const conflicts = (state.skillCompare && state.skillCompare.conflicts) || [];
      const active = conflicts[state.activeConflictIdx];
      if (!active) return;
      state.skillResolutions[active.name] = choice;
      renderSkillsCompareTabs();
      updateResolutionButtons(choice);
      updateSkillsResolveStatus();
    });
  });

  document.getElementById('btn-apply-skills-sync').addEventListener('click', async () => {
    const cmp = state.skillCompare;
    if (!cmp) return;
    const conflicts = cmp.conflicts || [];
    const unresolved = conflicts.find((c) => !state.skillResolutions[c.name]);
    if (unresolved) {
      showToast(t('skillsSelectResolution').replace('{name}', unresolved.name), 'error');
      const idx = conflicts.indexOf(unresolved);
      if (idx >= 0) {
        state.activeConflictIdx = idx;
        selectActiveConflictSkill();
      }
      return;
    }

    const host = document.getElementById('lan-peer-host').value;
    const pin = document.getElementById('lan-peer-pin').value;
    const btn = document.getElementById('btn-apply-skills-sync');
    btn.disabled = true;
    const applyAction = state.skillCompareProvider === 'chatgpt' ? 'applyChatGPTSkillsSyncWithPeer' : 'applySkillsSyncWithPeer';
    const res = await nativeCall(applyAction, {
      host,
      pin,
      resolutions: state.skillResolutions
    });
    btn.disabled = false;
    if (res.success) {
      closeModal('skills-compare-modal');
      showToast(t('skillsSyncDone').replace('{pulled}', res.pulled).replace('{pushed}', res.pushed).replace('{resolved}', res.resolved).replace('{skipped}', res.skipped), 'success');
      if (state.skillCompareProvider === 'chatgpt') await loadChatGPTSkills();
      else await loadSkills();
    } else {
      showToast(res.error || t('toastSkillSyncFailed'), 'error');
    }
  });

  addNativeEventListener('accountsChanged', loadAccounts);
  addNativeEventListener('skillsChanged', loadSkills);
  addNativeEventListener('chatgptAccountsChanged', loadChatGPTAccounts);
  addNativeEventListener('chatgptSkillsChanged', loadChatGPTSkills);
  addNativeEventListener('popoverOpened', checkForAppUpdate);
  addNativeEventListener('lanSyncUpdated', (data) => {
    if (data && data.success) updateLanModalFields(data);
  });
});

// ========================
// Skills Table & Viewer UI
// ========================

function renderUpdateBanner() {
  const banner = document.getElementById('update-banner');
  const txt = document.getElementById('update-banner-text');
  if (!banner || !txt) return;
  if (state.availableUpdate && state.availableUpdate.has_update && !state.updateDismissed) {
    txt.textContent = t('updateBannerText').replace('{v}', state.availableUpdate.latest_version || '');
    banner.classList.remove('hidden');
  } else {
    banner.classList.add('hidden');
  }
}

let ghCheckTimer = null;
function scheduleGitHubUpdateTimer(minutes) {
  if (ghCheckTimer) clearInterval(ghCheckTimer);
  const mins = Math.max(10, Number(minutes) || 10);
  ghCheckTimer = setInterval(checkForAppUpdate, mins * 60 * 1000);
}

async function checkForAppUpdate() {
  try {
    const res = await nativeCall('checkGitHubUpdate');
    if (res && res.success && res.has_update) {
      const prevVer = state.availableUpdate && state.availableUpdate.latest_version;
      if (prevVer !== res.latest_version) {
        state.updateDismissed = false;
      }
      state.availableUpdate = res;
      renderUpdateBanner();
    }
  } catch (e) {}
}

function switchMainTab(tab) {
  state.activeTab = tab;
  document.getElementById('tab-accounts').classList.toggle('active', tab === 'accounts');
  document.getElementById('tab-skills').classList.toggle('active', tab === 'skills');
  document.getElementById('tab-chatgpt').classList.toggle('active', tab === 'chatgpt');
  document.getElementById('tab-chatgpt-skills').classList.toggle('active', tab === 'chatgpt-skills');
  document.getElementById('view-accounts').classList.toggle('hidden', tab !== 'accounts');
  document.getElementById('view-skills').classList.toggle('hidden', tab !== 'skills');
  document.getElementById('view-chatgpt').classList.toggle('hidden', tab !== 'chatgpt');
  document.getElementById('view-chatgpt-skills').classList.toggle('hidden', tab !== 'chatgpt-skills');
  if (tab === 'skills') loadSkills();
  if (tab === 'chatgpt') loadChatGPTAccounts();
  if (tab === 'chatgpt-skills') loadChatGPTSkills();
}

async function loadChatGPTAccounts() {
  const res = await nativeCall('listChatGPTAccounts');
  if (res && res.success) {
    state.chatgptAccounts = res.accounts || [];
    state.chatgptCurrentId = res.current_account_id || null;
    state.chatgptRunning = !!res.app_running;
    const cnt = document.getElementById('tab-chatgpt-count');
    if (cnt) cnt.textContent = String(state.chatgptAccounts.length);
    renderChatGPT();
  }
}

function renderChatGPT() {
  const hero = document.getElementById('chatgpt-hero');
  const listEl = document.getElementById('chatgpt-accounts-list');
  if (!hero || !listEl) return;

  const activeAcc = state.chatgptAccounts.find((a) => a.id === state.chatgptCurrentId);
  if (!activeAcc) {
    hero.innerHTML = `<div style="font-size:12px;color:var(--muted)">${escapeHtml(t('chatgptNoActive'))}</div>`;
  } else {
    hero.innerHTML = `
      <div class="hero-header">
        <div>
          <div class="hero-email">${escapeHtml(activeAcc.email)}</div>
          <div class="hero-meta">
            <span class="badge badge-active">${t('active')}</span>
            <span class="badge">${state.chatgptRunning ? t('chatgptRunning') : t('chatgptStopped')}</span>
            ${activeAcc.plan_type ? `<span class="badge badge-tier">${escapeHtml(activeAcc.plan_type.toUpperCase())}</span>` : ''}
            ${activeAcc.source_machine ? `<span class="badge badge-machine">💻 ${escapeHtml(activeAcc.source_machine)}</span>` : ''}
            ${activeAcc.label ? `<span class="badge">${escapeHtml(activeAcc.label)}</span>` : ''}
          </div>
        </div>
        <div style="display:flex;gap:6px;">
          <button class="btn btn-secondary btn-sm" onclick="refreshChatGPTAccount('${activeAcc.id}')">${t('refreshBtn')}</button>
          <button class="btn btn-secondary btn-sm" onclick="relaunchChatGPT()">${t('chatgptRelaunch')}</button>
        </div>
      </div>
      ${renderQuotaHtml(activeAcc.quota, 6)}
    `;
  }

  const q = ((document.getElementById('chatgpt-search-input') && document.getElementById('chatgpt-search-input').value) || '').trim().toLowerCase();
  const filtered = state.chatgptAccounts.filter((a) => {
    if (!q) return true;
    return (a.email || '').toLowerCase().includes(q) || (a.label || '').toLowerCase().includes(q) || (a.source_machine || '').toLowerCase().includes(q);
  });

  if (filtered.length === 0) {
    listEl.innerHTML = `<div class="empty-state">${escapeHtml(t('chatgptEmpty'))}</div>`;
    return;
  }

  listEl.innerHTML = filtered.map((acc) => {
    const isActive = acc.id === state.chatgptCurrentId;
    return `
      <div class="account-card ${isActive ? 'active' : ''}">
        <div class="card-top">
          <div>
            <div class="card-email">${escapeHtml(acc.email)}</div>
            <div class="hero-meta">
              ${isActive ? `<span class="badge badge-active">${t('active')}</span>` : ''}
              ${acc.plan_type ? `<span class="badge badge-tier">${escapeHtml(acc.plan_type.toUpperCase())}</span>` : ''}
              ${acc.limit_reached ? `<span class="badge badge-danger">LIMIT</span>` : ''}
              ${acc.source_machine ? `<span class="badge badge-machine">💻 ${escapeHtml(acc.source_machine)}</span>` : ''}
              ${acc.label ? `<span class="badge">${escapeHtml(acc.label)}</span>` : ''}
              ${acc.protected ? `<span class="badge">🔒 ${t('protected')}</span>` : ''}
            </div>
          </div>
        </div>
        ${renderQuotaHtml(acc.quota, 6)}
        <div class="card-actions">
          ${!isActive ? `<button class="btn btn-primary btn-sm" onclick="switchChatGPTAccount('${acc.id}')">${t('switchBtn')}</button>` : ''}
          <button class="btn btn-secondary btn-sm" onclick="refreshChatGPTAccount('${acc.id}')">${t('refreshBtn')}</button>
          <button class="btn btn-secondary btn-sm" onclick="openChatGPTEditModal('${acc.id}')">${t('editBtn')}</button>
          ${!acc.protected ? `<button class="btn btn-danger btn-sm" onclick="deleteChatGPTAccount('${acc.id}')">${t('deleteBtn')}</button>` : ''}
        </div>
      </div>
    `;
  }).join('');
}

async function importChatGPTSession() {
  const res = await nativeCall('importCurrentChatGPTSession');
  if (res.success) {
    showToast(t('toastImported').replace('{email}', res.account.email), 'success');
    await loadChatGPTAccounts();
    if (res.account && res.account.id) {
      await refreshChatGPTAccount(res.account.id);
    }
  } else {
    showToast(res.error || t('toastImportFailed'), 'error');
  }
}

async function prepareNewChatGPTLogin() {
  const btn = document.getElementById('btn-chatgpt-new-login');
  if (btn) btn.disabled = true;
  showToast(state.locale === 'en' ? 'Backing up current session & opening ChatGPT login...' : 'Đang lưu phiên hiện tại & mở màn hình đăng nhập ChatGPT...', 'info');
  try {
    const res = await nativeCall('prepareNewChatGPTLogin');
    if (res && res.success) {
      showToast(state.locale === 'en' ? 'Sign in to the new account in ChatGPT, then click "+ Import current".' : 'Hãy đăng nhập acc mới trong ChatGPT, sau đó bấm "+ Lấy phiên hiện tại".', 'success');
      await loadChatGPTAccounts();
    } else {
      showToast((res && res.error) || t('toastSwitchFailed'), 'error');
    }
  } finally {
    if (btn) btn.disabled = false;
  }
}

async function refreshChatGPTAccount(accountId) {
  showToast(state.locale === 'en' ? 'Refreshing ChatGPT quota...' : 'Đang lấy quota ChatGPT...', 'info');
  const res = await nativeCall('refreshChatGPTAccount', { accountId });
  if (res.success) {
    await loadChatGPTAccounts();
    showToast(state.locale === 'en' ? 'ChatGPT quota updated!' : 'Đã cập nhật quota ChatGPT!', 'success');
  } else {
    showToast(res.error || (state.locale === 'en' ? 'Failed to fetch ChatGPT quota' : 'Không lấy được quota ChatGPT'), 'error');
  }
}

async function refreshAllChatGPTAccounts() {
  const btn = document.getElementById('btn-chatgpt-refresh-all');
  if (btn) btn.disabled = true;
  showToast(state.locale === 'en' ? 'Refreshing all ChatGPT quotas...' : 'Đang cập nhật quota tất cả ChatGPT...', 'info');
  try {
    const res = await nativeCall('refreshAllChatGPTAccounts');
    await loadChatGPTAccounts();
    if (res && res.success) {
      const ok = res.refreshed_count || 0;
      const tot = res.total_count || 0;
      const msg = state.locale === 'en'
        ? `Updated ${ok}/${tot} ChatGPT quotas`
        : `Đã cập nhật ${ok}/${tot} tài khoản ChatGPT`;
      showToast(msg, ok > 0 || tot === 0 ? 'success' : 'error');
    }
  } finally {
    if (btn) btn.disabled = false;
  }
}

async function switchChatGPTAccount(accountId) {
  showToast(t('toastSwitching'), 'info');
  const res = await nativeCall('switchChatGPTAccount', { accountId });
  if (res.success) {
    showToast(t('toastSwitchedTo').replace('{email}', res.account.email || 'ChatGPT'), 'success');
    await loadChatGPTAccounts();
  } else {
    showToast(res.error || t('toastSwitchFailed'), 'error');
  }
}

async function deleteChatGPTAccount(accountId) {
  const res = await nativeCall('deleteChatGPTAccount', { accountId });
  if (res.success) {
    showToast(t('toastAccountRemoved'), 'success');
    await loadChatGPTAccounts();
  } else {
    showToast(res.error || t('toastDeleteFailed'), 'error');
  }
}

async function relaunchChatGPT() {
  const res = await nativeCall('relaunchChatGPT');
  if (res.success) {
    showToast(t('chatgptRunning'), 'success');
    setTimeout(loadChatGPTAccounts, 1500);
  } else {
    showToast(res.error || t('toastLaunchFailed'), 'error');
  }
}

function openChatGPTEditModal(accountId) {
  const acc = state.chatgptAccounts.find((a) => a.id === accountId);
  if (!acc) return;
  state.editingChatGPTAccountId = accountId;
  document.getElementById('chatgpt-edit-email').textContent = acc.email;
  document.getElementById('chatgpt-edit-label-input').value = acc.label || '';
  document.getElementById('chatgpt-edit-protected-input').checked = !!acc.protected;
  document.getElementById('chatgpt-edit-modal').classList.remove('hidden');
}

async function loadChatGPTSkills() {
  const res = await nativeCall('listLocalChatGPTSkills');
  if (res && res.success) {
    state.chatgptSkills = res.skills || {};
    const cnt = document.getElementById('tab-chatgpt-skills-count');
    if (cnt) cnt.textContent = String(Object.keys(state.chatgptSkills).length);
    renderChatGPTSkillsTable();
  }
}

function renderChatGPTSkillsTable() {
  const wrap = document.getElementById('chatgpt-skills-table-wrap');
  if (!wrap) return;
  const q = ((document.getElementById('chatgpt-skills-search-input') && document.getElementById('chatgpt-skills-search-input').value) || '').trim().toLowerCase();
  const names = Object.keys(state.chatgptSkills || {}).sort().filter((name) => {
    if (!q) return true;
    const desc = extractSkillDescription(state.chatgptSkills[name]).toLowerCase();
    return name.toLowerCase().includes(q) || desc.includes(q);
  });
  if (names.length === 0) {
    wrap.innerHTML = `<div class="skills-empty">${escapeHtml(t('chatgptSkillsEmpty'))}</div>`;
    return;
  }
  const rowsHtml = names.map((name) => {
    const sk = state.chatgptSkills[name];
    const desc = extractSkillDescription(sk);
    const fileCount = Object.keys(sk.files || {}).length;
    return `<tr data-skill="${escapeHtml(name)}">
      <td class="skill-name-cell">
        <strong>/${escapeHtml(name)}</strong>
        ${desc ? `<div class="skill-desc-snippet">${escapeHtml(desc)}</div>` : ''}
      </td>
      <td><span class="ver-pill">${escapeHtml(formatSkillVersion(sk))}</span></td>
      <td>${fileCount}</td>
      <td style="color:var(--muted);font-size:11px;white-space:nowrap;">${escapeHtml(formatShortTime(sk.updated_at))}</td>
    </tr>`;
  }).join('');
  wrap.innerHTML = `<table class="skills-table">
    <thead><tr>
      <th>${escapeHtml(t('skillsColName'))}</th>
      <th style="width:66px;">${escapeHtml(t('skillsColVersion'))}</th>
      <th style="width:50px;">${escapeHtml(t('skillsColFiles'))}</th>
      <th style="width:105px;">${escapeHtml(t('skillsColUpdated'))}</th>
    </tr></thead>
    <tbody>${rowsHtml}</tbody>
  </table>`;
  wrap.querySelectorAll('tbody tr').forEach((tr) => {
    tr.addEventListener('click', () => openSkillViewModal(tr.getAttribute('data-skill'), 'chatgpt'));
  });
}

async function loadSkills() {
  const res = await nativeCall('listLocalSkills');
  if (res && res.success) {
    state.skills = res.skills || {};
    const countEl = document.getElementById('tab-skills-count');
    if (countEl) countEl.textContent = String(Object.keys(state.skills).length);
    renderSkillsTable();
  }
}

function extractSkillDescription(skill) {
  const files = (skill && skill.files) || {};
  const md = files['SKILL.md'] || '';
  if (!md) return '';
  const normalized = String(md).replace(/\r\n/g, '\n');
  const fmMatch = normalized.match(/^---\s*\n([\s\S]*?)\n---/);
  if (fmMatch) {
    const lines = fmMatch[1].split('\n');
    for (let i = 0; i < lines.length; i++) {
      const m = lines[i].match(/^description:\s*(.*)$/i);
      if (!m) continue;
      let val = (m[1] || '').trim();
      if (/^[>|][+-]?$/.test(val) || !val) {
        const parts = [];
        for (let j = i + 1; j < lines.length; j++) {
          if (/^\s+/.test(lines[j])) {
            const t = lines[j].trim();
            if (t) parts.push(t);
          } else if (lines[j].trim() === '') {
            continue;
          } else {
            break;
          }
        }
        if (parts.length) return parts.join(' ');
      } else {
        return val.replace(/^["']|["']$/g, '').trim();
      }
    }
  }
  const firstLine = normalized.split('\n').map((l) => l.replace(/^#+\s*/, '').trim()).find((l) => l && l !== '---');
  return firstLine || '';
}

function formatSkillVersion(sk) {
  if (!sk) return 'v1';
  let ver = '';
  if (sk.display_version) {
    ver = String(sk.display_version).trim();
  } else {
    const md = (sk.files && sk.files['SKILL.md']) || '';
    const fmMatch = String(md).replace(/\r\n/g, '\n').match(/^---\s*\n([\s\S]*?)\n---/);
    if (fmMatch) {
      const vMatch = fmMatch[1].match(/^version:\s*["']?v?([^"'\n]+)["']?/im);
      if (vMatch && vMatch[1]) ver = vMatch[1].trim();
    }
  }
  if (!ver) ver = String(sk.version || 1);
  ver = ver.replace(/^v/i, '');
  return `v${ver}`;
}

function formatShortTime(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleString(state.locale === 'en' ? 'en-US' : 'vi-VN', {
    month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit'
  });
}

function renderSkillsTable() {
  const wrap = document.getElementById('skills-table-wrap');
  if (!wrap) return;
  const q = ((document.getElementById('skills-search-input') && document.getElementById('skills-search-input').value) || '').trim().toLowerCase();
  const names = Object.keys(state.skills || {}).sort().filter((name) => {
    if (!q) return true;
    const desc = extractSkillDescription(state.skills[name]).toLowerCase();
    return name.toLowerCase().includes(q) || desc.includes(q);
  });

  if (names.length === 0) {
    wrap.innerHTML = `<div class="skills-empty">${escapeHtml(t('skillsEmpty'))}</div>`;
    return;
  }

  const rowsHtml = names.map((name) => {
    const sk = state.skills[name];
    const desc = extractSkillDescription(sk);
    const fileCount = Object.keys(sk.files || {}).length;
    const ver = sk.version || 1;
    return `<tr data-skill="${escapeHtml(name)}">
      <td class="skill-name-cell">
        <strong>/${escapeHtml(name)}</strong>
        ${desc ? `<div class="skill-desc-snippet">${escapeHtml(desc)}</div>` : ''}
      </td>
      <td><span class="ver-pill">${escapeHtml(formatSkillVersion(sk))}</span></td>
      <td>${fileCount}</td>
      <td style="color:var(--muted);font-size:11px;white-space:nowrap;">${escapeHtml(formatShortTime(sk.updated_at))}</td>
    </tr>`;
  }).join('');

  wrap.innerHTML = `<table class="skills-table">
    <thead>
      <tr>
        <th>${escapeHtml(t('skillsColName'))}</th>
        <th style="width:66px;">${escapeHtml(t('skillsColVersion'))}</th>
        <th style="width:50px;">${escapeHtml(t('skillsColFiles'))}</th>
        <th style="width:105px;">${escapeHtml(t('skillsColUpdated'))}</th>
      </tr>
    </thead>
    <tbody>${rowsHtml}</tbody>
  </table>`;

  wrap.querySelectorAll('tbody tr').forEach((tr) => {
    tr.addEventListener('click', () => {
      openSkillViewModal(tr.getAttribute('data-skill'));
    });
  });
}

function openSkillViewModal(skillName, provider = 'antigravity') {
  const map = provider === 'chatgpt' ? state.chatgptSkills : state.skills;
  const sk = map && map[skillName];
  if (!sk) return;
  state.viewingSkillProvider = provider;
  state.viewingSkillName = skillName;
  document.getElementById('skill-view-title').textContent = `/${skillName}`;
  document.getElementById('skill-view-version').textContent = formatSkillVersion(sk);
  const files = sk.files || {};
  const fileNames = Object.keys(files).sort();
  const sel = document.getElementById('skill-view-file-select');
  sel.innerHTML = fileNames.map((f) => `<option value="${escapeHtml(f)}">${escapeHtml(f)}</option>`).join('');
  const defaultFile = fileNames.includes('SKILL.md') ? 'SKILL.md' : (fileNames[0] || '');
  sel.value = defaultFile;
  document.getElementById('skill-view-content').textContent = files[defaultFile] || '';
  document.getElementById('skill-view-modal').classList.remove('hidden');
}

async function runTwoWaySkillSync(host, pin, btn, provider = 'antigravity') {
  if (btn) btn.disabled = true;
  state.skillCompareProvider = provider;
  const compareAction = provider === 'chatgpt' ? 'compareChatGPTSkillsWithPeer' : 'compareSkillsWithPeer';
  const applyAction = provider === 'chatgpt' ? 'applyChatGPTSkillsSyncWithPeer' : 'applySkillsSyncWithPeer';
  try {
    showToast(t('skillsComparing'), 'info');
    const res = await nativeCall(compareAction, { host, pin });
    if (!res.success) {
      showToast(res.error || t('toastSkillCompareFailed'), 'error');
      return;
    }

    const pullCount = (res.auto_pull || []).length;
    const pushCount = (res.auto_push || []).length;
    const sameCount = (res.same || []).length;
    const conflicts = res.conflicts || [];

    if (conflicts.length === 0) {
      if (pullCount === 0 && pushCount === 0) {
        showToast(sameCount > 0 ? t('skillsAllSynced').replace('{n}', sameCount) : t('skillsNoneFound'), 'success');
        return;
      }
      const applyRes = await nativeCall(applyAction, { host, pin, resolutions: {} });
      if (applyRes.success) {
        showToast(t('skillsAutoMerged').replace('{pulled}', applyRes.pulled).replace('{pushed}', applyRes.pushed).replace('{same}', applyRes.same), 'success');
        if (provider === 'chatgpt') await loadChatGPTSkills();
        else await loadSkills();
      } else {
        showToast(applyRes.error || t('toastSkillSyncFailed'), 'error');
      }
      return;
    }

    state.skillCompare = res;
    state.activeConflictIdx = 0;
    state.skillResolutions = {};
    conflicts.forEach((c) => { state.skillResolutions[c.name] = ''; });
    closeModal('lan-modal');
    openSkillsCompareModal();
  } catch (err) {
    showToast(String((err && err.message) || err || t('toastSkillSyncFailed')), 'error');
  } finally {
    if (btn) btn.disabled = false;
  }
}

// ========================
// Skills Compare / Diff UI
// ========================

function openSkillsCompareModal() {
  const modal = document.getElementById('skills-compare-modal');
  modal.classList.remove('hidden');
  renderSkillsSummary();
  renderSkillsCompareTabs();
  selectActiveConflictSkill();
  updateSkillsResolveStatus();
}

function renderSkillsSummary() {
  const cmp = state.skillCompare || {};
  const el = document.getElementById('skills-sync-summary');
  const pulls = (cmp.auto_pull || []).length;
  const pushes = (cmp.auto_push || []).length;
  const same = (cmp.same || []).length;
  const conflicts = (cmp.conflicts || []).length;
  el.innerHTML = [
    `<span class="summary-pill pull">${t('skillsSummaryPull').replace('{n}', pulls)}</span>`,
    `<span class="summary-pill push">${t('skillsSummaryPush').replace('{n}', pushes)}</span>`,
    `<span class="summary-pill">${t('skillsSummarySame').replace('{n}', same)}</span>`,
    `<span class="summary-pill conflict">${t('skillsSummaryConflict').replace('{n}', conflicts)}</span>`
  ].join('');
}

function renderSkillsCompareTabs() {
  const cmp = state.skillCompare || {};
  const conflicts = cmp.conflicts || [];
  const tabs = document.getElementById('skills-conflict-tabs');
  tabs.innerHTML = conflicts.map((c, idx) => {
    const choice = state.skillResolutions[c.name] || '';
    const dot = choice === 'use_local' ? '🟢' : choice === 'use_remote' ? '🔵' : choice === 'skip' ? '⚪' : '🟠';
    const lVer = formatSkillVersion(c.local);
    const rVer = formatSkillVersion(c.remote);
    return `<button class="conflict-tab ${idx === state.activeConflictIdx ? 'active' : ''}" data-idx="${idx}">
      <span class="res-dot">${dot}</span>
      <strong>/${escapeHtml(c.name)}</strong>
      <span class="ver-tag">${escapeHtml(lVer)} ↔ ${escapeHtml(rVer)}</span>
    </button>`;
  }).join('');

  tabs.querySelectorAll('.conflict-tab').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.activeConflictIdx = Number(btn.getAttribute('data-idx'));
      selectActiveConflictSkill();
    });
  });
}

function selectActiveConflictSkill() {
  renderSkillsCompareTabs();
  const cmp = state.skillCompare || {};
  const conflicts = cmp.conflicts || [];
  const active = conflicts[state.activeConflictIdx];
  if (!active) return;

  const lFiles = (active.local && active.local.files) || {};
  const rFiles = (active.remote && active.remote.files) || {};
  const allFiles = Array.from(new Set([...Object.keys(lFiles), ...Object.keys(rFiles)])).sort();
  const fileSelect = document.getElementById('skills-file-select');
  fileSelect.innerHTML = allFiles.map((f) => {
    const changed = (lFiles[f] ?? null) !== (rFiles[f] ?? null);
    return `<option value="${escapeHtml(f)}">${changed ? '● ' : ''}${escapeHtml(f)}</option>`;
  }).join('');

  const defaultFile = allFiles.includes('SKILL.md')
    ? 'SKILL.md'
    : (allFiles.find((f) => (lFiles[f] ?? null) !== (rFiles[f] ?? null)) || allFiles[0] || '');
  state.activeSkillFile = defaultFile;
  fileSelect.value = defaultFile;

  updateResolutionButtons(state.skillResolutions[active.name] || '');
  renderSkillsDiff();
}

function updateResolutionButtons(choice) {
  document.getElementById('btn-resolve-local').classList.toggle('chosen', choice === 'use_local');
  document.getElementById('btn-resolve-remote').classList.toggle('chosen', choice === 'use_remote');
  document.getElementById('btn-resolve-skip').classList.toggle('chosen', choice === 'skip');
}

function updateSkillsResolveStatus() {
  const conflicts = (state.skillCompare && state.skillCompare.conflicts) || [];
  const done = conflicts.filter((c) => !!state.skillResolutions[c.name]).length;
  document.getElementById('skills-resolve-status').textContent = t('skillsResolvedProgress').replace('{done}', done).replace('{total}', conflicts.length);
}

function tokenizeForInlineDiff(str) {
  return String(str || '').match(/(\s+|[A-Za-z0-9_À-ỹ]+|[^\sA-Za-z0-9_À-ỹ])/g) || [];
}

function lcsOps(a, b) {
  const n = a.length;
  const m = b.length;
  const dp = Array.from({ length: n + 1 }, () => new Uint32Array(m + 1));
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      if (a[i] === b[j]) dp[i][j] = dp[i + 1][j + 1] + 1;
      else dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
    }
  }
  const ops = [];
  let i = 0;
  let j = 0;
  while (i < n && j < m) {
    if (a[i] === b[j]) {
      ops.push({ type: 'eq', a: a[i], b: b[j], ai: i, bi: j });
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      ops.push({ type: 'del', a: a[i], ai: i });
      i++;
    } else {
      ops.push({ type: 'add', b: b[j], bi: j });
      j++;
    }
  }
  while (i < n) { ops.push({ type: 'del', a: a[i], ai: i }); i++; }
  while (j < m) { ops.push({ type: 'add', b: b[j], bi: j }); j++; }
  return ops;
}

function computeInlineDiffHtml(oldLine, newLine) {
  const ta = tokenizeForInlineDiff(oldLine);
  const tb = tokenizeForInlineDiff(newLine);
  if (ta.length * tb.length > 250000) {
    return {
      leftHtml: `<mark class="diff-inline-del">${escapeHtml(oldLine)}</mark>`,
      rightHtml: `<mark class="diff-inline-add">${escapeHtml(newLine)}</mark>`
    };
  }
  const ops = lcsOps(ta, tb);
  let leftHtml = '';
  let rightHtml = '';
  for (const op of ops) {
    if (op.type === 'eq') {
      const esc = escapeHtml(op.a);
      leftHtml += esc;
      rightHtml += esc;
    } else if (op.type === 'del') {
      leftHtml += `<mark class="diff-inline-del">${escapeHtml(op.a)}</mark>`;
    } else {
      rightHtml += `<mark class="diff-inline-add">${escapeHtml(op.b)}</mark>`;
    }
  }
  return { leftHtml, rightHtml };
}

function computePairedLineDiff(localText, remoteText) {
  const aLines = localText === null ? [] : String(localText).replace(/\r\n/g, '\n').split('\n');
  const bLines = remoteText === null ? [] : String(remoteText).replace(/\r\n/g, '\n').split('\n');
  let ops;
  if (aLines.length * bLines.length > 600000) {
    // Fallback for huge files
    ops = [];
    const maxLen = Math.max(aLines.length, bLines.length);
    for (let i = 0; i < maxLen; i++) {
      if (i < aLines.length && i < bLines.length && aLines[i] === bLines[i]) {
        ops.push({ type: 'eq', a: aLines[i], b: bLines[i], ai: i, bi: i });
      } else {
        if (i < aLines.length) ops.push({ type: 'del', a: aLines[i], ai: i });
        if (i < bLines.length) ops.push({ type: 'add', b: bLines[i], bi: i });
      }
    }
  } else {
    ops = lcsOps(aLines, bLines);
  }

  const rows = [];
  let idx = 0;
  while (idx < ops.length) {
    const op = ops[idx];
    if (op.type === 'eq') {
      rows.push({ kind: 'eq', lNum: op.ai + 1, rNum: op.bi + 1, lText: op.a, rText: op.b });
      idx++;
      continue;
    }
    const dels = [];
    const adds = [];
    while (idx < ops.length && ops[idx].type === 'del') { dels.push(ops[idx]); idx++; }
    while (idx < ops.length && ops[idx].type === 'add') { adds.push(ops[idx]); idx++; }
    const maxPair = Math.max(dels.length, adds.length);
    for (let k = 0; k < maxPair; k++) {
      const d = dels[k];
      const a = adds[k];
      if (d && a) {
        rows.push({ kind: 'mod', lNum: d.ai + 1, rNum: a.bi + 1, lText: d.a, rText: a.b });
      } else if (d) {
        rows.push({ kind: 'del', lNum: d.ai + 1, rNum: '', lText: d.a, rText: null });
      } else if (a) {
        rows.push({ kind: 'add', lNum: '', rNum: a.bi + 1, lText: null, rText: a.b });
      }
    }
  }
  return rows;
}

function renderSkillsDiff() {
  const viewer = document.getElementById('skills-diff-viewer');
  const cmp = state.skillCompare || {};
  const active = (cmp.conflicts || [])[state.activeConflictIdx];
  if (!active || !state.activeSkillFile) {
    viewer.innerHTML = `<div class="diff-same-banner">${t('skillsNoFileToCompare')}</div>`;
    return;
  }

  const file = state.activeSkillFile;
  const lFiles = (active.local && active.local.files) || {};
  const rFiles = (active.remote && active.remote.files) || {};
  const lText = Object.prototype.hasOwnProperty.call(lFiles, file) ? lFiles[file] : null;
  const rText = Object.prototype.hasOwnProperty.call(rFiles, file) ? rFiles[file] : null;
  const lVer = formatSkillVersion(active.local);
  const rVer = formatSkillVersion(active.remote);
  const lLabel = `${escapeHtml(cmp.local_machine || t('localMachineDefault'))} (${escapeHtml(lVer)})${lText === null ? t('skillsMissingFile') : ''}`;
  const rLabel = `${escapeHtml(cmp.remote_machine || t('remoteMachineDefault'))} (${escapeHtml(rVer)})${rText === null ? t('skillsMissingFile') : ''}`;

  if (lText === rText) {
    viewer.innerHTML = `<div class="diff-same-banner">${t('skillsFileIdentical').replace('{file}', escapeHtml(file))}</div>`;
    return;
  }

  const rows = computePairedLineDiff(lText, rText);

  if (state.diffViewMode === 'unified') {
    let bodyHtml = '';
    for (const r of rows) {
      if (r.kind === 'eq') {
        bodyHtml += `<tr class="diff-row-eq"><td class="diff-ln">${r.lNum}</td><td class="diff-ln">${r.rNum}</td><td> ${escapeHtml(r.lText)}</td></tr>`;
      } else if (r.kind === 'del') {
        bodyHtml += `<tr class="diff-row-del"><td class="diff-ln">${r.lNum}</td><td class="diff-ln"></td><td>-${escapeHtml(r.lText)}</td></tr>`;
      } else if (r.kind === 'add') {
        bodyHtml += `<tr class="diff-row-add"><td class="diff-ln"></td><td class="diff-ln">${r.rNum}</td><td>+${escapeHtml(r.rText)}</td></tr>`;
      } else {
        const inline = computeInlineDiffHtml(r.lText, r.rText);
        bodyHtml += `<tr class="diff-row-del"><td class="diff-ln">${r.lNum}</td><td class="diff-ln"></td><td>-${inline.leftHtml}</td></tr>`;
        bodyHtml += `<tr class="diff-row-add"><td class="diff-ln"></td><td class="diff-ln">${r.rNum}</td><td>+${inline.rightHtml}</td></tr>`;
      }
    }
    viewer.innerHTML = `<table class="diff-table"><thead><tr><th class="diff-ln">L</th><th class="diff-ln">R</th><th>${lLabel} ↔ ${rLabel}</th></tr></thead><tbody>${bodyHtml}</tbody></table>`;
    return;
  }

  let bodyHtml = '';
  for (const r of rows) {
    if (r.kind === 'eq') {
      const esc = escapeHtml(r.lText);
      bodyHtml += `<tr class="diff-row-eq"><td class="diff-ln">${r.lNum}</td><td class="diff-code-split">${esc}</td><td class="diff-ln diff-sep">${r.rNum}</td><td class="diff-code-split">${esc}</td></tr>`;
    } else if (r.kind === 'del') {
      bodyHtml += `<tr><td class="diff-ln diff-row-del">${r.lNum}</td><td class="diff-code-split diff-row-del">${escapeHtml(r.lText)}</td><td class="diff-ln diff-sep diff-row-empty"></td><td class="diff-code-split diff-row-empty"></td></tr>`;
    } else if (r.kind === 'add') {
      bodyHtml += `<tr><td class="diff-ln diff-row-empty"></td><td class="diff-code-split diff-row-empty"></td><td class="diff-ln diff-sep diff-row-add">${r.rNum}</td><td class="diff-code-split diff-row-add">${escapeHtml(r.rText)}</td></tr>`;
    } else {
      const inline = computeInlineDiffHtml(r.lText, r.rText);
      bodyHtml += `<tr><td class="diff-ln diff-row-mod-left">${r.lNum}</td><td class="diff-code-split diff-row-mod-left">${inline.leftHtml}</td><td class="diff-ln diff-sep diff-row-mod-right">${r.rNum}</td><td class="diff-code-split diff-row-mod-right">${inline.rightHtml}</td></tr>`;
    }
  }
  viewer.innerHTML = `<table class="diff-table"><thead><tr><th class="diff-ln">#</th><th class="diff-code-split">${lLabel}</th><th class="diff-ln diff-sep">#</th><th class="diff-code-split">${rLabel}</th></tr></thead><tbody>${bodyHtml}</tbody></table>`;
}
