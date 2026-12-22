'use strict';

const noticeTools = document.querySelector('#notice-tools');
const notices = Array.from(document.querySelectorAll('#notice-list .notice'));
const search = document.querySelector('#notice-search');
const pills = Array.from(document.querySelectorAll('#notice-tools .pill'));
const theme = document.querySelector('#portal-theme');
let activeCategory = '';

function updateThemeButton() {
    if (!theme) return;
    theme.textContent = document.documentElement.dataset.theme === 'dark' ? '浅色模式' : '深色模式';
}

if (theme) {
    updateThemeButton();
    theme.hidden = false;
    theme.addEventListener('click', () => {
        const dark = document.documentElement.dataset.theme !== 'dark';
        document.documentElement.dataset.theme = dark ? 'dark' : 'light';
        updateThemeButton();
        try {
            localStorage.setItem('portal-theme', document.documentElement.dataset.theme);
        } catch {}
    });
}

// Live Beijing clock ticking from server epoch
const clockEl = document.querySelector('#live-clock');
if (clockEl && clockEl.dataset.epoch) {
    let epochMs = Number(clockEl.dataset.epoch) * 1000;
    const fmt = new Intl.DateTimeFormat('zh-CN', {
        timeZone: 'Asia/Shanghai',
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
        hour12: false,
    });
    if (Number.isFinite(epochMs)) {
        setInterval(() => {
            epochMs += 1000;
            clockEl.textContent = fmt.format(new Date(epochMs));
        }, 1000);
    }
}

const receipt = document.querySelector('#feedback .success');
if (receipt) {
    receipt.focus({preventScroll: true});
    receipt.scrollIntoView({block: 'nearest'});
}

function setCategory(cat) {
    activeCategory = cat;
    for (const pill of pills) {
        const match = (pill.dataset.filter || '') === cat;
        pill.classList.toggle('is-active', match);
        pill.setAttribute('aria-pressed', String(match));
    }
    filterNotices();
}

function filterNotices() {
    const term = search ? search.value.trim().toLowerCase() : '';
    let visible = 0;
    for (const notice of notices) {
        const matchesTerm = !term || notice.textContent.toLowerCase().includes(term);
        const matchesCategory = !activeCategory || notice.dataset.category === activeCategory;
        notice.hidden = !(matchesTerm && matchesCategory);
        if (!notice.hidden) visible += 1;
    }
    const countEl = document.querySelector('#notice-count');
    const emptyEl = document.querySelector('#notice-empty');
    if (countEl) countEl.textContent = `${visible} 条`;
    if (emptyEl) emptyEl.hidden = visible > 0;
}

if (notices.length && noticeTools) {
    noticeTools.hidden = false;
    for (const pill of pills) {
        pill.addEventListener('click', () => setCategory(pill.dataset.filter || ''));
    }
    if (search) search.addEventListener('input', filterNotices);
}

// Quick service card actions
for (const el of document.querySelectorAll('[data-quick-category]')) {
    el.addEventListener('click', () => {
        setCategory(el.dataset.quickCategory || '');
    });
}
for (const el of document.querySelectorAll('[data-quick-report]')) {
    el.addEventListener('click', () => {
        const targetVal = el.dataset.quickReport;
        const radio = document.querySelector(`input[name="category"][value="${targetVal}"]`);
        if (radio) {
            radio.checked = true;
            radio.dispatchEvent(new Event('change', {bubbles: true}));
        }
        const msg = document.querySelector('#message');
        if (msg) setTimeout(() => msg.focus(), 200);
    });
}

// Feedback UTF-8 byte counter (including category prefix)
if (typeof TextEncoder === 'function') {
    const message = document.querySelector('#message');
    const count = document.querySelector('#message-count');
    const warning = document.querySelector('#message-error');
    const radios = Array.from(document.querySelectorAll('input[name="category"]'));
    const prefixMap = {network: '[网络故障] ', lab: '[教学实训] ', campus: '[校园生活] ', other: '[其他建议] '};
    const encoder = new TextEncoder();

    function currentPrefix() {
        const checked = radios.find((r) => r.checked);
        return checked ? (prefixMap[checked.value] || '') : '';
    }

    function updateMessage() {
        if (!message || !count || !warning) return;
        const trimmed = message.value.replace(/^[ \t\n\r\0\x0B]+|[ \t\n\r\0\x0B]+$/g, '');
        const bodyBytes = encoder.encode(trimmed.replace(/\r?\n/g, '\r\n')).length;
        const totalBytes = bodyBytes ? encoder.encode(currentPrefix()).length + bodyBytes : 0;
        const tooLong = totalBytes > 600;
        count.textContent = `${totalBytes} / 600 字节`;
        warning.hidden = !tooLong;
        message.setCustomValidity(tooLong ? warning.textContent : (bodyBytes ? '' : '请输入留言。'));
        message.setAttribute('aria-invalid', String(tooLong));
    }

    if (message && count) {
        count.hidden = false;
        message.addEventListener('input', updateMessage);
        for (const r of radios) r.addEventListener('change', updateMessage);
        updateMessage();
    }
}

// Collapsible 6-request live round-robin probe tool
const probePanel = document.querySelector('#probe-panel');
const runProbeBtn = document.querySelector('#run-probe');
const probeStatus = document.querySelector('#probe-status');
const probeWrap = document.querySelector('#probe-table-wrap');
const probeBody = document.querySelector('#probe-body');

if (probePanel && runProbeBtn && typeof fetch === 'function') {
    probePanel.hidden = false;
    runProbeBtn.addEventListener('click', async () => {
        runProbeBtn.disabled = true;
        probeBody.replaceChildren();
        probeWrap.hidden = false;
        probeStatus.textContent = '正在顺序发送 6 次同源探测请求…';
        let okCount = 0;
        for (let i = 1; i <= 6; i += 1) {
            const tr = document.createElement('tr');
            const started = performance.now();
            const controller = new AbortController();
            const timer = setTimeout(() => controller.abort(), 4000);
            try {
                const res = await fetch('/', {method: 'HEAD', cache: 'no-store', signal: controller.signal});
                const ms = Math.round(performance.now() - started);
                if (res.ok) okCount += 1;
                const cols = [
                    String(i),
                    String(res.status),
                    res.headers.get('X-Portal-Edge') || '—',
                    res.headers.get('X-Portal-Node') || '—',
                    res.headers.get('X-Portal-DB') || '—',
                    `${ms} ms`,
                ];
                for (const val of cols) {
                    const td = document.createElement('td');
                    td.textContent = val;
                    tr.append(td);
                }
            } catch {
                const ms = Math.round(performance.now() - started);
                for (const val of [String(i), '超时/失败', '—', '—', '—', `${ms} ms`]) {
                    const td = document.createElement('td');
                    td.textContent = val;
                    tr.append(td);
                }
            } finally {
                clearTimeout(timer);
            }
            probeBody.append(tr);
        }
        probeStatus.textContent = `探测完成：${okCount} / 6 次成功（仅用于页面直观观测；正式 P6 请按指导书跑 20 次脚本）。`;
        runProbeBtn.disabled = false;
    });
}
